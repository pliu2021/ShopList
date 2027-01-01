import Foundation

/// Read-only projection of explicit stock observations and confirmed acquisitions.
/// Purchases identify things to count; they never assert remaining quantities.
struct InventoryOverviewRow: Identifiable, Equatable {
  var id: String { name.key }
  var name: String
  var observation: StockEvent? = nil
  var lastMovement: Date? = nil

  var needsRecount: Bool {
    guard let observation, let lastMovement else { return false }
    return lastMovement > observation.date
  }
  var quantity: Decimal? {
    guard let observation, !needsRecount else { return nil }
    return observation.empty ? 0 : observation.remainingQuantity?.amount
  }
  var unit: String { observation?.remainingUnit ?? "" }
}

extension Book {
  func inventoryOverview(now: Date = Date()) -> [InventoryOverviewRow] {
    var result: [String: InventoryOverviewRow] = [:]
    func include(_ name: String, movement: Date? = nil) {
      let name = name.clean
      guard Item(name: name).valid else { return }
      let key = name.key
      var row = result[key] ?? InventoryOverviewRow(name: name)
      if let movement, row.lastMovement.map({ movement > $0 }) ?? true {
        row.lastMovement = movement
      }
      result[key] = row
    }
    // Use each confirmed purchase once; its receipt evidence/supplement is
    // already incorporated in history. Unknown receipt dates only seed names.
    let receiptByID = Dictionary(receiptList.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    let orderPurchases = Set(orderList.compactMap(\.purchaseID))
    for purchase in history where !purchase.voided && purchase.date <= now &&
      purchase.source != "order" && !orderPurchases.contains(purchase.id) {
      let receipt = purchase.receiptID.flatMap { receiptByID[$0] }
      let movement = receipt?.datePrecision == "unknown" ? nil : purchase.date
      for line in purchase.lines { include(line.name, movement: movement) }
    }
    // Payment/shipment alone is not stock. A real recorded delivery (or
    // physical return) is evidence of movement but never a remaining count.
    let voided = Set(history.filter(\.voided).map(\.id))
    for order in orderList where (order.purchaseID.map({ !voided.contains($0) }) ?? true) {
      let movements = Dictionary(grouping: (order.deliveries + order.returns).filter { $0.date <= now }, by: \.lineID)
      for line in order.lines {
        if let latest = movements[line.id]?.map(\.date).max() { include(line.name, movement: latest) }
      }
    }
    // Never collapse different names/variants based on inferred similarity.
    for event in inventory ?? [] where event.date <= now {
      let key = event.name.key
      include(event.name)
      guard var row = result[key], row.observation.map({ event.date >= $0.date }) ?? true else { continue }
      row.name = event.name.clean
      row.observation = event
      result[key] = row
    }
    return result.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }

  /// `nil` means explicitly unknown; zero is a true observed empty stock.
  static func stockAmount(_ text: String) -> Decimal? {
    let raw = text.clean.replacingOccurrences(of: ",", with: ".")
    if raw.range(of: "^0([.]0{1,6})?$", options: .regularExpression) != nil { return 0 }
    return raw.amount
  }

  /// Compare the selected row to the live projection to guard concurrent edits.
  /// Append an observation, never alter old receipts, shopping items or history.
  mutating func recordInventory(name: String, quantity: String?, unit: String,
    deduct: Bool = false, expected: InventoryOverviewRow?, now: Date = Date()) throws {
    let name = name.clean, unit = unit.clean
    guard Item(name: name, unit: unit).valid, unit.count <= 64 else { throw ListError.invalid }
    let current = inventoryOverview(now: now).first { $0.id == name.key }
    if let expected {
      guard current == expected else { throw ListError.stale }
    } else if current != nil { throw ListError.duplicate }
    let value: Decimal?
    if let quantity {
      guard let amount = Self.stockAmount(quantity) else { throw ListError.invalid }
      if deduct {
        guard let balance = current?.quantity, amount > 0, amount <= balance,
          current?.unit == unit else { throw ListError.invalid }
        value = balance - amount
      } else {
        value = amount
      }
    } else {
      guard !deduct else { throw ListError.invalid }
      value = nil
    }
    if let value, value > 0 {
      guard !unit.isEmpty, value.description.amount != nil else { throw ListError.invalid }
    }
    let prior = current?.observation
    let positive = value.map { $0 > 0 } ?? false
    let event = StockEvent(name: name, date: now, empty: value == 0,
      productKey: prior?.productKey, remainingQuantity: positive ? value?.description : nil,
      remainingUnit: positive ? unit : nil,
      regularConsumption: positive && prior?.remainingUnit == unit ? prior?.regularConsumption : nil)
    guard event.validQuantityObservation else { throw ListError.invalid }
    var draft = self
    draft.inventory = (inventory ?? []) + [event]
    try draft.validate()
    self = draft
  }
}
