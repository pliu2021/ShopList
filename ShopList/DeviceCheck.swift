#if DEBUG
  import Foundation

  // Opt-in local integration check. No real credentials, list or remote endpoints.
  @MainActor enum DeviceCheck {
    static func smoke() {
      guard let raw = ProcessInfo.processInfo.environment["SHOPLIST_SMOKE_ID"],
        let id = UUID(uuidString: raw) else { return }
      let marker = URL.cachesDirectory.appending(path: "smoke-" + id.uuidString + ".txt")
      let folder = FileManager.default.temporaryDirectory.appending(path: id.uuidString)
      defer { try? FileManager.default.removeItem(at: folder) }
      do {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "smoke.store")
        let storage = try Storage(url: url)
        var book = try storage.load()
        let old = book
        let plan = try OfflineEntry.add("2 L milk; 6 eggs; 1 kg de riz", book: book)
        try plan.apply(to: &book, scope: .add)
        try storage.commit(book, replacing: old)
        let reopened = try Storage(url: url).load()
        guard reopened == book, reopened.visible.count == 3,
          try Book.read(book.export()) == book else { throw ListError.corrupt }
        try "PASS offline entry storage reopen backup".write(to: marker, atomically: true, encoding: .utf8)
      } catch {
        try? "FAIL smoke".write(to: marker, atomically: true, encoding: .utf8)
      }
    }
    static func run() async {
      guard let raw = ProcessInfo.processInfo.environment["SHOPLIST_TEST_ID"],
        let id = UUID(uuidString: raw)
      else { return }
      let key = "diagnostic-" + id.uuidString
      let path = URL.cachesDirectory.appending(path: key + ".txt")
      var stages = [String]()
      func mark(_ status: String) {
        stages.append(status)
        try? stages.joined(separator: " ").write(to: path, atomically: true, encoding: .utf8)
      }
      do {
        mark("launch")
        let endpoint = Endpoint(
          address: "https://service.invalid/v1", key: "dummy", model: "fixture")
        try Vault.set(key, endpoint)
        defer { try? Vault.remove(key) }
        guard try Vault.get(key, as: Endpoint.self) == endpoint else { throw RemoteError.vault }
        try Vault.remove(key)
        guard try Vault.get(key, as: Endpoint.self) == nil else { throw RemoteError.vault }
        mark("keychain")
        let arguments =
          #"{"changes":[{"action":"add","product":"water","quantity":"2","unit":"bottles"}]}"#
        let api = RemoteAPI(endpoint: endpoint) { _ in
          let call: JSONObject = [
            "id": "a", "function": ["name": "editList", "arguments": arguments],
          ]
          return try JSONSerialization.data(withJSONObject: [
            "choices": [["finish_reason": "tool_calls", "message": ["tool_calls": [call]]]]
          ])
        }
        try await api.test()
        mark("chat")
        let subscription = RemoteAPI(
          endpoint: Endpoint(
            address: SignInAttempt.resource, key: "dummy", model: "fixture", style: .responses),
          subscription: true
        ) { _ in
          let call: JSONObject = [
            "call_id": "c", "type": "function_call", "name": "editList", "arguments": arguments,
          ]
          let reply: JSONObject = [
            "type": "response.completed", "response": ["status": "completed", "output": [call]],
          ]
          return Data("data: ".utf8) + (try JSONSerialization.data(withJSONObject: reply))
            + Data("\n\n".utf8)
        }
        try await subscription.test()
        mark("stream")
        let server = CallbackServer()
        defer { server.stop() }
        let port = try await server.start()
        mark("bound")
        let attempt = try SignInAttempt(port: port, host: "urn:uuid:" + id.uuidString, client: nil)
        var accepted = false
        server.receive = { url in accepted = (try? attempt.validate(url).client) == "test" }
        let callback = URL(
          string: attempt.callback + "?code=example&client_id=test&state=" + attempt.state)!
        let req = URLRequest(url: callback, timeoutInterval: 6)
        let (_, response) = try await URLSession(configuration: .ephemeral).data(for: req)
        try await Task.sleep(for: .milliseconds(150))
        guard accepted, (response as? HTTPURLResponse)?.statusCode == 200 else {
          throw RemoteError.oauth
        }
        mark("callback PASS")
      } catch { mark("FAIL") }
    }
  }
#endif
