import Foundation
import FoundationModels

@Generable
private enum Action {
  case add, setQuantity, check, uncheck, remove, reportEmpty, reportPlenty
}

@Generable
private struct Change {
  var action: Action
  @Guide(
    description:
      "Existing list row number from readList. Omit for new products and inventory reports.")
  var row: Int?
  @Guide(
    description:
      "One product name, including brand, in the user's original language. Exclude amounts and verbs."
  )
  var product: String?
  @Guide(description: "Positive decimal digits only, using a decimal point. Omit if unspecified.")
  var quantity: String?
  @Guide(
    description: "Unit for this quantity only. Use kg, g, L, mL or the original counting unit.")
  var unit: String?
  @Guide(description: "Short category for new products in the user's language. Omit if unknown.")
  var category: String?
}

private struct ReadList: Tool {
  let draft: Draft
  let name = "readList"
  let description = "Read the current shopping list, twenty rows per page. Start with page 0."
  @Generable struct Arguments { var page: Int }
  func call(arguments: Arguments) async throws -> String {
    try await draft.read(page: arguments.page)
  }
}

private struct EditList: Tool {
  let draft: Draft
  let name = "editList"
  let description =
    "Stage shopping list edits or inventory observations for user review. Send one change per product in a single batch."
  @Generable struct Arguments { var changes: [Change] }
  func call(arguments: Arguments) async throws -> String {
    try await draft.stage(
      arguments.changes.map { c in
        guard let action = ToolAction(rawValue: String(describing: c.action)) else {
          throw ListError.invalid
        }
        return WireChange(
          action: action, row: c.row, product: c.product, quantity: c.quantity, unit: c.unit,
          category: c.category)
      })
  }
}

enum ShoppingAssistant {
  enum Status: String {
    case ready, appDisabled, deviceNotEligible, appleIntelligenceNotEnabled, modelNotReady, unknown
    var message: String { L("model." + rawValue) }
  }
  static var status: Status { Provider.current == .apple ? appleStatus : .ready }
  static var appleStatus: Status {
    if UserDefaults.standard.object(forKey: "classify") as? Bool == false { return .appDisabled }
    switch SystemLanguageModel.default.availability {
    case .available: return .ready
    case .unavailable(.deviceNotEligible): return .deviceNotEligible
    case .unavailable(.appleIntelligenceNotEnabled): return .appleIntelligenceNotEnabled
    case .unavailable(.modelNotReady): return .modelNotReady
    @unknown default: return .unknown
    }
  }
  static var available: Bool { status == .ready }
  #if DEBUG
    static func reportIfRequested() {
      guard let token = ProcessInfo.processInfo.environment["SHOPLIST_MODEL_CHECK"],
        let id = UUID(uuidString: token)
      else { return }
      let path = URL.cachesDirectory.appending(path: "model-" + id.uuidString + ".txt")
      let capacity = try? URL.cachesDirectory.resourceValues(forKeys: [.volumeAvailableCapacityKey])
        .volumeAvailableCapacity
      let storage = capacity.map { $0 >= 7_000_000_000 ? "atLeast7GB" : "below7GB" } ?? "unknown"
      let report = status.rawValue + " freeSpace=" + storage
      try? report.write(to: path, atomically: true, encoding: .utf8)
    }
  #endif
  static func plan(_ input: String, book: Book, store: String, scope: ListPlan.Scope = .app)
    async throws -> ListPlan
  {
    guard available, !input.clean.isEmpty, input.count <= 512 else { throw ListError.invalid }
    if Provider.current != .apple {
      let api = try await Provider.api()
      return try await api.plan(input, book: book, store: store, scope: scope)
    }
    let draft = Draft(book: book, store: store)
    let session = LanguageModelSession(
      tools: [ReadList(draft: draft), EditList(draft: draft)],
      instructions: Prompts.shopping)
    try Task.checkCancellation()
    _ = try await session.respond(to: input, options: GenerationOptions(sampling: .greedy))
    try Task.checkCancellation()
    let plan = ListPlan(base: book, edits: try await draft.result())
    if !plan.edits.isEmpty {
      var copy = book
      try plan.apply(to: &copy, scope: scope)
    }
    return plan
  }
}

extension ListPlan {
  var preview: String {
    if edits.isEmpty {
      return base.visible.isEmpty ? L("empty") : base.visible.map(\.summary).joined(separator: "\n")
    }
    return edits.map { change in
      switch change {
      case .add(let item):
        return L("add") + " · " + item.summary
          + (item.category.isEmpty ? "" : " · " + item.category)
      case .stock(let name, let empty): return L(empty ? "reportedEmpty" : "plenty") + " · " + name
      case .quantity(let id, let q, let u):
        return (base.visible.first { $0.id == id }?.summary ?? "") + " → " + q + " " + u
      case .check(let id, let checked):
        return L(checked ? "basket" : "pending") + " · "
          + (base.visible.first { $0.id == id }?.summary ?? "")
      case .remove(let id):
        return L("delete") + " · " + (base.visible.first { $0.id == id }?.summary ?? "")
      }
    }.joined(separator: "\n")
  }
}
