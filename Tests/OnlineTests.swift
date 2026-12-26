import Foundation
import Security
import Testing

@testable import ShopCore

private let fake = Endpoint(address: "https://service.invalid/v1/", key: "fixture", model: "model")
private func chat(_ name: String, _ args: String, id: String = "a") throws -> Data {
  let tool: JSONObject = [
    "id": id, "type": "function", "function": ["name": name, "arguments": args],
  ]
  return try JSONSerialization.data(withJSONObject: [
    "choices": [
      ["finish_reason": "tool_calls", "message": ["role": "assistant", "tool_calls": [tool]]]
    ]
  ])
}
@Test func apiAddress() throws {
  #expect(try fake.url().absoluteString == "https://service.invalid/v1/chat/completions")
  var endpoint = fake
  endpoint.address = "https://service.invalid/base/chat/completions/"
  #expect(try endpoint.url().path == "/base/chat/completions")
  for address in [
    "http://service.invalid", "https://user:pass@service.invalid",
    "https://service.invalid/x?key=y", "https://service.invalid/responses",
  ] {
    endpoint.address = address
    #expect(throws: RemoteError.self) { try endpoint.validate() }
  }
}
@Test func chatTools() async throws {
  let (base, _) = try fixture()
  let api = RemoteAPI(endpoint: fake, allowRead: true) { req in
    let body = String(decoding: req.httpBody!, as: UTF8.self)
    #expect(req.value(forHTTPHeaderField: "Authorization") == "Bearer fixture")
    #expect(!body.contains("private"))
    if !body.contains("tool_call_id") {
      #expect(!body.contains("Lait"))
      return try chat("readList", #"{"page":0}"#)
    }
    #expect(body.contains("Lait"))
    return try chat(
      "editList", #"{"changes":[{"action":"setQuantity","row":1,"quantity":"3"}]}"#, id: "b")
  }
  let plan = try await api.plan("Change it", book: base, store: "")
  #expect(plan.edits == [.quantity(base.visible[0].id, "3", "L")])
  #expect(base.visible[0].quantity == "2")
}
@Test func hiddenList() async throws {
  let api = RemoteAPI(endpoint: fake) { _ in try chat("readList", #"{"page":0}"#) }
  await #expect(throws: RemoteError.tools) { try await api.test() }
}
@Test func responseProtocol() async throws {
  for subscriber in [true, false] {
    let ep = Endpoint(
      address: subscriber ? "https://api.openai.com/v1" : "https://service.invalid/v1",
      key: "dummy", model: "test", style: .responses)
    let api = RemoteAPI(endpoint: ep, subscription: subscriber) { req in
      let obj = try JSONSerialization.jsonObject(with: req.httpBody!) as! JSONObject
      #expect(obj["store"] as? Bool == false)
      #expect(obj["stream"] as? Bool == subscriber)
      let tool: JSONObject = [
        "type": "function_call", "name": "editList", "call_id": "c",
        "arguments":
          #"{"changes":[{"action":"add","product":"water","quantity":"2","unit":"bottles"}]}"#,
      ]
      let response: JSONObject = ["status": "completed", "output": [tool]]
      if !subscriber { return try JSONSerialization.data(withJSONObject: response) }
      let event: JSONObject = ["type": "response.completed", "response": response]
      return Data("event: response.completed\r\ndata: ".utf8)
        + (try JSONSerialization.data(withJSONObject: event)) + Data("\r\n\r\n".utf8)
    }
    try await api.test()
  }
}
@Test func streamRequiresCompletion() async throws {
  let ep = Endpoint(
    address: "https://api.openai.com/v1", key: "dummy", model: "test", style: .responses)
  let api = RemoteAPI(endpoint: ep, subscription: true) { _ in Data("data: [DONE]\n".utf8) }
  await #expect(throws: RemoteError.incomplete) { try await api.test() }
  var bad = ep
  bad.address = "https://service.invalid/v1"
  let blocked = RemoteAPI(endpoint: bad, subscription: true) { _ in
    Issue.record("unexpected transport")
    return Data()
  }
  await #expect(throws: RemoteError.address) { try await blocked.test() }
}
@Test func loginBinding() throws {
  let attempt = try SignInAttempt(port: 44444, host: "urn:uuid:" + UUID().uuidString, client: nil)
  #expect(attempt.authorize.host == "auth.openai.com")
  #expect(!attempt.authorize.absoluteString.contains(attempt.verifier))
  let query = "?code=fake&state=" + attempt.state + "&client_id=test"
  #expect(try attempt.validate(URL(string: attempt.callback + query)!).client == "test")
  for value in [
    query + "&state=other", "?code=fake&state=other&client_id=test",
    "?state=" + attempt.state + "&code=fake",
  ] {
    #expect(throws: RemoteError.self) {
      try attempt.validate(URL(string: attempt.callback + value)!)
    }
  }
  let returning = try SignInAttempt(port: 44444, host: attempt.host, client: "expected")
  #expect(throws: RemoteError.self) {
    try returning.validate(
      URL(string: returning.callback + "?code=fake&state=" + returning.state + "&client_id=other")!)
  }
}

@Test func identityVerification() throws {
  let attributes =
    [
      kSecAttrKeyType as String: kSecAttrKeyTypeRSA as String,
      kSecAttrKeySizeInBits as String: 2048,
    ] as JSONObject
  let signingKey = try #require(SecKeyCreateRandomKey(attributes as CFDictionary, nil))
  let publicKey = try #require(SecKeyCopyPublicKey(signingKey))
  let data = try #require(SecKeyCopyExternalRepresentation(publicKey, nil)) as Data
  // Security's 2048-bit RSA PKCS#1 public key with exponent 65537.
  try #require(data.count == 270 && data.suffix(5) == Data([2, 3, 1, 0, 1]))
  let key = OpenID.Keys.Key(
    kty: "RSA", kid: "test", n: Data(data[9..<265]).url64, e: "AQAB", alg: "RS256", use: "sig")
  let keys = OpenID.Keys(keys: [key])
  let header = Data(#"{"kid":"test","alg":"RS256"}"#.utf8).url64
  let payload: JSONObject = [
    "iss": SignInAttempt.issuer, "aud": "app", "nonce": "session",
    "exp": Date().timeIntervalSince1970 + 600, "sub": "test-user",
  ]
  let input = header + "." + (try JSONSerialization.data(withJSONObject: payload)).url64
  let signature =
    try #require(
      SecKeyCreateSignature(
        signingKey, .rsaSignatureMessagePKCS1v15SHA256, Data(input.utf8) as CFData, nil)) as Data
  let token = input + "." + signature.url64
  #expect(
    try OpenID.verify(token, client: "app", nonce: "session", keys: keys).subject == "test-user")
  #expect(throws: RemoteError.self) {
    try OpenID.verify(token, client: "other", nonce: "session", keys: keys)
  }
  #expect(throws: RemoteError.self) {
    try OpenID.verify(token, client: "app", nonce: "other", keys: keys)
  }
}
