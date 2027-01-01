import SwiftUI

func describe(_ error: Error) -> String {
  if let remote = error as? RemoteError { return L("api." + remote.rawValue) }
  if error is URLError { return L("api.network") }
  if error is DecodingError { return L("api.tools") }
  return L("reviewEntry")
}

struct ProviderSettings: View {
  @Environment(\.dismiss) private var dismiss
  @State private var choice = Provider.current
  @State private var endpoint = Endpoint()
  @State private var saved = Endpoint()
  @State private var message = ""
  @State private var result = false
  @State private var checking = false
  @State private var allowRead = Provider.readAllowed
  @State private var modelName = UserDefaults.standard.string(forKey: "chatGPT.model") ?? ""
  @State private var connected = false
  @State private var testTask: Task<Void, Never>?
  @AppStorage("classify") private var appleEnabled = true
  @Environment(\.scenePhase) private var phase
  @State private var status = ShoppingAssistant.appleStatus
  var body: some View {
    Form {
      Picker(L("source"), selection: $choice) {
        ForEach(Provider.allCases, id: \.self) { p in Text(L("source." + p.rawValue)).tag(p) }
      }
      switch choice {
      case .apple:
        Section {
          Toggle(L("classify"), isOn: $appleEnabled)
            .onChange(of: appleEnabled) { _, _ in status = ShoppingAssistant.appleStatus }
            .onChange(of: phase) { _, _ in status = ShoppingAssistant.appleStatus }
          if appleEnabled {
            Text(status.message).font(.footnote).foregroundStyle(.secondary)
            if status != .ready { Button(L("retry")) { status = ShoppingAssistant.appleStatus } }
          }
        } footer: {
          Text(L("classifyHint"))
        }
      case .custom: custom
      case .chatGPT: ChatLoginView(selectedModel: $modelName, connected: $connected)
      }
      if choice != .apple {
        Section {
          Toggle(L("shareRows"), isOn: $allowRead)
        } footer: {
          Text(L("privacyCloud"))
        }
        Section {
          Button {
            test()
          } label: {
            HStack {
              Text(L("testAPI"))
              if checking { ProgressView() }
            }
          }
          .disabled(checking || (choice == .chatGPT && (!connected || modelName.isEmpty)))
        } footer: {
          Text(L("cost"))
        }
      }
    }
    .navigationTitle(L("entry")).navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .confirmationAction) {
        Button(L("save")) { save() }.disabled(checking)
      }
    }
    .onAppear {
      do {
        saved = try Vault.get("endpoint", as: Endpoint.self) ?? Endpoint()
        endpoint = saved
      } catch { show(describe(error)) }
    }
    .onChange(of: choice) { _, new in
      testTask?.cancel()
      checking = false
      allowRead = UserDefaults.standard.bool(forKey: "shareList." + new.rawValue)
    }
    .onDisappear { testTask?.cancel() }
    .alert(message, isPresented: $result) { Button(L("ok")) {} }
  }

  var custom: some View {
    Section {
      Picker(L("protocol"), selection: $endpoint.style) {
        Text("Chat Completions").tag(APIStyle.chat)
        Text("Responses").tag(APIStyle.responses)
      }
      TextField(L("baseURL"), text: $endpoint.address).keyboardType(.URL)
        .onChange(of: endpoint.address) { old, new in
          if old.clean != new.clean && new != saved.address { endpoint.key = "" }
          if new == saved.address && endpoint.key.isEmpty { endpoint.key = saved.key }
        }
      SecureField("API Key", text: $endpoint.key).textContentType(.password)
      TextField(L("modelName"), text: $endpoint.model)
      if !saved.address.isEmpty {
        Button(L("forgetAPI"), role: .destructive) {
          do {
            try Vault.remove("endpoint")
            saved = Endpoint()
            endpoint = saved
            if Provider.current == .custom {
              UserDefaults.standard.removeObject(forKey: "provider")
            }
          } catch { show(describe(error)) }
        }
      }
    } footer: {
      Text(L("apiHelp"))
    }
    .autocorrectionDisabled().textInputAutocapitalization(.never).disabled(checking)
  }
  func show(_ text: String) {
    message = text
    result = true
  }
  func save() {
    do {
      switch choice {
      case .custom:
        try endpoint.validate()
        try Vault.set("endpoint", endpoint)
      case .chatGPT:
        guard connected, !modelName.isEmpty else { throw RemoteError.configuration }
        UserDefaults.standard.set(modelName, forKey: "chatGPT.model")
      case .apple: break
      }
      UserDefaults.standard.set(allowRead, forKey: "shareList." + choice.rawValue)
      UserDefaults.standard.set(choice.rawValue, forKey: "provider")
      UserDefaults.standard.set(UserDefaults.standard.integer(forKey: "inventoryProviderRevision") + 1, forKey: "inventoryProviderRevision")
      dismiss()
    } catch { show(describe(error)) }
  }
  func test() {
    checking = true
    testTask = Task {
      defer { if !Task.isCancelled { checking = false } }
      do {
        let api: RemoteAPI
        if choice == .custom {
          api = RemoteAPI(endpoint: endpoint)
        } else {
          api = try await ChatAccount.shared.api(model: modelName, allowRead: false)
        }
        try await api.test()
        if !Task.isCancelled { show(L("testOK")) }
      } catch { if !Task.isCancelled { show(describe(error)) } }
    }
  }
}
