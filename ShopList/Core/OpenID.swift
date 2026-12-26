import CryptoKit
import Foundation
import Security

extension Data {
  var url64: String {
    base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(
      of: "/", with: "_"
    ).replacingOccurrences(of: "=", with: "")
  }
  init(url64: String) throws {
    let base = url64.replacingOccurrences(of: "-", with: "+").replacingOccurrences(
      of: "_", with: "/")
    guard
      let data = Data(base64Encoded: base + String(repeating: "=", count: (4 - base.count % 4) % 4))
    else { throw RemoteError.oauth }
    self = data
  }
}

struct SignInAttempt: Sendable {
  let state: String
  let nonce: String
  let verifier: String
  let port: UInt16
  let host: String
  let client: String?
  static let resource = "https://api.openai.com/v1"
  static let issuer = "https://auth.openai.com"
  var callback: String { "http://127.0.0.1:\(port)/auth/callback" }
  private static func random() throws -> String {
    var bytes = [UInt8](repeating: 0, count: 32)
    guard SecRandomCopyBytes(kSecRandomDefault, 32, &bytes) == errSecSuccess else {
      throw RemoteError.oauth
    }
    return Data(bytes).url64
  }
  init(port: UInt16, host: String, client: String?) throws {
    self.port = port
    self.host = host
    self.client = client
    state = try Self.random()
    nonce = try Self.random()
    verifier = try Self.random()
  }
  var authorize: URL {
    var parts = URLComponents(string: Self.issuer + "/api/accounts/authorize")!
    var fields = [
      "client_id": client ?? "dynamic_agent_client", "ext_agent_host_id": host,
      "response_type": "code", "redirect_uri": callback, "state": state, "nonce": nonce,
      "scope": "openid profile email offline_access resource.invoke chatgpt.tokens.use.direct",
      "resource": Self.resource, "code_challenge_method": "S256",
      "code_challenge": Data(SHA256.hash(data: Data(verifier.utf8))).url64,
    ]
    if client == nil { fields["agent_name_hint"] = "ShopList" }
    parts.queryItems = fields.map { URLQueryItem(name: $0.key, value: $0.value) }
    return parts.url!
  }
  func validate(_ url: URL) throws -> (code: String, client: String) {
    guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
      parts.scheme == "http", parts.host == "127.0.0.1", parts.port == Int(port),
      parts.path == "/auth/callback", parts.user == nil, parts.password == nil,
      parts.fragment == nil
    else { throw RemoteError.oauth }
    var fields = [String: String]()
    for entry in parts.queryItems ?? [] {
      guard fields[entry.name] == nil else { throw RemoteError.oauth }
      fields[entry.name] = entry.value ?? ""
    }
    guard fields["state"] == state else { throw RemoteError.oauth }
    if fields["error"] != nil { throw RemoteError.permission }
    guard let code = fields["code"], !code.isEmpty, let issued = fields["client_id"] ?? client,
      !issued.isEmpty, issued != "dynamic_agent_client", client == nil || issued == client
    else { throw RemoteError.oauth }
    return (code, issued)
  }
}

enum OpenID {
  struct Keys: Decodable {
    struct Key: Decodable {
      let kty: String
      let kid: String
      let n: String?
      let e: String?
      let alg: String?
      let use: String?
    }
    let keys: [Key]
  }
  // Security imports RSA public keys in PKCS#1 DER format.
  static func der(_ tag: UInt8, _ bytes: Data) -> Data {
    let n = bytes.count
    let size: [UInt8] =
      n < 128 ? [UInt8(n)] : n < 256 ? [129, UInt8(n)] : [130, UInt8(n >> 8), UInt8(n & 255)]
    return Data([tag] + size) + bytes
  }
  static func integer(_ value: Data) -> Data {
    der(2, (value.first ?? 0) >= 128 ? Data([0]) + value : value)
  }
  static func verify(_ jwt: String, client: String, nonce: String?, keys: Keys) throws -> (
    subject: String, email: String
  ) {
    let parts = jwt.components(separatedBy: ".")
    guard parts.count == 3,
      let header = try JSONSerialization.jsonObject(with: Data(url64: parts[0])) as? JSONObject,
      header["alg"] as? String == "RS256", let kid = header["kid"] as? String,
      let key = keys.keys.first(where: {
        $0.kid == kid && $0.kty == "RSA" && ($0.use == nil || $0.use == "sig")
          && ($0.alg == nil || $0.alg == "RS256")
      }),
      let n = key.n, let e = key.e
    else { throw RemoteError.oauth }
    let modulus = try Data(url64: n)
    let exponent = try Data(url64: e)
    guard (256...1024).contains(modulus.count), (1...8).contains(exponent.count) else {
      throw RemoteError.oauth
    }
    let bytes = der(48, integer(modulus) + integer(exponent))
    let attrs =
      [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPublic]
      as CFDictionary
    guard let rsa = SecKeyCreateWithData(bytes as CFData, attrs, nil),
      SecKeyVerifySignature(
        rsa, .rsaSignatureMessagePKCS1v15SHA256, Data((parts[0] + "." + parts[1]).utf8) as CFData,
        try Data(url64: parts[2]) as CFData, nil),
      let body = try JSONSerialization.jsonObject(with: Data(url64: parts[1])) as? JSONObject,
      body["iss"] as? String == SignInAttempt.issuer,
      let exp = body["exp"] as? Double, exp > Date().timeIntervalSince1970,
      let sub = body["sub"] as? String, !sub.isEmpty,
      nonce == nil || body["nonce"] as? String == nonce
    else { throw RemoteError.oauth }
    let aud = body["aud"] as? [String] ?? [body["aud"] as? String ?? ""]
    guard aud.contains(client),
      (aud.count == 1 && body["azp"] == nil) || body["azp"] as? String == client
    else { throw RemoteError.oauth }
    return (sub, body["email"] as? String ?? "")
  }
}
