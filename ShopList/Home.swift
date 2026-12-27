import SwiftUI
import UniformTypeIdentifiers

func L(_ key: String) -> String { NSLocalizedString(key, comment: "") }

@MainActor @Observable final class Model {
  static let shared = Model()
  private var db: Storage?
  private(set) var rows: [Item] = []
  private(set) var transit: [UUID: Decimal] = [:]
  private(set) var book = Book() { didSet { rows = book.visible; transit = book.transitCoverage() } }
  var undo: Book?
  var failed = false
  var ready: Bool { db != nil }
  func open() {
    guard !ready else { return }
    failed = false
    do {
      var dir = URL.applicationSupportDirectory
      #if SHOPLIST_SIMULATOR_TESTS && targetEnvironment(simulator)
        if let raw = ProcessInfo.processInfo.environment["SHOPLIST_UI_TEST_ID"], let id = UUID(uuidString: raw) {
          dir = dir.appending(path: "ui-test-" + id.uuidString)
        }
      #endif
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      let storage = try Storage(url: dir.appending(path: "ShopList.store"))
      book = try storage.load()
      db = storage
      Task { await ReminderCoordinator.shared.sync() }
    } catch { failed = true }
  }
  @discardableResult func transact(remember: Bool = true, _ change: (inout Book) throws -> Void) throws
    -> Bool
  {
    guard let db else { throw ListError.stale }
    var next = book
    try change(&next)
    guard next != book else { return true }
    try db.commit(next, replacing: book)
    undo = remember ? book : nil
    let remindersChanged = book.planList != next.planList || book.placeList != next.placeList || book.pauseList != next.pauseList
    book = next
    if remindersChanged { Task { await ReminderCoordinator.shared.sync() } }
    return true
  }
  @discardableResult func update(remember: Bool = true, _ change: (inout Book) throws -> Void)
    -> Bool
  {
    do {
      return try transact(remember: remember, change)
    } catch {
      failed = true
      return false
    }
  }
}
@main struct ShopListApp: App {
  @UIApplicationDelegateAdaptor(ShoppingAppDelegate.self) private var delegate
  @State private var model = Model.shared
  var body: some Scene {
    WindowGroup {
      Group {
        if model.ready {
          Home(model: model)
        } else {
          ContentUnavailableView {
            Label(L("unavailable"), systemImage: "internaldrive")
          } actions: {
            Button(L("retry")) { model.open() }
          }
        }
      }.task {
        #if DEBUG
          ShoppingAssistant.reportIfRequested()
          await DeviceCheck.run()
        #endif
        #if SHOPLIST_SIMULATOR_TESTS && targetEnvironment(simulator)
          SimulatorSmoke.run()
        #endif
        if !model.ready { model.open() }
      }
    }
  }
}
enum Panel: Identifiable {
  case edit(Item)
  case history, share, backup, categories, assistant, receipts, orders, insights, plans, privacy
  var id: String { String(describing: self) }
}
struct Home: View {
  @Bindable var model: Model
  @State private var panel: Panel?
  @State private var reminders = ReminderCoordinator.shared
  private enum InputMode: String, Identifiable {
    case voice, keyboard
    var id: String { rawValue }
  }
  @State private var inputMode: InputMode?
  @State private var completed: UUID?
  @State private var suggestions: [PurchasePrediction] = []
  @State private var forecastDay = ShoppingDay(Date(), zone: .current)
  @Environment(\.scenePhase) private var scenePhase
  private struct ForecastKey: Equatable { let book: Book; let day: ShoppingDay }
  @Environment(\.accessibilityReduceMotion) private var reduce
  var motion: Animation? { reduce ? nil : .snappy(duration: 0.36) }

  @State private var expanded = true
  @AppStorage("filter") private var filter = ""
  var rows: [Item] { model.rows }
  var stores: [String] { Set(rows.map(\.store).filter { !$0.isEmpty }).sorted() }
  var active: String { stores.contains(filter) ? filter : "" }
  var pending: [Item] {
    let store = active
    return rows.filter {
      $0.check == nil && (store.isEmpty || $0.store.isEmpty || $0.store == store)
    }
  }
  var basket: [Item] { model.book.cart(at: active) }
  var other: [Item] {
    let store = active
    return rows.filter {
      !store.isEmpty && !$0.store.isEmpty && $0.store != store
    }
  }
  var listContent: some View {
    List {
      ForEach(model.book.categories + [""], id: \.self) { c in
        let group = pending.filter { $0.category == c }
        if !group.isEmpty { Section(c.isEmpty ? L("general") : c) { ForEach(group) { row($0) } } }
      }
      if !other.isEmpty {
        DisclosureGroup(L("other") + " · \(other.count)") { ForEach(other) { row($0) } }
      }
      if !basket.isEmpty {
        DisclosureGroup(L("basket") + " · \(basket.count)", isExpanded: $expanded) {
          ForEach(basket) { row($0) }
        }
      }
      if !suggestions.isEmpty {
        Section(L("insights.due")) {
          ForEach(suggestions.prefix(4)) { prediction in
            HStack {
              Button { panel = .insights } label: {
                VStack(alignment: .leading, spacing: 4) {
                  Text(prediction.name).foregroundStyle(.primary)
                  Text(L("insights.reason." + prediction.reason.rawValue)).font(.caption).foregroundStyle(.secondary)
                }
              }.buttonStyle(.borderless)
              Spacer()
              Button {
                model.update { book in
                  guard !book.visible.contains(where: {
                    ShoppingPrediction.identity($0.name, store: $0.store, aliases: book.aliasList)?.key == prediction.key
                  }) else { return }
                  try book.save(Item(name: prediction.name, category: prediction.category, store: prediction.store))
                }
              } label: { Image(systemName: "plus.circle").font(.title3) }
                .buttonStyle(.borderless).accessibilityLabel(L("insights.add") + " " + prediction.name)
            }
          }
          Button { panel = .insights } label: { Label(L("insights.title"), systemImage: "lightbulb") }
        }
      } else if !rows.isEmpty {
        Button { panel = .insights } label: { Label(L("insights.title"), systemImage: "lightbulb") }
      }
      let transitLines = model.book.orderList.flatMap(\.inTransitLines)
      if !transitLines.isEmpty {
        Section(L("inTransit")) {
          Button { panel = .orders } label: {
            VStack(alignment: .leading, spacing: 4) {
              Text(L("order.openOrders") + " · \(transitLines.count)")
                .font(.subheadline).foregroundStyle(.primary)
              ForEach(transitLines.prefix(3), id: \.line.id) { p in
                Text("\(p.line.name) · \(L("order.inTransitShort")) \(p.inTransit.description) \(p.line.unit)")
                  .font(.caption).foregroundStyle(.secondary)
              }
            }.frame(maxWidth: .infinity, alignment: .leading)
          }
        }
      }
    }
    .overlay {
      if rows.isEmpty && suggestions.isEmpty && model.book.orderList.allSatisfy({ $0.inTransitLines.isEmpty }) && completed == nil {
        ContentUnavailableView(L("empty"), systemImage: "basket", description: Text(L("hint")))
      }
    }
    .animation(motion, value: rows)
    .animation(motion, value: completed)
    .sensoryFeedback(.selection, trigger: basket.count) { _, _ in completed == nil }
    .navigationTitle(L("list"))
  }
  @ToolbarContentBuilder var controls: some ToolbarContent {

    ToolbarItem(placement: .topBarLeading) {
      Menu {
        Button(L("all")) { filter = "" }
        ForEach(stores, id: \.self) { s in Button(s) { filter = s } }
      } label: {
        Label(active.isEmpty ? L("all") : active, systemImage: "storefront").labelStyle(
          .titleAndIcon
        ).lineLimit(1)
      }
    }
    ToolbarItemGroup(placement: .topBarTrailing) {
      Menu {
        if let previous = model.undo {
          Button(L("undo"), systemImage: "arrow.uturn.backward") {
            completed = nil
            model.update(remember: false) { $0 = previous }
          }
        }
        if model.undo != nil { Divider() }
        Button(L("share"), systemImage: "square.and.arrow.up") { panel = .share }.disabled(
          rows.isEmpty)
        Button(L("receipts"), systemImage: "doc.viewfinder") { panel = .receipts }
        Button(L("orders"), systemImage: "shippingbox") { panel = .orders }
        Button(L("insights.title"), systemImage: "lightbulb") { panel = .insights }
        Button(L("reminder.plans"), systemImage: "bell") { panel = .plans }
        Button(L("history"), systemImage: "clock") { panel = .history }
        Button(L("categories"), systemImage: "list.bullet") { panel = .categories }
        Button(L("entry"), systemImage: "sparkles") { panel = .assistant }
        Button(L("backup"), systemImage: "externaldrive") { panel = .backup }
        Button(L("release.privacy"), systemImage: "hand.raised") { panel = .privacy }
      } label: {
        Label(L("menu"), systemImage: "ellipsis.circle")
      }
    }
  }
  var listWithCheckout: some View {
    listContent.toolbar { controls }
      .safeAreaInset(edge: .bottom) {
        VStack(spacing: 10) {
          if !basket.isEmpty {
            Checkout(count: basket.count, finish: checkout).padding(.horizontal, 22)
              .transition(
                reduce ? AnyTransition.opacity : .move(edge: .bottom).combined(with: .opacity))
          }
          HStack(spacing: 12) {
            Button {
              panel = .receipts
            } label: {
              Image(systemName: "doc.viewfinder").font(.title3).frame(width: 34, height: 34)
            }.buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel(L("receipts"))
            Button {
              inputMode = .voice
            } label: {
              Image(systemName: "mic.fill").font(.title2).frame(width: 44, height: 44)
            }.buttonStyle(.glassProminent).buttonBorderShape(.circle).accessibilityLabel(L("voice"))
            Button {
              inputMode = .keyboard
            } label: {
              Image(systemName: "keyboard").font(.title3).frame(width: 34, height: 34)
            }.buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel(L("keyboard")).accessibilityIdentifier("home.keyboard")
          }
        }.padding(.bottom, 8)
      }
      .overlay {
        if completed != nil {
          Label(L("paid"), systemImage: "bag.fill")
            .font(.headline).padding(.horizontal, 24).padding(.vertical, 18)
            .glassEffect(.regular, in: Capsule())
            .transition(
              reduce ? AnyTransition.opacity : .scale(scale: 0.84).combined(with: .opacity)
            )
            .allowsHitTesting(false)
        }
      }
      .animation(motion, value: basket.isEmpty)
      .animation(motion, value: completed)
      .sensoryFeedback(.success, trigger: completed) { _, new in new != nil }
      .task(id: completed) {
        guard completed != nil else { return }
        do {
          try await Task.sleep(for: .seconds(1.25))
          completed = nil
        } catch {}
      }
  }
  var body: some View {
    NavigationStack {
      listWithCheckout
        .task(id: ForecastKey(book: model.book, day: forecastDay)) {
          let snapshot = model.book
          let calculated = await Task.detached(priority: .utility) {
            ShoppingPrediction.predictions(in: snapshot).filter(\.due)
          }.value
          guard !Task.isCancelled, snapshot == model.book else { return }
          suggestions = calculated
        }
        .onChange(of: scenePhase) { _, phase in
          if phase == .active {
            forecastDay = ShoppingDay(Date(), zone: .current)
            Task { await reminders.sync() }
          }
        }
        .onChange(of: reminders.openedPlan, initial: true) { _, planID in
          if let planID, let plan = model.book.planList.first(where: { $0.id == planID && !$0.completed }),
            plan.requestID == reminders.openedRequest {
            filter = plan.store
            panel = nil
          }
          reminders.openedPlan = nil
        }
        .sheet(item: $inputMode) { mode in
          QuickEntry(model: model, store: active, voiceFirst: mode == .voice)
        }
        .alert(
          L("error"),
          isPresented: Binding(
            get: { model.failed && panel == nil && inputMode == nil }, set: { model.failed = $0 })
        ) { Button(L("ok")) {} }
        .sheet(item: $panel) { p in
          NavigationStack {
            Group {
              switch p {
              case .edit(let item): Editor(model: model, item: item)
              case .history: History(model: model)
              case .receipts: ReceiptCenterView(model: model)
              case .orders: OrdersView(model: model)
              case .insights: InsightsView(model: model)
              case .plans: PlansView(model: model)
              case .privacy: PrivacyView()
              case .share: Sharing(rows: rows)
              case .assistant: ProviderSettings()
              case .backup: Backup(model: model)
              case .categories:
                List {
                  ForEach(model.book.categories, id: \.self) { Text($0) }.onMove { from, to in
                    model.update { $0.categories.move(fromOffsets: from, toOffset: to) }
                  }
                }.environment(\.editMode, .constant(.active)).navigationTitle(L("categories"))
              }
            }.toolbar {
              ToolbarItem(placement: .cancellationAction) { Button(L("close")) { panel = nil } }
            }
            .alert(L("error"), isPresented: $model.failed) { Button(L("ok")) {} }
          }
        }
    }
  }
  func checkout() {
    let lines = basket
    guard !lines.isEmpty else { return }
    let sale = Purchase(store: active, lines: lines)
    if model.update({ try $0.checkout(sale) }) { completed = sale.id }
  }
  func row(_ item: Item) -> some View {
    HStack {
      Button {
        model.update { book in
          guard let i = book.items.firstIndex(where: { $0.id == item.id }) else {
            throw ListError.stale
          }
          book.items[i].check = item.check == nil ? UUID() : nil
        }
      } label: {
        HStack {
          Image(systemName: item.check == nil ? "circle" : "checkmark.circle.fill").foregroundStyle(
            .teal)
          VStack(alignment: .leading) {
            Text(item.summary).font(.body).strikethrough(item.check != nil)
            let detail = [item.brand, item.store, item.note].filter { !$0.isEmpty }.joined(
              separator: " · ")
            if let covered = model.transit[item.id] {
              Text(L("decision.covered") + " " + covered.description + " " + item.unit)
                .font(.caption).foregroundStyle(.secondary)
            }
            if !detail.isEmpty {
              Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
          }
        }.frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
          .contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityValue(L(item.check == nil ? "pending" : "basket"))
        .accessibilityIdentifier("home.item." + item.name)
      Button {
        panel = .edit(item)
      } label: {
        Image(systemName: "info.circle").foregroundStyle(.secondary).frame(width: 44, height: 44)
      }.buttonStyle(.borderless).accessibilityLabel(L("edit") + " " + item.name)
    }
  }
}
