import SwiftUI

struct VoiceComposer: View {
  @Binding var text: String
  let voiceFirst: Bool
  let placeholder: String
  let submit: () -> Void
  var canSubmit = true
  @ScaledMetric(relativeTo: .title3) private var previewHeight = 78.0
  @State private var speech = SpeechInput()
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
  var body: some View {
    VStack(spacing: 12) {
      HStack(spacing: 8) {
        if speech.active {
          ScrollViewReader { proxy in
            ScrollView {
              Text(text.isEmpty ? L(speech.listening ? "listening" : "preparing") : text)
                .foregroundStyle(text.isEmpty ? .secondary : .primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .id("transcript")
            }
            .frame(height: previewHeight)
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: text) { proxy.scrollTo("transcript", anchor: .bottom) }
          }
          Button {
            speech.finish()
          } label: {
            Image(systemName: "stop.fill").frame(width: 30, height: 30)
          }.buttonStyle(.glassProminent).disabled(!speech.listening && !text.isEmpty).tint(.red).buttonBorderShape(.circle).accessibilityLabel(
            L("stop"))
        } else {
          TextField(placeholder, text: $text, axis: .vertical).focused($focused)
            .lineLimit(1...3).submitLabel(.done).onSubmit(submit).accessibilityIdentifier("entry.input")
          Button(action: submit) {
            Image(systemName: "arrow.up").font(.title3.bold()).frame(width: 30, height: 30)
          }.buttonStyle(.glassProminent).buttonBorderShape(.circle).accessibilityLabel(L("save"))
            .disabled(!canSubmit || text.clean.isEmpty || text.count > 512).accessibilityIdentifier("entry.submit")
        }
      }.font(.title3).padding(.leading, 16).padding(8)
        .background(.background, in: RoundedRectangle(cornerRadius: 28))
      HStack {
        Menu {
          ForEach(["zh-CN", "en-US", "fr-FR"], id: \.self) { code in
            Button(title(code)) {
              language = code
              focused = false
              begin(code)
            }
          }
        } label: {
          Label(title(locale), systemImage: "globe").lineLimit(1)
        }
        Spacer()
        if speech.active || !focused {
          Button {
            speech.cancel()
            focused = true
          } label: {
            Image(systemName: "keyboard").frame(width: 44, height: 44)
          }.accessibilityLabel(L("keyboard"))
        }
        if !speech.active {
          Button {
            begin(locale)
          } label: {
            Image(systemName: "mic.fill").frame(width: 44, height: 44)
          }.accessibilityLabel(L("voice"))
        }
      }.padding(.horizontal, 8)
      if let error = speech.failure {
        Text(L(error)).font(.footnote).foregroundStyle(.secondary).fixedSize(
          horizontal: false, vertical: true)
      }
    }
    .padding(.horizontal, 20).padding(.top, 10)
    .task { if voiceFirst { await listen(locale) } else { focused = true } }
    .onChange(of: speech.failure) { _, value in if value != nil { focused = true } }
    .onChange(of: phase) { _, value in if value == .background { speech.cancel() } }
    .onDisappear { speech.cancel() }
  }
  func title(_ code: String) -> String {
    code == "zh-CN" ? "普通话" : code == "fr-FR" ? "Français" : "English"
  }
  func begin(_ code: String) { Task { await listen(code) } }
  func listen(_ code: String) async {
    focused = false
    let prefix = text.clean
    await speech.start(locale: code) { result in
      text = prefix.isEmpty ? result : prefix + " " + result
    }
  }
}

// Secondary fields share a single microphone action while editing.
struct SpokenField: View {
  let label: String
  @Binding var text: String
  @FocusState private var focused: Bool
  @State private var recording = false
  @State private var draft = ""
  init(_ label: String, text: Binding<String>) {
    self.label = label
    self._text = text
  }
  var body: some View {
    HStack(spacing: 0) {
      TextField(label, text: $text).focused($focused)
      if focused {
        Button {
          draft = ""
          focused = false
          recording = true
        } label: {
          Image(systemName: "mic.fill").frame(width: 44, height: 44)
        }
        .buttonStyle(.borderless).accessibilityLabel(L("voice") + " " + label)
      }
    }.sheet(isPresented: $recording) {
      NavigationStack {
        VoiceComposer(text: $draft, voiceFirst: true, placeholder: label) {
          text = draft.clean
          recording = false
        }.frame(maxHeight: .infinity, alignment: .top)
          .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
          .navigationTitle(label).navigationBarTitleDisplayMode(.inline)
          .toolbar {
            ToolbarItem(placement: .cancellationAction) {
              Button(role: .cancel) { recording = false }
            }
          }
      }.presentationDetents([.medium, .large])
    }
  }
}
