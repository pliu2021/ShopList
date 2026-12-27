import CryptoKit
import Foundation

enum ListError: Error { case invalid, stale, corrupt, duplicate, reviewRequired }
extension String {
  var clean: String { trimmingCharacters(in: .whitespacesAndNewlines) }
  var key: String { clean.lowercased() }
  var amount: Decimal? {
    let value = clean.replacingOccurrences(of: ",", with: ".")
    guard value.range(of: "^[0-9]{1,9}([.][0-9]{1,6})?$", options: .regularExpression) != nil,
      let n = Decimal(string: value, locale: Locale(identifier: "en_US_POSIX")), n > 0
    else { return nil }
    return n
  }
}
struct Item: Codable, Identifiable, Equatable {
  var id = UUID()
  var revision = UUID()
  var name = "", quantity = "", unit = "", category = "", brand = "", store = "", note = ""
  var check: UUID?
  var summary: String { [name, quantity, unit].filter { !$0.isEmpty }.joined(separator: " ") }
  var valid: Bool {
    !name.clean.isEmpty
      && [name, unit, category, brand, store, note].allSatisfy {
        $0.count <= 256 && !$0.contains(where: { $0.isNewline })
      } && (quantity.isEmpty || quantity.amount != nil)
  }
  private var scale: (String, Decimal) {
    switch unit.key {
    case "l", "升", "litre", "liter": ("volume", 1000)
    case "ml", "毫升": ("volume", 1)
    case "kg", "公斤", "千克": ("mass", 1000)
    case "g", "克": ("mass", 1)
    default: ("unit-" + unit.key, 1)
    }
  }
  func merged(with other: Item) -> Item? {
    guard check == nil,
      [name, category, brand, store, note].map({ $0.key })
        == [other.name, other.category, other.brand, other.store, other.note].map({ $0.key }),
      scale.0 == other.scale.0
    else { return nil }
    var result = self
    if let a = quantity.amount, let b = other.quantity.amount {
      result.quantity = (a + b * other.scale.1 / scale.1).description
    } else if !quantity.isEmpty || !other.quantity.isEmpty {
      return nil
    }
    return result.valid ? result : nil
  }
}
struct Purchase: Codable, Identifiable, Equatable {
  var id = UUID()
  var date = Date()
  var zone = TimeZone.current.identifier
  var store = ""
  var lines: [Item]
  var voided = false
  var currency: String? = nil
  var totalMinor: Int64? = nil
  var refundMinor: Int64? = nil
  var receiptID: UUID? = nil
  var evidenceIDs: [UUID]? = nil
  var source: String? = nil
  var netSpendMinor: Int64? {
    guard let totalMinor else { return nil }
    let net = totalMinor - (refundMinor ?? 0)
    return net >= 0 ? net : nil
  }
  var validFinancials: Bool {
    if let currency {
      guard currency.range(of: "^[A-Z]{3}$", options: .regularExpression) != nil else { return false }
    }
    if let totalMinor, totalMinor < 0 { return false }
    if let refundMinor, refundMinor < 0 { return false }
    if refundMinor != nil && totalMinor == nil { return false }
    return true
  }
}
struct Book: Codable, Equatable {
  var version = 1
  var items: [Item] = []
  var history: [Purchase] = []
  var categories: [String] = []
  var inventory: [StockEvent]?
  var receipts: [ReceiptRecord]?
  var aliases: [ProductAlias]?
  var orders: [OnlineOrder]?
  var preferences: [ProductPreference]?
  var shoppingPauses: [ShoppingPause]?
  var basketQuotes: [BasketQuote]?
  var shoppingPlaces: [ShoppingPlace]?
  var shoppingPlans: [ShoppingPlan]?
  // Group by demand revision so corrections cannot consume a later manual edit.
  var visible: [Item] {
    var received: [UUID: Decimal] = [:]
    for purchase in history where !purchase.voided {
      for line in purchase.lines {
        received[line.revision, default: 0] += line.quantity.amount ?? 0
      }
    }
    return items.compactMap { item in
      guard let total = received[item.revision] else { return item }
      guard let target = item.quantity.amount, target > total else { return nil }
      var row = item
      row.quantity = (target - total).description
      return row
    }
  }
  mutating func save(_ item: Item) throws {
    guard item.valid else { throw ListError.invalid }
    var next = item
    next.revision = UUID()
    if let i = items.firstIndex(where: { $0.id == item.id }) {
      guard items[i].revision == item.revision else { throw ListError.stale }
      items[i] = next
    } else {
      items.append(next)
    }
    if !item.category.isEmpty && !categories.contains(item.category) {
      categories.append(item.category)
    }
  }
  mutating func checkout(_ purchase: Purchase) throws {
    if history.contains(where: { $0.id == purchase.id }) { return }
    guard !purchase.lines.isEmpty, !purchase.voided else { throw ListError.invalid }
    guard Set(purchase.lines.map(\.id)).count == purchase.lines.count else {
      throw ListError.invalid
    }
    var indices: [Int] = []
    for line in purchase.lines {
      guard let i = items.firstIndex(where: { $0.id == line.id }), line.check != nil,
        items[i].check == line.check, items[i].revision == line.revision,
        line.unit == items[i].unit, line.valid, items[i].quantity.isEmpty || !line.quantity.isEmpty
      else { throw ListError.stale }
      indices.append(i)
    }
    for i in indices { items[i].check = nil }
    history.append(purchase)
  }
  mutating func correct(_ purchase: Purchase) throws {
    guard let i = history.firstIndex(where: { $0.id == purchase.id }), !history[i].voided,
      history[i].lines.count == purchase.lines.count, purchase.store.count <= 256,
      abs(purchase.date.timeIntervalSince1970) < 1e11, purchase.zone.count <= 64,
      purchase.validFinancials, purchase.receiptID == history[i].receiptID,
      purchase.source == history[i].source, purchase.evidenceIDs == history[i].evidenceIDs
    else { throw ListError.stale }
    for (old, new) in zip(history[i].lines, purchase.lines) {
      var copy = old
      copy.quantity = new.quantity
      guard copy == new, new.valid, old.quantity.isEmpty || !new.quantity.isEmpty else {
        throw ListError.invalid
      }
    }
    history[i] = purchase
    let open = Set(visible.map(\.id))
    for i in items.indices where items[i].check != nil && !open.contains(items[i].id) {
      items[i].check = nil
    }
  }
  func validate() throws {
    guard
      (inventory ?? []).allSatisfy({
        !$0.name.clean.isEmpty && $0.name.count <= 256 && abs($0.date.timeIntervalSince1970) < 1e11 && ($0.productKey?.count ?? 0) <= 264 && $0.validQuantityObservation
      }), version == 1, items.count <= 50000, history.count <= 50000,
      Set(items.map(\.id)).count == items.count, Set(history.map(\.id)).count == history.count,
      Set(categories).count == categories.count,
      categories.allSatisfy({ !$0.isEmpty && $0.count <= 256 }),
      items.allSatisfy({ $0.valid && ($0.category.isEmpty || categories.contains($0.category)) })
    else { throw ListError.corrupt }
    let current = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
    guard Set(items.map(\.revision)).count == items.count else { throw ListError.corrupt }
    var owners = Dictionary(uniqueKeysWithValues: items.map { ($0.revision, $0.id) })
    var checks = Set<UUID>()
    for p in history {
      guard !p.lines.isEmpty, p.store.count <= 256, abs(p.date.timeIntervalSince1970) < 1e11,
        Set(p.lines.map(\.id)).count == p.lines.count
      else { throw ListError.corrupt }
      for line in p.lines {
        guard line.valid, let check = line.check, checks.insert(check).inserted else {
          throw ListError.corrupt
        }
        guard owners[line.revision, default: line.id] == line.id else { throw ListError.corrupt }
        owners[line.revision] = line.id
        if let item = current[line.id], item.revision == line.revision {
          guard item.unit == line.unit, item.name == line.name,
            item.quantity.isEmpty || !line.quantity.isEmpty
          else { throw ListError.corrupt }
        }
      }
    }
    for item in items {
      if let check = item.check, !checks.insert(check).inserted { throw ListError.corrupt }
    }
    for p in history { guard p.validFinancials else { throw ListError.corrupt } }
    guard preferenceList.count <= 50_000, Set(preferenceList.map(\.key)).count == preferenceList.count,
      preferenceList.allSatisfy(\.valid), pauseList.count <= 1_000,
      Set(pauseList.map(\.id)).count == pauseList.count, pauseList.allSatisfy(\.valid),
      quoteList.count <= 500, Set(quoteList.map(\.id)).count == quoteList.count, quoteList.allSatisfy(\.valid),
      placeList.count <= 50, Set(placeList.map(\.id)).count == placeList.count, placeList.allSatisfy(\.valid),
      planList.count <= 200, Set(planList.map(\.id)).count == planList.count, planList.allSatisfy(\.valid),
      planList.allSatisfy({ plan in plan.placeID.map { id in placeList.contains { $0.id == id } } ?? true })
    else { throw ListError.corrupt }
    try validateExtensions()
  }
  static let limit = 32 * 1024 * 1024
  func export() throws -> Data {
    try validate()
    let data = try JSONEncoder().encode(self)
    guard data.count <= Self.limit - 32 else { throw ListError.invalid }
    return Data(SHA256.hash(data: data)) + data
  }
  static func read(_ data: Data) throws -> Book {
    guard data.count > 32, data.count <= limit,
      data.prefix(32).elementsEqual(SHA256.hash(data: data.dropFirst(32)))
    else { throw ListError.corrupt }
    let value = try JSONDecoder().decode(Self.self, from: data.dropFirst(32))
    try value.validate()
    return value
  }
}
