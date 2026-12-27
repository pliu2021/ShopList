import SwiftUI

/// The home list remains visible through the full-width lower material layer.
/// Recording and typing share the same layout, but never mix their controls.
struct QuickEntry: View {
  let model: Model
  let store: String
  let onClose: () -> Void
  let inputTopInset: CGFloat
  let inputTopPadding: CGFloat
  @State private var voiceMode: Bool
  @State private var name = ""
  @State private var plan: ListPlan?
  @State private var error: String?
  @State private var request: UUID?
  @State private var failedVoiceReview = false
  @State private var status = ShoppingAssistant.status
  @Environment(\.scenePhase) private var phase

  init(model: Model, store: String, voiceFirst: Bool, inputTopInset: CGFloat = 0, inputTopPadding: CGFloat = 30, onClose: @escaping () -> Void) {
    self.model = model
    self.store = store
    self.onClose = onClose
    self.inputTopInset = inputTopInset
    self.inputTopPadding = inputTopPadding
    _voiceMode = State(initialValue: voiceFirst)
  }

  private var placeholder: String {
    L(status == .ready ? "quickHint" : "offline.hint")
  }

  var body: some View {
    VStack(spacing: 12) {
      if let plan {
        // Confirmation is distinct from input. Nothing mutates until Save.
        HStack {
          Text(L("preview")).font(.headline)
          Spacer()
          Button(L("edit")) { editDraft() }
            .accessibilityIdentifier("entry.editDraft")
        }
        ScrollView {
          Text(plan.preview).font(.title2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
        }
        .scrollBounceBehavior(.basedOnSize)
        if let error { entryError(error) }
        HStack {
          EntryCancelButton(action: cancel)
          Spacer()
          EntryPrimaryButton(icon: "checkmark", label: "save", id: "entry.previewSave",
                             disabled: plan.edits.isEmpty) {
            guard model.book == plan.base else {
              self.plan = nil
              error = L("changed")
              failedVoiceReview = voiceMode
              return
            }
            if model.update({ try plan.apply(to: &$0) }) { onClose() }
          }
        }
      } else if request != nil {
        ScrollView {
          Text(name).font(.title2).frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        HStack {
          EntryCancelButton(action: cancel)
          Spacer()
          ProgressView().accessibilityLabel(L("preparing"))
        }
      } else if failedVoiceReview {
        ScrollView {
          VStack(alignment: .leading, spacing: 10) {
            Text(name).font(.title2)
            if let error { entryError(error) }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        HStack {
          EntryCancelButton(action: cancel)
          Spacer()
          EntryPrimaryButton(icon: "pencil", label: "edit", id: "entry.editDraft") {
            editDraft()
          }
        }
      } else {
        EntryOverlayComposer(text: $name, voiceMode: voiceMode, placeholder: placeholder,
                             error: error, allowLongReview: true, onCancel: cancel, submit: submit)
          .padding(.top, inputTopInset)
      }
    }
    .padding(.horizontal, 22)
    .padding(.top, plan == nil && request == nil && !failedVoiceReview ? inputTopPadding : 30)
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
        if status != .ready {
          // Keep the existing safe offline parser as an automatic fallback,
          // without a separate batch or literal-mode option in the input UI.
          offlinePlan()
        } else {
          self.error = describe(error)
          failedVoiceReview = voiceMode
        }
      }
      request = nil
    }
    .onDisappear { request = nil }
  }

  private func cancel() {
    request = nil
    onClose()
  }
  private func editDraft() {
    request = nil
    plan = nil
    failedVoiceReview = false
    error = nil
    // Editing a completed review is not a switch while recording.
    voiceMode = false
  }
  private func refresh() { status = ShoppingAssistant.status }
  private func offlinePlan() {
    do {
      plan = try OfflineEntry.add(name, book: model.book, store: store)
    } catch {
      self.error = L("reviewEntry")
      failedVoiceReview = voiceMode
    }
  }
  private func submit() {
    guard request == nil, !name.clean.isEmpty else { return }
    guard name.count <= 512 else {
      error = L("entry.tooLong")
      failedVoiceReview = voiceMode
      return
    }
    error = nil
    failedVoiceReview = false
    refresh()
    if status != .ready {
      offlinePlan()
    } else {
      request = UUID()
    }
  }
}

@MainActor private func entryError(_ message: String) -> some View {
  Text(message)
    .font(.footnote)
    .foregroundStyle(.secondary)
    .frame(maxWidth: .infinity, alignment: .leading)
}

private struct EntryCancelButton: View {
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      Image(systemName: "xmark")
        .font(.title3.weight(.semibold))
        .frame(width: 44, height: 44)
    }
    .buttonStyle(.glass)
    .buttonBorderShape(.circle)
    .accessibilityLabel(L("cancel"))
    .accessibilityIdentifier("entry.cancel")
  }
}

private struct EntryPrimaryButton: View {
  let icon: String
  let label: String
  let id: String
  var disabled = false
  var tint: Color? = nil
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      Image(systemName: icon)
        .font(.title3.weight(.semibold))
        .frame(width: 44, height: 44)
    }
    .buttonStyle(.glassProminent)
    .buttonBorderShape(.circle)
    .tint(tint)
    .disabled(disabled)
    .accessibilityLabel(L(label))
    .accessibilityIdentifier(id)
  }
}

/// One native surface. Voice has exactly Cancel and Stop; keyboard has exactly
/// Cancel and Send. Stop waits for the recognizer's final callback (or its
/// existing bounded timeout) before submitting the transcript for review.
struct EntryOverlayComposer: View {
  @Binding var text: String
  let voiceMode: Bool
  let placeholder: String
  var error: String? = nil
  var allowLongReview = false
  let onCancel: () -> Void
  let submit: () -> Void
  @State private var speech = SpeechInput()
  @State private var startTask: Task<Void, Never>?
  @State private var stopping = false
  @State private var localError: String?
  @AppStorage("speechLocale") private var language = ""
  @Environment(\.scenePhase) private var phase
  @FocusState private var focused: Bool

  private var locale: String {
    // Retain a previously selected language, otherwise use app locale.
    // No language switcher is exposed in either input surface.
    if !language.isEmpty { return language }
    switch Bundle.main.preferredLocalizations.first {
    case "zh-Hans": return "zh-CN"
    case "fr": return "fr-FR"
    default: return "en-US"
    }
  }

  private var transcriptPrompt: String {
    if stopping { return L("preparing") }
    if speech.active { return L(speech.listening ? "listening" : "preparing") }
    return placeholder
  }

  var body: some View {
    VStack(spacing: 10) {
      if voiceMode {
        ScrollViewReader { proxy in
          ScrollView {
            Text(text.isEmpty ? transcriptPrompt : text)
              .font(.title2)
              .foregroundStyle(text.isEmpty ? .secondary : .primary)
              .frame(maxWidth: .infinity, alignment: .leading)
              .accessibilityIdentifier("entry.transcript")
            Color.clear.frame(height: 1).id("transcriptEnd")
          }
          .scrollBounceBehavior(.basedOnSize)
          .onChange(of: text) { _, _ in proxy.scrollTo("transcriptEnd", anchor: .bottom) }
        }
      } else {
        ZStack(alignment: .topLeading) {
          if text.isEmpty {
            Text(placeholder)
              .font(.title2)
              .foregroundStyle(.secondary)
              .padding(.top, 8)
              .padding(.leading, 5)
              .allowsHitTesting(false)
              .accessibilityHidden(true)
          }
          TextEditor(text: $text)
            .font(.title2)
            .scrollContentBackground(.hidden)
            .background(.clear)
            .focused($focused)
            .accessibilityLabel(placeholder)
            .accessibilityIdentifier("entry.input")
        }
        .frame(maxHeight: .infinity)
      }
      if let localError { entryError(localError) }
      if text.count > 512 && localError == nil { entryError(L("entry.tooLong")) }
      if let error { entryError(error) }
      if voiceMode, let failure = speech.failure, localError == nil {
        entryError(L(failure == "noSpeech" ? "entry.voiceUnavailable" : failure))
      }
      HStack {
        EntryCancelButton {
          focused = false
          cancelSpeech()
          onCancel()
        }
        Spacer()
        if voiceMode {
          if stopping {
            ProgressView()
              .frame(width: 44, height: 44)
              .accessibilityLabel(L("preparing"))
          }
          EntryPrimaryButton(icon: "stop.fill", label: "stop", id: "entry.stop",
                             disabled: stopping || (!speech.active && text.clean.isEmpty),
                             tint: .red) {
            stopAndReview()
          }
        } else {
          EntryPrimaryButton(icon: "arrow.up", label: "send", id: "entry.submit",
                             disabled: text.clean.isEmpty || text.count > 512) {
            focused = false
            submit()
          }
        }
      }
    }
    .task {
      if voiceMode {
        #if SHOPLIST_SIMULATOR_TESTS && targetEnvironment(simulator)
          // Synthetic transcript exercises only UI and the offline review path.
          // It never invokes microphone permissions or a real recognition model.
          if ProcessInfo.processInfo.environment["SHOPLIST_UI_TEST_ID"] != nil {
            if let sample = ProcessInfo.processInfo.environment["SHOPLIST_UI_TEST_VOICE_TRANSCRIPT"] {
              text = sample
            }
            return
          }
        #endif
        begin()
      } else {
        focused = true
      }
    }
    .onChange(of: speech.active) { _, active in
      if !active && stopping { finishSubmission() }
    }
    .onChange(of: phase) { _, value in
      if value == .background { cancelSpeech() }
    }
    .onDisappear { cancelSpeech() }
  }

  private func cancelSpeech() {
    stopping = false
    startTask?.cancel()
    startTask = nil
    speech.cancel()
  }
  private func begin() {
    cancelSpeech()
    focused = false
    localError = nil
    let prefix = text.clean
    startTask = Task { @MainActor in
      guard !Task.isCancelled, voiceMode else { return }
      await speech.start(locale: locale) { result in
        text = prefix.isEmpty ? result : prefix + " " + result
      }
    }
  }
  private func stopAndReview() {
    guard !stopping else { return }
    stopping = true
    localError = nil
    if speech.active {
      // If the automatic timeout already began finalization, don't finish a
      // second time; await inactive so late transcript words are retained.
      if speech.listening || text.clean.isEmpty { speech.finish() }
    }
    if !speech.active { finishSubmission() }
  }
  private func finishSubmission() {
    guard stopping else { return }
    stopping = false
    startTask?.cancel()
    startTask = nil
    guard !text.clean.isEmpty else {
      localError = L("entry.noTranscript")
      return
    }
    guard allowLongReview || text.count <= 512 else {
      localError = L("entry.tooLong")
      return
    }
    submit()
  }
}
