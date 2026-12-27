import SwiftUI

/// The home list stays visible behind this lower-half material overlay. The same
/// surface is used for dictation, keyboard entry and the existing edit preview.
struct QuickEntry: View {
  let model: Model
  let store: String
  let onClose: () -> Void
  @State private var voiceMode: Bool
  @State private var name = ""
  @State private var plan: ListPlan?
  @State private var error: String?
  @State private var request: UUID?
  @State private var manual = false
  @State private var literal = false
  @State private var status = ShoppingAssistant.status
  @Environment(\.scenePhase) private var phase

  init(model: Model, store: String, voiceFirst: Bool, onClose: @escaping () -> Void) {
    self.model = model
    self.store = store
    self.onClose = onClose
    _voiceMode = State(initialValue: voiceFirst)
  }

  var placeholder: String {
    L(literal ? "name" : (manual || status != .ready ? "offline.hint" : "quickHint"))
  }

  var body: some View {
    VStack(spacing: 10) {
      HStack {
        Button {
          request = nil
          onClose()
        } label: {
          Image(systemName: "xmark").font(.body.weight(.semibold))
            .frame(width: 44, height: 44)
        }.buttonStyle(.glass).buttonBorderShape(.circle)
          .accessibilityLabel(L("cancel")).accessibilityIdentifier("entry.cancel")
        Spacer()
        if plan == nil && request == nil {
          Menu {
            if manual || status != .ready {
              Button(L(literal ? "offline.batch" : "offline.literal")) {
                manual = true
                literal.toggle()
                error = nil
              }
            }
            if status == .ready {
              Button(L(manual ? "offline.useAI" : "offline.batch")) {
                manual.toggle()
                literal = false
                error = nil
              }.accessibilityIdentifier(manual ? "entry.ai" : "entry.offline")
            } else if status == .appDisabled {
              Button(L("model.enable")) {
                UserDefaults.standard.set(true, forKey: "classify")
                refresh()
              }
            } else {
              Button(L("retry")) { refresh() }
            }
          } label: {
            Image(systemName: "ellipsis").font(.body.weight(.semibold))
              .frame(width: 44, height: 44)
          }.buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel(L("menu"))
        }
      }
      if let plan {
        ScrollView {
          Text(plan.preview).font(.title3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
        }.scrollBounceBehavior(.basedOnSize)
        HStack {
          Button(L("edit")) { self.plan = nil }.buttonStyle(.glass)
          Spacer()
          if !plan.edits.isEmpty {
            Button(L("save")) {
              guard model.book == plan.base else {
                self.plan = nil
                error = L("changed")
                return
              }
              if model.update({ try plan.apply(to: &$0) }) { onClose() }
            }.buttonStyle(.glassProminent).accessibilityIdentifier("entry.previewSave")
          }
        }
      } else if request != nil {
        ScrollView {
          Text(name).font(.title2).frame(maxWidth: .infinity, alignment: .leading)
        }.scrollBounceBehavior(.basedOnSize)
        HStack {
          ProgressView()
          Spacer()
          Button(L("cancel")) { request = nil }.buttonStyle(.glass)
        }
      } else {
        EntryOverlayComposer(
          text: $name, voiceMode: $voiceMode, placeholder: placeholder,
          submit: submit
        )
      }
      if let error {
        Text(error).font(.footnote).foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .padding(.horizontal, 22)
    .padding(.top, 14)
    .padding(.bottom, 12)
    .alert(L("error"), isPresented: Binding(get: { model.failed }, set: { model.failed = $0 })) {
      Button(L("ok")) {}
    }
    .task(id: phase) {
      guard phase == .active else { return }
      refresh()
      while status == .modelNotReady {
        do { try await Task.sleep(for: .seconds(5)) } catch { return }
        refresh()
      }
    }
    .task(id: request) {
      guard let id = request else { return }
      do {
        let result = try await ShoppingAssistant.plan(name, book: model.book, store: store)
        guard request == id, !Task.isCancelled else { return }
        plan = result
      } catch {
        guard request == id, !Task.isCancelled else { return }
        refresh()
        self.error = status == .ready ? describe(error) : nil
      }
      request = nil
    }
    .onDisappear { request = nil }
  }

  func refresh() { status = ShoppingAssistant.status }
  func submit() {
    guard request == nil, !name.clean.isEmpty, name.count <= 512 else { return }
    error = nil
    refresh()
    if literal {
      let item = Item(name: name.clean, store: store)
      guard item.valid else {
        error = L("reviewEntry")
        return
      }
      plan = ListPlan(base: model.book, edits: [.add(item)])
    } else if manual || status != .ready {
      do {
        plan = try OfflineEntry.add(name, book: model.book, store: store)
      } catch { self.error = L("reviewEntry") }
    } else {
      request = UUID()
    }
  }
}

/// One large text surface with two explicit modes; speech never creates or
/// focuses a text field. Stopping speech keeps the final transcript visible.
private struct EntryOverlayComposer: View {
  @Binding var text: String
  @Binding var voiceMode: Bool
  let placeholder: String
  let submit: () -> Void
  @State private var speech = SpeechInput()
  @State private var startTask: Task<Void, Never>?
  @AppStorage("speechLocale") private var language = ""
  @Environment(\.scenePhase) private var phase
  @FocusState private var focused: Bool
  private var locale: String {
    if !language.isEmpty { return language }
    switch Bundle.main.preferredLocalizations.first {
    case "zh-Hans": return "zh-CN"
    case "fr": return "fr-FR"
    default: return "en-US"
    }
  }
  private var canSubmit: Bool {
    !speech.active && !text.clean.isEmpty && text.count <= 512
  }

  var body: some View {
    VStack(spacing: 8) {
      if voiceMode {
        ScrollViewReader { proxy in
          ScrollView {
            Text(text.isEmpty ? (speech.active ? L(speech.listening ? "listening" : "preparing") : placeholder) : text)
              .font(.title2)
              .foregroundStyle(text.isEmpty ? .secondary : .primary)
              .frame(maxWidth: .infinity, alignment: .leading)
              .accessibilityIdentifier("entry.transcript")
              .textSelection(.enabled)
            Color.clear.frame(height: 1).id("transcriptEnd")
          }
          .scrollBounceBehavior(.basedOnSize)
          .onChange(of: text) { _, _ in proxy.scrollTo("transcriptEnd", anchor: .bottom) }
        }
      } else {
        ZStack(alignment: .topLeading) {
          if text.isEmpty {
            Text(placeholder)
              .font(.title2).foregroundStyle(.secondary)
              .padding(.top, 8).padding(.leading, 5)
              .allowsHitTesting(false).accessibilityHidden(true)
          }
          TextEditor(text: $text)
            .font(.title2)
            .scrollContentBackground(.hidden)
            .background(.clear)
            .focused($focused)
            .task { focused = true }
            .accessibilityLabel(placeholder)
            .accessibilityIdentifier("entry.input")
        }
        .frame(maxHeight: .infinity)
      }
      if let failure = speech.failure, voiceMode {
        Text(L(failure)).font(.footnote).foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      HStack(spacing: 12) {
        if voiceMode {
          // The current dictation language is deliberately not shown in the
          // normal composition surface; the globe is an optional language menu.
          Menu {
            ForEach(["zh-CN", "en-US", "fr-FR"], id: \.self) { code in
              Button(title(code)) {
                language = code
                begin(code)
              }
            }
          } label: {
            Image(systemName: "globe").frame(width: 40, height: 40)
          }.buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel(L("language"))
          Button {
            cancelSpeech()
            voiceMode = false
          } label: {
            Image(systemName: "keyboard").frame(width: 40, height: 40)
          }.buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel(L("keyboard"))
        } else {
          Button {
            focused = false
            voiceMode = true
          } label: {
            Image(systemName: "mic.fill").frame(width: 40, height: 40)
          }.buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel(L("voice"))
        }
        Spacer()
        if voiceMode {
          if speech.active {
            Button {
              speech.finish()
            } label: {
              Image(systemName: "stop.fill").frame(width: 40, height: 40)
            }.buttonStyle(.glassProminent).buttonBorderShape(.circle).tint(.red)
              .accessibilityLabel(L("stop")).accessibilityIdentifier("entry.stop")
          } else {
            Button {
              begin(locale)
            } label: {
              Image(systemName: "mic.fill").frame(width: 40, height: 40)
            }.buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel(L("voice"))
          }
        }
        Button {
          focused = false
          submit()
        } label: {
          Image(systemName: "arrow.up").font(.title3.bold()).frame(width: 40, height: 40)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.circle)
        .accessibilityLabel(L("save"))
        .accessibilityIdentifier("entry.submit")
        .disabled(!canSubmit)
      }
    }
    .task {
      if voiceMode {
        if text.isEmpty { begin(locale) }
      } else {
        focused = true
      }
    }
    .onChange(of: voiceMode) { _, voice in
      if voice {
        focused = false
        begin(locale)
      } else {
        cancelSpeech()
        focused = true
      }
    }
    .onChange(of: phase) { _, value in
      if value == .background { cancelSpeech() }
    }
    .onDisappear { cancelSpeech() }
  }

  private func title(_ code: String) -> String {
    code == "zh-CN" ? "普通话" : code == "fr-FR" ? "Français" : "English"
  }
  private func cancelSpeech() {
    startTask?.cancel()
    startTask = nil
    speech.cancel()
  }
  private func begin(_ code: String) {
    cancelSpeech()
    focused = false
    let prefix = text.clean
    startTask = Task { @MainActor in
      guard !Task.isCancelled, voiceMode else { return }
      await speech.start(locale: code) { result in
        text = prefix.isEmpty ? result : prefix + " " + result
      }
    }
  }
}
