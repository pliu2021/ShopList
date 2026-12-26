import Foundation

enum RemoteError: String, Error {
  case address, configuration, network, rejected, credentials, quota, tools, incomplete, oauth,
    permission, vault, expired
}
enum APIStyle: String, Codable, CaseIterable {
  case chat, responses
  var suffix: String { self == .chat ? "chat/completions" : "responses" }
}
struct Endpoint: Codable, Equatable, Sendable {
  var address = ""
  var key = ""
  var model = ""
  var style: APIStyle = .chat

  func url() throws -> URL {
    guard var parts = URLComponents(string: address.clean), parts.scheme?.lowercased() == "https",
      let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
      parts.query == nil, parts.fragment == nil
    else { throw RemoteError.address }
    while parts.path.hasSuffix("/") { parts.path.removeLast() }
    if !parts.path.hasSuffix("/" + style.suffix) {
      guard !APIStyle.allCases.contains(where: { parts.path.hasSuffix("/" + $0.suffix) }) else {
        throw RemoteError.address
      }
      parts.path += "/" + style.suffix
    }
    guard let url = parts.url else { throw RemoteError.address }
    return url
  }
  func validate() throws {
    _ = try url()
    guard !model.clean.isEmpty, model.count <= 256, !key.clean.isEmpty,
      !key.contains(where: { $0.isWhitespace })
    else { throw RemoteError.configuration }
  }
}

private final class BlockRedirect: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest
  ) async -> URLRequest? { nil }
}
enum HTTP {
  private static let session: URLSession = {
    let c = URLSessionConfiguration.ephemeral
    c.timeoutIntervalForRequest = 45
    c.timeoutIntervalForResource = 90
    c.urlCache = nil
    c.httpCookieStorage = nil
    c.urlCredentialStorage = nil
    return URLSession(configuration: c, delegate: BlockRedirect(), delegateQueue: nil)
  }()
  static func send(_ request: URLRequest) async throws -> Data {
    let (bytes, response) = try await session.bytes(for: request)
    guard let r = response as? HTTPURLResponse else { throw RemoteError.network }
    switch r.statusCode {
    case 200...299: break
    case 401, 403: throw RemoteError.credentials
    case 429: throw RemoteError.quota
    default: throw RemoteError.rejected
    }
    var data = Data()
    for try await byte in bytes {
      guard data.count < 4_194_304 else { throw RemoteError.incomplete }
      data.append(byte)
    }
    return data
  }
}
typealias JSONObject = [String: Any]

struct RemoteAPI: Sendable {
  let endpoint: Endpoint
  var subscription = false
  var allowRead = false
  var send: @Sendable (URLRequest) async throws -> Data = { try await HTTP.send($0) }

  private func toolSchema() -> [JSONObject] {
    let string = ["type": "string"]
    let props: JSONObject = [
      "action": [
        "type": "string",
        "enum": [
          "add", "setQuantity", "check", "uncheck", "remove", "reportEmpty", "reportPlenty",
        ],
      ],
      "row": [
        "type": "integer",
        "description":
          "Existing row returned by readList, for setQuantity/check/uncheck/remove only.",
      ],
      "product": [
        "type": "string",
        "description":
          "Original product including brand for add or stock. No amount or instructions.",
      ],
      "quantity": [
        "type": "string", "description": "Positive decimal digits only. Omit unknown quantities.",
      ],
      "unit": string, "category": string,
    ]
    let item: JSONObject = [
      "type": "object", "properties": props, "required": ["action"], "additionalProperties": false,
    ]
    func function(_ name: String, _ description: String, _ fields: JSONObject, _ required: String)
      -> JSONObject
    {
      let params: JSONObject = [
        "type": "object", "properties": fields, "required": [required],
        "additionalProperties": false,
      ]
      var f: JSONObject = ["name": name, "description": description, "parameters": params]
      if endpoint.style == .chat { return ["type": "function", "function": f] }
      f["type"] = "function"
      f["strict"] = false
      return f
    }
    var tools = [
      function(
        "editList",
        "Propose all changes for review in a single batch, one change per product. Inventory reports never add items.",
        ["changes": ["type": "array", "items": item]], "changes")
    ]
    if allowRead {
      tools.append(
        function(
          "readList", "Read twenty shopping list rows per page starting at zero.",
          ["page": ["type": "integer"]], "page"))
    }
    if subscription {
      return [
        [
          "type": "namespace", "name": "shopping", "description": "Shopping list tools",
          "tools": tools,
        ]
      ]
    }
    return tools
  }

  private func completed(_ data: Data) throws -> JSONObject {
    if !subscription {
      guard let result = try JSONSerialization.jsonObject(with: data) as? JSONObject else {
        throw RemoteError.incomplete
      }
      return result
    }
    for line in String(decoding: data, as: UTF8.self).split(whereSeparator: { $0.isNewline })
    where line.hasPrefix("data:") {
      let raw = String(line.dropFirst(5)).clean
      if raw == "[DONE]" { break }
      guard let event = try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? JSONObject else {
        throw RemoteError.incomplete
      }
      switch event["type"] as? String {
      case "response.completed":
        guard let r = event["response"] as? JSONObject else { throw RemoteError.incomplete }
        return r
      case "response.failed", "response.incomplete", "error": throw RemoteError.incomplete
      default: continue
      }
    }
    throw RemoteError.incomplete
  }

  func plan(_ input: String, book: Book, store: String, scope: ListPlan.Scope = .app) async throws
    -> ListPlan
  {
    try endpoint.validate()
    let url = try endpoint.url()
    if subscription
      && (url.absoluteString != "https://api.openai.com/v1/responses"
        || endpoint.style != .responses)
    {
      throw RemoteError.address
    }
    let draft = Draft(book: book, store: store)
    let instructions =
      Prompts.shopping + (allowRead ? "" : " List access is disabled. Never guess existing rows.")
      + " Use a tool for each request. Preserve names and the user's language. Never submit the same edit twice."
    var history: [JSONObject] = [["role": "user", "content": input]]
    if endpoint.style == .chat {
      history.insert(["role": "system", "content": instructions], at: 0)
    }
    var ids = Set<String>()
    for _ in 0..<5 {
      try Task.checkCancellation()
      var body: JSONObject = ["model": endpoint.model.clean, "tools": toolSchema()]
      if endpoint.style == .chat {
        body["messages"] = history
      } else {
        body["input"] = history
        body["instructions"] = instructions
        body["store"] = false
        body["stream"] = subscription
      }
      var req = URLRequest(url: url)
      req.httpMethod = "POST"
      req.setValue("application/json", forHTTPHeaderField: "Content-Type")
      req.setValue("Bearer " + endpoint.key, forHTTPHeaderField: "Authorization")
      req.httpBody = try JSONSerialization.data(withJSONObject: body)
      let data = try await send(req)
      try Task.checkCancellation()
      let result = try completed(data)
      var calls: [JSONObject] = []
      if endpoint.style == .chat {
        guard let choice = (result["choices"] as? [JSONObject])?.first,
          let message = choice["message"] as? JSONObject,
          let reason = choice["finish_reason"] as? String, ["stop", "tool_calls"].contains(reason)
        else { throw RemoteError.incomplete }
        calls = message["tool_calls"] as? [JSONObject] ?? []
        history.append(message)
      } else {
        guard result["status"] as? String == "completed",
          let output = result["output"] as? [JSONObject]
        else { throw RemoteError.incomplete }
        calls = output.filter { $0["type"] as? String == "function_call" }
        history += output
      }
      var edited = false
      for call in calls {
        let chat = endpoint.style == .chat
        let function = chat ? call["function"] as? JSONObject : call
        guard let id = call[chat ? "id" : "call_id"] as? String, !id.isEmpty,
          ids.insert(id).inserted,
          let name = function?["name"] as? String, let raw = function?["arguments"] as? String
        else { throw RemoteError.tools }
        let args = Data(raw.utf8)
        let answer: String
        switch name {
        case "readList" where allowRead:
          struct Page: Decodable { let page: Int }
          answer = try await draft.read(page: JSONDecoder().decode(Page.self, from: args).page)
        case "editList":
          struct Batch: Decodable { let changes: [WireChange] }
          let batch = try JSONDecoder().decode(Batch.self, from: args)
          answer = try await draft.stage(batch.changes)
          edited = true
        default: throw RemoteError.tools
        }
        history.append(
          chat
            ? ["role": "tool", "tool_call_id": id, "content": answer]
            : ["type": "function_call_output", "call_id": id, "output": answer])
      }
      if edited || calls.isEmpty {
        guard !ids.isEmpty else { throw RemoteError.tools }
        let plan = ListPlan(base: book, edits: try await draft.result())
        var copy = book
        if !plan.edits.isEmpty { try plan.apply(to: &copy, scope: scope) }
        return plan
      }
    }
    throw RemoteError.tools
  }
  func test() async throws {
    let p = try await plan(
      "Add two bottles of water to the shopping list.", book: Book(), store: "")
    guard p.edits.count == 1, case .add(let item) = p.edits[0], item.quantity.amount == 2 else {
      throw RemoteError.tools
    }
  }
}
