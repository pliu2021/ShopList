import Foundation

struct Registration: Codable, Sendable {
  let client: String
  let subject: String
}
struct SessionTokens: Codable, Sendable {
  let registration: Registration
  let email: String
  let access: String
  let refresh: String
  let idToken: String
  let expires: Date
  let scopes: String
}
struct Catalog: Decodable, Sendable {
  struct Model: Decodable, Sendable {
    let slug: String
    let display_name: String
    let visibility: String
  }
  let models: [Model]
}
actor ChatAccount {
  static let shared = ChatAccount()
  private var refreshing: Task<SessionTokens, Error>?
  private var generation = UUID()
  private let tokenURL = SignInAttempt.issuer + "/api/accounts/oauth/token"
  private let authID = "oauth.session"

  func attempt(port: UInt16) throws -> SignInAttempt {
    let host =
      try Vault.get("oauth.host", as: String.self) ?? "urn:uuid:" + UUID().uuidString.lowercased()
    try Vault.set("oauth.host", host)
    return try SignInAttempt(
      port: port, host: host, client: Vault.get("oauth.registration", as: Registration.self)?.client
    )
  }
  private func post(_ url: String, _ params: [String: String]) async throws -> Data {
    var request = URLRequest(url: URL(string: url)!)
    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
    request.httpBody = Data(
      params.map {
        $0.key + "=" + ($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
      }.joined(separator: "&").utf8)
    request.httpMethod = "POST"
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    return try await HTTP.send(request)
  }
  private func exchange(
    _ params: [String: String], client: String, nonce: String?, old: SessionTokens?, epoch: UUID
  ) async throws -> SessionTokens {
    struct Grant: Decodable {
      let access_token: String
      let token_type: String
      let expires_in: Int
      let id_token: String?
      let refresh_token: String?
      let scope: String?
    }
    var fields = params
    fields["resource"] = SignInAttempt.resource
    fields["client_id"] = client
    let data = try await post(tokenURL, fields)
    let grant = try JSONDecoder().decode(Grant.self, from: data)
    guard let scopes = grant.scope ?? old?.scopes,
      scopes.split(separator: " ").contains("chatgpt.tokens.use.direct")
    else { throw RemoteError.permission }
    guard grant.token_type.lowercased() == "bearer", !grant.access_token.isEmpty,
      grant.expires_in > 0,
      let refresh = grant.refresh_token ?? old?.refresh, !refresh.isEmpty,
      let id = grant.id_token ?? old?.idToken
    else { throw RemoteError.oauth }
    let registration: Registration
    let email: String
    if grant.id_token != nil {
      let request = URLRequest(url: URL(string: SignInAttempt.issuer + "/.well-known/jwks.json")!)
      let keys = try JSONDecoder().decode(OpenID.Keys.self, from: await HTTP.send(request))
      let identity = try OpenID.verify(id, client: client, nonce: nonce, keys: keys)
      registration = Registration(client: client, subject: identity.subject)
      email = identity.email
    } else if let old {
      registration = old.registration
      email = old.email
    } else {
      throw RemoteError.oauth
    }
    if let previous = try Vault.get("oauth.registration", as: Registration.self) {
      guard previous.client == client, previous.subject == registration.subject else {
        throw RemoteError.oauth
      }
    }
    let tokens = SessionTokens(
      registration: registration, email: email, access: grant.access_token, refresh: refresh,
      idToken: id, expires: Date().addingTimeInterval(Double(grant.expires_in)), scopes: scopes)
    try Task.checkCancellation()
    guard generation == epoch else { throw RemoteError.expired }
    try Vault.set("oauth.registration", registration)
    try Vault.set(authID, tokens)
    return tokens
  }
  func signIn(_ attempt: SignInAttempt, url: URL) async throws {
    let callback = try attempt.validate(url)
    _ = try await exchange(
      [
        "grant_type": "authorization_code", "code": callback.code,
        "code_verifier": attempt.verifier, "redirect_uri": attempt.callback,
      ], client: callback.client, nonce: attempt.nonce, old: nil, epoch: generation)
  }
  func identity() throws -> String? { try Vault.get(authID, as: SessionTokens.self)?.email }
  private func tokens() async throws -> SessionTokens {
    if let refreshing { return try await refreshing.value }
    guard let old = try Vault.get(authID, as: SessionTokens.self) else { throw RemoteError.expired }
    if old.expires.timeIntervalSinceNow > 90 { return old }
    let epoch = generation
    let renewal = Task {
      try await exchange(
        ["grant_type": "refresh_token", "refresh_token": old.refresh],
        client: old.registration.client, nonce: nil, old: old, epoch: epoch)
    }
    refreshing = renewal
    defer { refreshing = nil }
    return try await renewal.value
  }
  func catalog() async throws -> [Catalog.Model] {
    let session = try await tokens()
    var request = URLRequest(url: URL(string: SignInAttempt.resource + "/models")!)
    request.setValue("Bearer " + session.access, forHTTPHeaderField: "Authorization")
    let data = try await HTTP.send(request)
    let list = try JSONDecoder().decode(Catalog.self, from: data).models.filter {
      $0.visibility == "list"
    }
    guard !list.isEmpty else { throw RemoteError.permission }
    return list
  }
  func api(model: String, allowRead: Bool) async throws -> RemoteAPI {
    guard !model.isEmpty else { throw RemoteError.configuration }
    let session = try await tokens()
    return RemoteAPI(
      endpoint: Endpoint(
        address: SignInAttempt.resource, key: session.access, model: model, style: .responses),
      subscription: true, allowRead: allowRead)
  }
  func signOut() async throws -> Bool {
    generation = UUID()
    refreshing?.cancel()
    refreshing = nil
    let old = try Vault.get(authID, as: SessionTokens.self)
    try Vault.remove(authID)
    guard let old else { return true }
    let params = [
      "token": old.refresh, "token_type_hint": "refresh_token",
      "client_id": old.registration.client,
    ]
    for i in 0...1 {
      if (try? await post(SignInAttempt.issuer + "/api/accounts/oauth/revoke", params)) != nil {
        return true
      }
      if i == 0 { try? await Task.sleep(for: .seconds(1)) }
    }
    return false
  }
}
