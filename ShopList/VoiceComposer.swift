import SwiftUI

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
      EntryOverlayComposer(text: $draft, voiceMode: true, placeholder: label,
                           onCancel: { recording = false }) {
        text = draft.clean
        recording = false
      }
      .padding(.horizontal, 22)
      .padding(.top, 30)
      .padding(.bottom, 12)
      .frame(maxHeight: .infinity)
      .presentationDetents([.medium, .large])
      .presentationBackground(.thinMaterial)
    }
  }
}
