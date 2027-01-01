import AppIntents
import Foundation

@MainActor private func shop() throws -> Model {
  let model = Model.shared
  model.open()
  guard model.ready else { throw ShortcutFailure.unavailable }
  return model
}
private enum ShortcutFailure: Error, LocalizedError {
  case unavailable, review, noModel
  var errorDescription: String? {
    self == .noModel
      ? ShoppingAssistant.status.message : L(self == .review ? "reviewEntry" : "error")
  }
}

struct AddShoppingItems: AppIntent {
  static let title: LocalizedStringResource = "Add shopping items"
  static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }
  @Parameter(title: "Items", requestValueDialog: "What do you need?") var text: String
  @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
    let model = try shop()
    let plan: ListPlan
    do {
      if ShoppingAssistant.available {
        do { plan = try await ShoppingAssistant.plan(text, book: model.book, store: "", scope: .add) }
        catch is CancellationError { throw CancellationError() }
        catch { plan = try OfflineEntry.add(text, book: model.book) }
      } else { plan = try OfflineEntry.add(text, book: model.book) }
    } catch { throw ShortcutFailure.review }
    guard !plan.edits.isEmpty else { throw ShortcutFailure.review }
    let preview = plan.preview
    try await requestConfirmation(dialog: "\(preview)")
    try Task.checkCancellation()
    guard model.update({ try plan.apply(to: &$0, scope: .add) }) else {
      throw ShortcutFailure.unavailable
    }
    let response = L("recorded") + " " + preview
    return .result(dialog: "\(response)")
  }
}
struct GetShoppingList: AppIntent {
  static let title: LocalizedStringResource = "Read shopping list"
  static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }
  @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String>
    & ProvidesDialog
  {
    let list = try shop().rows.map(\.summary).joined(separator: ", ")
    let response = list.isEmpty ? L("empty") : list
    return .result(value: response, dialog: "\(response)")
  }
}
struct GetPurchaseSuggestions: AppIntent {
  static let title: LocalizedStringResource = "Check restock suggestions"
  static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }
  @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String>
    & ProvidesDialog
  {
    let names = ShoppingPrediction.predictions(in: try shop().book).filter(\.due).map(\.name)
    let response =
      names.isEmpty ? L("insights.none") : L("insights.due") + " " + names.joined(separator: ", ")
    return .result(value: response, dialog: "\(response)")
  }
}
struct ReportInventory: AppIntent {
  static let title: LocalizedStringResource = "Report inventory"
  static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }
  @Parameter(
    title: "Inventory update", requestValueDialog: "What have you run out of or have plenty of?")
  var text: String
  @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
    let model = try shop()
    let plan: ListPlan
    do {
      if ShoppingAssistant.available {
        do { plan = try await ShoppingAssistant.plan(text, book: model.book, store: "", scope: .inventory) }
        catch is CancellationError { throw CancellationError() }
        catch { plan = try OfflineEntry.inventory(text, book: model.book) }
      } else { plan = try OfflineEntry.inventory(text, book: model.book) }
    } catch { throw ShortcutFailure.review }
    guard !plan.edits.isEmpty else { throw ShortcutFailure.review }
    let preview = plan.preview
    try await requestConfirmation(dialog: "\(preview)")
    try Task.checkCancellation()
    guard model.update({ try plan.apply(to: &$0, scope: .inventory) }) else {
      throw ShortcutFailure.unavailable
    }
    let response = L("recorded") + " " + preview
    return .result(dialog: "\(response)")
  }
}
struct OpenShoppingList: AppIntent {
  static let title: LocalizedStringResource = "Open shopping list"
  static var openAppWhenRun: Bool { true }
  func perform() async throws -> some IntentResult { .result() }
}
struct ShopShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: AddShoppingItems(), phrases: ["Add items to \(.applicationName)"],
      shortTitle: "Add shopping items", systemImageName: "plus")
    AppShortcut(
      intent: GetShoppingList(), phrases: ["Read my list in \(.applicationName)"],
      shortTitle: "Read shopping list", systemImageName: "list.bullet")
    AppShortcut(
      intent: ReportInventory(), phrases: ["Update inventory in \(.applicationName)"],
      shortTitle: "Report inventory", systemImageName: "shippingbox")
    AppShortcut(
      intent: GetPurchaseSuggestions(), phrases: ["What should I restock in \(.applicationName)"],
      shortTitle: "Check restock suggestions", systemImageName: "basket")
    AppShortcut(
      intent: OpenShoppingList(), phrases: ["Open my list in \(.applicationName)"],
      shortTitle: "Open shopping list", systemImageName: "list.bullet")
  }
}
