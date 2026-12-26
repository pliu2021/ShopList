import SwiftUI

struct QuickEntry: View {
  let model: Model
  let store: String
  let voiceFirst: Bool
  @State private var name = ""
  @State private var plan: ListPlan?
  @State private var error: String?
  @State private var request: UUID?
  @State private var manual = false
  @State private var status = ShoppingAssistant.status
  @Environment(\.scenePhase) private var phase
  @State private var detent = PresentationDetent.height(320)
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var type
  var body: some View {
    NavigationStack {
      ScrollView {
        if let plan {
          Text(plan.preview).frame(maxWidth: .infinity, alignment: .leading).padding()
          HStack {
            Button(L("edit")) { self.plan = nil }.buttonStyle(.glass)
            if !plan.edits.isEmpty {
              Button(L("save")) {
                guard model.book == plan.base else {
                  self.plan = nil
                  error = L("changed")
                  return
                }
                if model.update({ try plan.apply(to: &$0) }) { dismiss() }
              }.buttonStyle(.glassProminent)
            }
          }
        } else if request != nil {
          VStack(spacing: 18) {
            Text(name)
            ProgressView()
            Button(L("cancel")) { request = nil }
          }.padding()
        } else {
          VoiceComposer(
            text: $name, voiceFirst: voiceFirst && name.isEmpty,
            placeholder: L(manual ? "name" : "quickHint"),
            submit: submit, canSubmit: manual || status == .ready)
          if Provider.current != .apple && !manual {
            Text(L("source." + Provider.current.rawValue)).font(.caption).foregroundStyle(
              .secondary)
          }
          if let error {
            Text(error).foregroundStyle(.secondary).font(.footnote).padding(.horizontal)
          }
          if manual {
            Text(L("noAI")).font(.footnote).foregroundStyle(.secondary).padding(.horizontal)
          } else if error != nil || status != .ready {
            if status != .ready {
              Text(status.message).font(.footnote).foregroundStyle(.secondary).padding(.horizontal)
              if status == .appDisabled {
                Button(L("model.enable")) {
                  UserDefaults.standard.set(true, forKey: "classify")
                  refresh()
                }
              } else {
                Button(L("retry")) { refresh() }
              }
            }
            Button(L("manual")) {
              manual = true
              error = nil
            }
          }
        }
      }.scrollBounceBehavior(.basedOnSize)
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(L(plan == nil ? "entry" : "preview")).navigationBarTitleDisplayMode(
          .inline
        )
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button(role: .cancel) {
              request = nil
              dismiss()
            }
          }
        }
        .alert(L("error"), isPresented: Binding(get: { model.failed }, set: { model.failed = $0 }))
      { Button(L("ok")) {} }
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
            if result.edits.count > 3 || result.edits.isEmpty { detent = .large }
          } catch {
            guard request == id, !Task.isCancelled else { return }
            refresh()
            self.error = status == .ready ? describe(error) : nil
          }
          request = nil
        }
        .onDisappear { request = nil }
    }
    .presentationDetents([.height(320), .large], selection: $detent)
    .onAppear { if type.isAccessibilitySize { detent = .large } }
    .presentationDragIndicator(.visible)
  }
  func refresh() { status = ShoppingAssistant.status }
  func submit() {
    guard request == nil, !name.clean.isEmpty else { return }
    error = nil
    if manual {
      let item = Item(name: name.clean, store: store)
      guard item.valid else {
        error = L("reviewEntry")
        return
      }
      plan = ListPlan(base: model.book, edits: [.add(item)])
    } else {
      refresh()
      guard status == .ready else { return }
      request = UUID()
    }
  }
}
