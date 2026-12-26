import Network
import SafariServices
import SwiftUI

// The public client flow requires a local HTTP callback. Bind only the IPv4
// loopback interface and accept only the exact attempt's host, path and state.
@MainActor final class CallbackServer {
  private var server: NWListener?
  private var pending: CheckedContinuation<UInt16, Error>?
  private var clients: [ObjectIdentifier: NWConnection] = [:]
  var receive: ((URL) -> Void)?
  func start() async throws -> UInt16 {
    let parameters = NWParameters.tcp
    parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
    let listener = try NWListener(using: parameters)
    server = listener
    listener.stateUpdateHandler = { [weak self] state in
      Task { @MainActor in
        guard let self, let pending = self.pending else { return }
        switch state {
        case .ready:
          self.pending = nil
          if let port = self.server?.port {
            pending.resume(returning: port.rawValue)
          } else {
            pending.resume(throwing: RemoteError.oauth)
          }
        case .failed, .cancelled:
          self.pending = nil
          pending.resume(throwing: RemoteError.oauth)
        default: break
        }
      }
    }
    listener.newConnectionHandler = { [weak self] connection in
      Task { @MainActor in self?.accept(connection) }
    }
    return try await withCheckedThrowingContinuation { continuation in
      pending = continuation
      listener.start(queue: .main)
    }
  }
  private func accept(_ connection: NWConnection) {
    guard server != nil, clients.count < 6 else {
      connection.cancel()
      return
    }
    let id = ObjectIdentifier(connection)
    clients[id] = connection
    connection.start(queue: .main)
    read(connection, Data())
    Task { [weak self] in
      try? await Task.sleep(for: .seconds(8))
      self?.clients.removeValue(forKey: id)?.cancel()
    }
  }
  private func read(_ connection: NWConnection, _ bytes: Data) {
    connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) {
      [weak self] chunk, _, finished, error in
      Task { @MainActor in
        guard let self, let port = self.server?.port, let chunk, error == nil else {
          connection.cancel()
          return
        }
        let data = bytes + chunk
        guard data.count <= 16384 else {
          connection.cancel()
          return
        }
        let raw = String(decoding: data, as: UTF8.self)
        guard raw.contains("\r\n\r\n") else {
          if !finished { self.read(connection, data) } else { connection.cancel() }
          return
        }
        let lines = raw.components(separatedBy: "\r\n")
        let fields = lines[0].split(separator: " ")
        guard fields.count == 3, fields[0] == "GET", fields[1].hasPrefix("/auth/callback?"),
          lines.contains(where: { $0.lowercased() == "host: 127.0.0.1:\(port.rawValue)" }),
          let url = URL(string: "http://127.0.0.1:\(port.rawValue)" + fields[1])
        else {
          connection.cancel()
          return
        }
        let reply =
          "HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\nReturn to ShopList."
        connection.send(
          content: Data(reply.utf8),
          completion: .contentProcessed { [weak self] _ in
            connection.cancel()
            Task { @MainActor in self?.receive?(url) }
          })
      }
    }
  }
  func stop() {
    pending?.resume(throwing: CancellationError())
    pending = nil
    receive = nil
    server?.cancel()
    server = nil
    clients.values.forEach { $0.cancel() }
    clients.removeAll()
  }
}
private struct LoginPage: Identifiable {
  let id = UUID()
  let url: URL
}
private struct BrowserSheet: UIViewControllerRepresentable {
  let url: URL
  func makeUIViewController(context: Context) -> SFSafariViewController {
    SFSafariViewController(url: url)
  }
  func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

struct ChatLoginView: View {
  @Binding var selectedModel: String
  @Binding var connected: Bool
  @State private var models: [Catalog.Model] = []
  @State private var email = ""
  @State private var page: LoginPage?
  @State private var listener: CallbackServer?
  @State private var message = ""
  @State private var busy = false
  @State private var operation: Task<Void, Never>?
  @State private var timer: Task<Void, Never>?
  var body: some View {
    Section {
      if connected {
        Label(email.isEmpty ? L("signedIn") : email, systemImage: "person.crop.circle")
        if !models.isEmpty {
          Picker(L("modelName"), selection: $selectedModel) {
            ForEach(models, id: \.slug) { entry in Text(entry.display_name).tag(entry.slug) }
          }
        }
        Button(L("reloadModels")) { run { try await load() } }
        Button(L("logout"), role: .destructive) {
          run {
            let success = try await ChatAccount.shared.signOut()
            if Provider.current == .chatGPT {
              UserDefaults.standard.removeObject(forKey: "provider")
            }
            UserDefaults.standard.removeObject(forKey: "chatGPT.model")
            models = []
            selectedModel = ""
            connected = false
            email = ""
            if !success { message = L("revokeFailed") }
          }
        }
      } else {
        Button("Continue with ChatGPT") { start() }
      }
      if busy { ProgressView() }
      if !message.isEmpty { Text(message).font(.footnote).foregroundStyle(.secondary) }
    } footer: {
      Text(L("planHelp"))
    }
    .disabled(busy)
    .task {
      do {
        if let identity = try await ChatAccount.shared.identity() {
          email = identity
          connected = true
          if selectedModel.isEmpty {
            try await load()
          } else {
            models = [
              Catalog.Model(slug: selectedModel, display_name: selectedModel, visibility: "list")
            ]
          }
        } else {
          connected = false
        }
      } catch { message = describe(error) }
    }
    .sheet(item: $page, onDismiss: { if listener != nil { stop() } }) { value in
      BrowserSheet(url: value.url).ignoresSafeArea()
    }
    .onDisappear {
      if page == nil {
        operation?.cancel()
        stop()
      }
    }
  }
  func load() async throws {
    models = try await ChatAccount.shared.catalog()
    if !models.contains(where: { $0.slug == selectedModel }) {
      selectedModel = models.first?.slug ?? ""
    }
  }
  func run(_ body: @escaping @MainActor () async throws -> Void) {
    busy = true
    message = ""
    operation = Task { @MainActor in
      defer { busy = false }
      do { try await body() } catch { message = describe(error) }
    }
  }
  func stop() {
    timer?.cancel()
    timer = nil
    listener?.stop()
    listener = nil
    page = nil
  }
  func start() {
    run {
      let server = CallbackServer()
      listener = server
      do {
        let port = try await server.start()
        let attempt = try await ChatAccount.shared.attempt(port: port)
        try Task.checkCancellation()
        server.receive = { url in
          guard
            let state = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(
              where: { $0.name == "state" })?.value, state == attempt.state
          else { return }
          stop()
          run {
            try await ChatAccount.shared.signIn(attempt, url: url)
            email = try await ChatAccount.shared.identity() ?? ""
            connected = true
            try await load()
          }
        }
        page = LoginPage(url: attempt.authorize)
        timer = Task {
          do { try await Task.sleep(for: .seconds(300)) } catch { return }
          stop()
          message = L("api.expired")
        }
      } catch {
        stop()
        throw error
      }
    }
  }
}
