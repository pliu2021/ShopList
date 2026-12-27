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
      #if SHOPLIST_SIMULATOR_TESTS && targetEnvironment(simulator)
        if ProcessInfo.processInfo.environment["SHOPLIST_UI_TEST_INVENTORY"] == "1",
           let testID = ProcessInfo.processInfo.environment["SHOPLIST_UI_TEST_ID"], UUID(uuidString: testID) != nil,
           book.history.isEmpty {
          var seeded = book
          seeded.history.append(Purchase(lines: [Item(name: "Milk", quantity: "2", unit: "L", check: UUID())]))
          try storage.commit(seeded, replacing: book)
          book = seeded
        }
      #endif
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
// A single, adjustable two-position control instead of UISegmentedControl's
// text-only buttons. The native SwiftUI capsule follows the finger continuously.
private enum HomeSection: Hashable {
  case shoppingList, inventory

  var title: String { L(self == .shoppingList ? "list" : "stock.title") }
  var icon: String { self == .shoppingList ? "list.bullet" : "shippingbox" }
}

private struct HomeSectionSlider: View {
  @Binding var selection: HomeSection
  @GestureState private var translation: CGFloat? = nil
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    GeometryReader { geometry in
      let inset: CGFloat = 3
      let available = max(0, geometry.size.width - inset * 2)
      let segmentWidth = available / 2
      let restingX = selection == .shoppingList ? CGFloat.zero : segmentWidth
      let thumbX = min(segmentWidth, max(0, restingX + (translation ?? 0)))
      ZStack(alignment: .leading) {
        Capsule().fill(Color(uiColor: .tertiarySystemFill))
        Capsule()
          .fill(Color(uiColor: .systemBackground))
          .shadow(color: .black.opacity(0.13), radius: 2, x: 0, y: 1)
          .frame(width: segmentWidth, height: geometry.size.height - inset * 2)
          .offset(x: inset + thumbX)
        HStack(spacing: 0) {
          sectionLabel(.shoppingList)
          sectionLabel(.inventory)
        }
        .padding(.horizontal, inset)
      }
      .contentShape(Capsule())
      .gesture(
        DragGesture(minimumDistance: 0)
          .updating($translation) { value, state, transaction in
            transaction.animation = nil
            transaction.disablesAnimations = true
            state = value.translation.width
          }
          .onEnded { value in
            let dx = value.translation.width, dy = value.translation.height
            let next: HomeSection
            if abs(dx) < 8 && abs(dy) < 8 {
              next = value.location.x < geometry.size.width / 2 ? .shoppingList : .inventory
            } else if abs(dx) >= abs(dy) {
              let projected = restingX + value.predictedEndTranslation.width
              next = projected >= segmentWidth / 2 ? .inventory : .shoppingList
            } else {
              next = selection
            }
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.24)) {
              selection = next
            }
          }
      )
      .animation(translation == nil && !reduceMotion ? .snappy(duration: 0.24) : nil, value: thumbX)
    }
    .frame(width: 246, height: 40)
    .sensoryFeedback(.selection, trigger: selection)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(L("stock.sections")))
    .accessibilityValue(Text(selection.title))
    .accessibilityAdjustableAction { direction in
      switch direction {
      case .increment: selection = .inventory
      case .decrement: selection = .shoppingList
      @unknown default: break
      }
    }
    .accessibilityAction(named: Text(HomeSection.shoppingList.title)) { selection = .shoppingList }
    .accessibilityAction(named: Text(HomeSection.inventory.title)) { selection = .inventory }
    .accessibilityIdentifier("home.sections")
  }

  private func sectionLabel(_ section: HomeSection) -> some View {
    HStack(spacing: 5) {
      Image(systemName: section.icon)
        .font(.subheadline.weight(.semibold))
        .accessibilityHidden(true)
      Text(section.title)
        .font(.footnote.weight(.semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.68)
    }
    .foregroundStyle(selection == section ? Color.primary : Color.secondary)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

struct Home: View {
  @Bindable var model: Model
  @State private var panel: Panel?
  @State private var section: HomeSection = .shoppingList
  @State private var inventoryCache = InventoryEstimateCache()
  @State private var reminders = ReminderCoordinator.shared
  private enum InputMode: String, Identifiable {
    case voice, keyboard
    var id: String { rawValue }
  }
  @State private var inputMode: InputMode?
  @State private var completed: UUID?
  @State private var captureReceipt = false
  @State private var menuOpen = false
  @State private var menuDrag: CGFloat? = nil
  @GestureState private var menuGestureActive = false
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.accessibilityReduceMotion) private var reduce
  var motion: Animation? { reduce ? nil : .snappy(duration: 0.36) }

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
  // Keep the user's category ordering, but remove section headings and disclosure groups.
  // Items for another store remain available through the All filter.
  var visibleRows: [Item] {
    let order = model.book.categories + [""]
    let sorted = order.flatMap { category in pending.filter { $0.category == category } }
    let ungrouped = pending.filter { !order.contains($0.category) }
    return sorted + ungrouped + basket
  }
  var listContent: some View {
    List {
      ForEach(visibleRows) { item in
        row(item)
          .listRowInsets(EdgeInsets(top: 0, leading: 22, bottom: 0, trailing: 22))
          .listRowSeparator(.hidden)
          .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button { panel = .edit(item) } label: { Label(L("edit"), systemImage: "pencil") }
              .tint(.teal)
          }
          .contextMenu {
            Button(L("edit"), systemImage: "pencil") { panel = .edit(item) }
          }
      }
    }
    .listStyle(.plain)
    .overlay {
      if visibleRows.isEmpty && completed == nil {
        Text(L("empty")).font(.title3).foregroundStyle(.secondary)
          .allowsHitTesting(false)
      }
    }
    .animation(motion, value: rows)
    .animation(motion, value: completed)
    .sensoryFeedback(.selection, trigger: basket.count) { _, _ in completed == nil }
    .navigationBarTitleDisplayMode(.inline)
  }
  @ToolbarContentBuilder var controls: some ToolbarContent {
    ToolbarItem(placement: .topBarLeading) {
      // The gesture has an equivalent native button for VoiceOver and one-handed use.
      Button {
        showMenu()
      } label: {
        Label(L("menu"), systemImage: "line.3.horizontal").labelStyle(.iconOnly)
      }
      .accessibilityIdentifier("home.menu")
    }
    ToolbarItem(placement: .principal) {
      HomeSectionSlider(selection: $section)
    }
  }

  private func showMenu() {
    guard !menuOpen, inputMode == nil, panel == nil, !captureReceipt else { return }
    withAnimation(motion) { menuOpen = true; menuDrag = nil }
  }
  private func closeMenu() {
    withAnimation(motion) { menuOpen = false; menuDrag = nil }
  }
  private var leadingMenuGesture: some Gesture {
    DragGesture(minimumDistance: 8, coordinateSpace: .global)
      .updating($menuGestureActive) { _, state, transaction in
        state = true
        transaction.animation = nil
      }
      .onChanged { value in
        guard inputMode == nil, panel == nil, !captureReceipt else { return }
        let dx = value.translation.width, dy = value.translation.height
        // Lock into a deliberate horizontal gesture. Once acquired, both
        // directions track the finger, including a reversal before release.
        if menuDrag == nil {
          guard abs(dx) > abs(dy) * 1.5 else { return }
          guard menuOpen ? dx < 0 : (value.startLocation.x < 64 && dx > 0) else { return }
        }
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) { menuDrag = dx }
      }
      .onEnded { value in
        guard menuDrag != nil else { return }
        // Velocity may settle a short flick; a small slow drag snaps back.
        let dx = value.translation.width
        let projected = value.predictedEndTranslation.width
        let opens = menuOpen ? !(dx < -120 || projected < -160)
                             : (dx > 120 || projected > 160)
        withAnimation(motion) { menuOpen = opens; menuDrag = nil }
      }
  }
  private func openPanel(_ p: Panel) {
    closeMenu()
    panel = p
  }
  private func menuAction(_ key: String, icon: String, id: String,
                          action: @escaping () -> Void) -> some View {
    Button(action: action) {
      drawerLabel(L(key), icon: icon)
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("menu." + id)
  }
  private func drawerLabel(_ title: String, icon: String) -> some View {
    HStack(spacing: 12) {
      Image(systemName: icon).font(.body).frame(width: 26).accessibilityHidden(true)
      Text(title).font(.body).frame(maxWidth: .infinity, alignment: .leading)
        .multilineTextAlignment(.leading)
    }
    .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
    .contentShape(Rectangle())
  }
  private var menuItems: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 2) {
        if section == .shoppingList {
          // Keep store filtering available without an accessory on the home bar.
          Menu {
            Button(L("all")) { filter = ""; closeMenu() }
            ForEach(stores, id: \.self) { s in
              Button(s) { filter = s; closeMenu() }
            }
          } label: {
            drawerLabel(active.isEmpty ? L("all") : active, icon: "storefront")
          }
          .buttonStyle(.plain)
          .accessibilityLabel(L("store") + ": " + (active.isEmpty ? L("all") : active))
          .accessibilityIdentifier("menu.store")
          Divider().padding(.bottom, 4)
        }
        if let previous = model.undo {
          menuAction("undo", icon: "arrow.uturn.backward", id: "undo") {
            completed = nil
            model.update(remember: false) { $0 = previous }
            closeMenu()
          }
          Divider()
        }
        menuAction("share", icon: "square.and.arrow.up", id: "share") { openPanel(.share) }
          .disabled(rows.isEmpty)
        menuAction("receipts", icon: "doc.viewfinder", id: "receipts") { openPanel(.receipts) }
        menuAction("orders", icon: "shippingbox", id: "orders") { openPanel(.orders) }
        menuAction("insights.title", icon: "lightbulb", id: "insights") { openPanel(.insights) }
        menuAction("reminder.plans", icon: "bell", id: "plans") { openPanel(.plans) }
        menuAction("history", icon: "clock", id: "history") { openPanel(.history) }
        menuAction("categories", icon: "list.bullet", id: "categories") { openPanel(.categories) }
        Divider().padding(.vertical, 8)
        menuAction("entry", icon: "sparkles", id: "assistant") { openPanel(.assistant) }
        menuAction("backup", icon: "externaldrive", id: "backup") { openPanel(.backup) }
        menuAction("release.privacy", icon: "hand.raised", id: "privacy") { openPanel(.privacy) }
      }
      .padding(.horizontal, 22)
      .padding(.bottom, 14)
    }
    .scrollBounceBehavior(.basedOnSize)
  }
  private var sideMenu: some View {
    GeometryReader { geometry in
      let width = min(geometry.size.width * 0.84, 340)
      let translation = menuDrag ?? 0
      let openDistance = min(width, max(0, (menuOpen ? width : 0) + translation))
      ZStack(alignment: .leading) {
        // A stationary dimmer (not a moving blur panel), fading with position.
        Color.black.opacity(0.10 * Double(openDistance / max(1, width)))
          .ignoresSafeArea()
          .contentShape(Rectangle())
          .onTapGesture { closeMenu() }
          .accessibilityHidden(true)
        VStack(spacing: 12) {
          Text(L(section == .shoppingList ? "list" : "stock.title"))
            .font(.title2.weight(.semibold))
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("menu.title")
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 22)
            .padding(.top, 14)
          menuItems
        }
        .frame(width: width, height: geometry.size.height, alignment: .topLeading)
        .background {
          Rectangle().fill(Color(uiColor: .systemBackground)).ignoresSafeArea(edges: .vertical)
        }
        .overlay(alignment: .trailing) {
          Rectangle().fill(Color.secondary.opacity(0.18)).frame(width: 0.5).ignoresSafeArea(edges: .vertical)
            .accessibilityHidden(true)
        }
        // The entire solid drawer moves as one surface; no material or blur.
        .offset(x: openDistance - width)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        // The standard VoiceOver two-finger scrub dismisses the drawer
        // without needing a visible close control.
        .accessibilityAction(.escape) { closeMenu() }
      }
    }
    .allowsHitTesting(menuOpen)
    .accessibilityHidden(!menuOpen)
  }
  var listWithCheckout: some View {
    listContent
      .safeAreaInset(edge: .bottom) {
        VStack(spacing: 10) {
          if !basket.isEmpty {
            Checkout(count: basket.count, finish: checkout).padding(.horizontal, 22)
              .transition(
                reduce ? AnyTransition.opacity : .move(edge: .bottom).combined(with: .opacity))
          }
          HStack(spacing: 12) {
            Button {
              captureReceipt = true
            } label: {
              Image(systemName: "doc.viewfinder").font(.title3).frame(width: 34, height: 34)
            }.buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel(L("receipt.import")).accessibilityIdentifier("home.receiptCapture")
            Button {
              inputMode = .voice
            } label: {
              Image(systemName: "mic.fill").font(.title2).frame(width: 44, height: 44)
            }.buttonStyle(.glassProminent).buttonBorderShape(.circle).accessibilityLabel(L("voice")).accessibilityIdentifier("home.voice")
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
      Group {
        if section == .shoppingList { listWithCheckout }
        else { InventoryView(model: model, cache: inventoryCache) }
      }
        .toolbar { controls }
        .onChange(of: scenePhase) { _, phase in
          if phase == .active {
            Task { await reminders.sync() }
          }
        }
        .onChange(of: reminders.openedPlan, initial: true) { _, planID in
          if let planID, let plan = model.book.planList.first(where: { $0.id == planID && !$0.completed }),
            plan.requestID == reminders.openedRequest {
            section = .shoppingList
            filter = plan.store
            panel = nil
            menuOpen = false
            menuDrag = nil
            inputMode = nil
          }
          reminders.openedPlan = nil
        }
        .fullScreenCover(isPresented: $captureReceipt) {
          NavigationStack {
            ReceiptCenterView(model: model, cameraFirst: true)
              .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                  Button(L("close")) { captureReceipt = false }
                }
              }
          }
        }
        .alert(
          L("error"),
          isPresented: Binding(
            get: { model.failed && panel == nil && inputMode == nil && !menuOpen }, set: { model.failed = $0 })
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
    .accessibilityHidden(inputMode != nil || menuOpen)
    .allowsHitTesting(inputMode == nil && !menuOpen)
    .overlay(alignment: .leading) {
      sideMenu.zIndex(1)
    }
    .overlay(alignment: .bottom) {
      if let mode = inputMode {
        GeometryReader { geometry in
          // Measure both the editor and its material from the same keyboard-
          // adjusted available height. The last 55% of the material is fully
          // opaque in the mask; reserve the faded part above live input text.
          let availableHeight = geometry.size.height
          let entryHeight = min(availableHeight, max(240, availableHeight * 0.54))
          let materialHeight = min(availableHeight, max(280, availableHeight * 0.75))
          let fadeEnd: CGFloat = 0.45
          let fullyBlurredHeight = materialHeight * (1 - fadeEnd)
          // Keep the bottom controls anchored, and give scrollable input the
          // remaining fully blurred area even when the keyboard reduces height.
          let inputTopInset = max(0, entryHeight - fullyBlurredHeight)
          // On compact keyboard/landscape layouts keep the gap small enough
          // that the scrollable editor retains room above its fixed controls.
          let inputTopPadding = min(30, max(6, fullyBlurredHeight - 112))
          VStack(spacing: 0) {
            Color.clear.contentShape(Rectangle()).onTapGesture {
              withAnimation(motion) { inputMode = nil }
            }.accessibilityHidden(true)
            QuickEntry(model: model, store: active, voiceFirst: mode == .voice,
                       inputTopInset: inputTopInset, inputTopPadding: inputTopPadding) {
              withAnimation(motion) { inputMode = nil }
            }
            .frame(height: entryHeight)
            .frame(maxWidth: .infinity)
            // The material extends well above the input surface; the top
            // 45% gradually fades into the list instead of a short hard edge.
            .background(alignment: .bottom) {
              Rectangle()
                .fill(.thinMaterial)
                .mask {
                  LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black.opacity(0.08), location: 0.11),
                    .init(color: .black.opacity(0.30), location: 0.22),
                    .init(color: .black.opacity(0.67), location: 0.34),
                    .init(color: .black, location: fadeEnd),
                    .init(color: .black, location: 1)
                  ], startPoint: .top, endPoint: .bottom)
                }
                .frame(height: materialHeight)
                .ignoresSafeArea(.container, edges: .bottom)
                .allowsHitTesting(false)
            }
            .accessibilityAddTraits(.isModal)
          }
        }
        .transition(reduce ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        .zIndex(2)
      }
    }
    .simultaneousGesture(leadingMenuGesture)
    .onChange(of: menuGestureActive) { _, active in
      // A system interruption may cancel a gesture without calling onEnded.
      if !active && menuDrag != nil {
        withAnimation(motion) { menuDrag = nil }
      }
    }
    .animation(motion, value: inputMode)
  }
  func checkout() {
    let lines = basket
    guard !lines.isEmpty else { return }
    let sale = Purchase(store: active, lines: lines)
    if model.update({ try $0.checkout(sale) }) { completed = sale.id }
  }
  func row(_ item: Item) -> some View {
    Button {
      model.update { book in
        guard let i = book.items.firstIndex(where: { $0.id == item.id }) else {
          throw ListError.stale
        }
        book.items[i].check = item.check == nil ? UUID() : nil
      }
    } label: {
      HStack(spacing: 16) {
        Image(systemName: item.check == nil ? "circle" : "checkmark.circle.fill")
          .font(.title2.weight(.light))
          .foregroundStyle(item.check == nil ? Color.secondary : Color.teal)
          .accessibilityHidden(true)
        // Always reserve a separate full-width line for recorded quantity
        // and unit, so long names cannot compress the amount to zero width.
        VStack(alignment: .leading, spacing: 4) {
          itemName(item)
          itemAmount(item)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .layoutPriority(1)
        if let covered = model.transit[item.id] {
          Image(systemName: "shippingbox")
            .font(.body).foregroundStyle(.secondary)
            .accessibilityLabel(L("decision.covered") + " " + covered.description + " " + item.unit)
        }
      }
      .padding(.vertical, 11)
      .frame(minHeight: 55, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(item.summary))
    .accessibilityValue(rowAccessibilityValue(item))
    .accessibilityAction(named: Text(L("edit"))) { panel = .edit(item) }
    .accessibilityIdentifier("home.item." + item.name)
  }
  private func itemName(_ item: Item) -> some View {
    Text(item.name)
      .font(.title2)
      .foregroundStyle(item.check == nil ? Color.primary : Color.secondary)
      .strikethrough(item.check != nil)
      .fixedSize(horizontal: false, vertical: true)
  }
  @ViewBuilder private func itemAmount(_ item: Item) -> some View {
    if !item.quantity.clean.isEmpty || !item.unit.clean.isEmpty {
      // Concatenated Text retains each style while allowing the entire
      // amount line to wrap at large Dynamic Type sizes.
      (Text(item.quantity.clean)
        .font(.title3.weight(.semibold))
        .monospacedDigit()
        .foregroundColor(item.check == nil ? .teal : .secondary)
       + Text(!item.quantity.clean.isEmpty && !item.unit.clean.isEmpty ? " " : "")
       + Text(item.unit.clean)
        .font(.subheadline.weight(.medium))
        .foregroundColor(.secondary))
        .strikethrough(item.check != nil)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
  private func rowAccessibilityValue(_ item: Item) -> String {
    let state = L(item.check == nil ? "pending" : "basket")
    guard let covered = model.transit[item.id] else { return state }
    return state + ", " + L("decision.covered") + " " + covered.description + " " + item.unit
  }

}
