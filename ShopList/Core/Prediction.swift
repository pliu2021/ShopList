import Foundation

// A Gregorian civil day, independent of DST and the device's current time zone.
// Input events retain their original local shopping date.
struct ShoppingDay: Codable, Hashable, Comparable, Sendable {
  let value: Int
  static func < (lhs: Self, rhs: Self) -> Bool { lhs.value < rhs.value }
  static func calendar(_ zone: TimeZone) -> Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = zone
    return c
  }
  static let utc = TimeZone(secondsFromGMT: 0)!
  init(_ date: Date, zone: TimeZone) {
    let parts = Self.calendar(zone).dateComponents([.year, .month, .day], from: date)
    let midnight = Self.calendar(Self.utc).date(from: parts) ?? date
    value = Int(floor(midnight.timeIntervalSince1970 / 86_400))
  }
  init(value: Int) { self.value = value }
  var valid: Bool { (-1_200_000...1_200_000).contains(value) }
  func advanced(_ days: Int) -> Self { Self(value: value + days) }
  func date(in zone: TimeZone) -> Date {
    let utcDate = Date(timeIntervalSince1970: Double(value) * 86_400)
    let parts = Self.calendar(Self.utc).dateComponents([.year, .month, .day], from: utcDate)
    return Self.calendar(zone).date(from: parts) ?? utcDate
  }
}

struct ShoppingPause: Codable, Equatable, Identifiable, Sendable {
  var id = UUID()
  var start: ShoppingDay
  var end: ShoppingDay // inclusive
  var valid: Bool { start.valid && end.valid && start <= end && end.value - start.value <= 3660 }
}

struct ProductPreference: Codable, Equatable, Identifiable, Sendable {
  var id: String { key }
  var key: String
  var name: String
  var ignored = false
  var consumable: Bool? = nil
  var manualCycle: Int? = nil
  var snoozeUntil: ShoppingDay? = nil
  var preferredStore: String = ""
  var valid: Bool {
    !key.isEmpty && key.count <= 264 && Item(name: name, store: preferredStore).valid
      && (manualCycle.map { (1...3650).contains($0) } ?? true)
      && (snoozeUntil?.valid ?? true)
  }
}

enum PredictionConfidence: String, Sendable { case insufficient, low, medium, high }
enum PredictionReason: String, Sendable { case empty, manual, cycle, insufficient, snoozed, paused, ignored, stocked, onList, inTransit, quantity }
struct PurchasePrediction: Identifiable, Equatable, Sendable {
  var id: String { key }
  let key: String
  let name: String
  let category: String
  let store: String
  let purchaseDays: [ShoppingDay]
  let intervals: [Int]
  let cycle: Int?
  let nextDay: ShoppingDay?
  let suggestedDay: ShoppingDay?
  let confidence: PredictionConfidence
  let reason: PredictionReason
  let due: Bool
  var quantityEstimate: QuantityEstimate? = nil
}

extension Book {
  var preferenceList: [ProductPreference] { preferences ?? [] }
  var pauseList: [ShoppingPause] { shoppingPauses ?? [] }
  mutating func setPreference(_ preference: ProductPreference) throws {
    guard preference.valid else { throw ListError.invalid }
    var list = preferenceList.filter { $0.key != preference.key }
    list.append(preference)
    guard list.count <= 50_000 else { throw ListError.invalid }
    preferences = list
  }
  mutating func addPause(_ pause: ShoppingPause) throws {
    guard pause.valid, pauseList.count < 1_000 else { throw ListError.invalid }
    shoppingPauses = pauseList + [pause]
  }
}

enum ShoppingPrediction {
  struct Identity {
    let key: String
    let known: Bool
    let category: String
  }
  static func identity(_ name: String, store: String = "", category: String = "",
    explicit: String = "", aliases: [ProductAlias]) -> Identity? {
    guard !name.clean.isEmpty else { return nil }
    if !explicit.isEmpty, ProductMemory.compatible(rawName: name, with: explicit) {
      return Identity(key: explicit, known: ProductMemory.conceptMap[explicit] != nil,
        category: ProductMemory.conceptMap[explicit]?.category ?? category)
    }
    let match = ProductMemory.resolve(rawName: name, store: store, aliases: aliases)
    if !match.ambiguous, !match.productKey.isEmpty,
      ProductMemory.compatible(rawName: name, with: match.productKey) {
      return Identity(key: match.productKey, known: ProductMemory.conceptMap[match.productKey] != nil,
        category: match.category.isEmpty ? category : match.category)
    }
    // Unknown products are opt-in for statistical suggestions. No fuzzy matching.
    let normalized = ProductMemory.normalize(name)
    guard !normalized.isEmpty else { return nil }
    return Identity(key: "custom:" + normalized, known: false, category: category)
  }
  struct Event {
    let identity: Identity
    let name: String
    let store: String
    let day: ShoppingDay
    let date: Date
    var quantity: Decimal? = nil
    var unit: String? = nil
    var physicalStore = true
  }
  static func events(_ book: Book, now: Date) -> [Event] {
    var result: [Event] = []
    let aliases = book.aliasList
    let receiptsByID = Dictionary(book.receiptList.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    // Alias/concept resolution is much more expensive than iterating the
    // history; cache stable label/store combinations for this derived pass.
    struct IdentitySeed: Hashable { let name: String; let store: String; let category: String; let explicit: String }
    var cache: [IdentitySeed: Identity] = [:]
    func identify(_ name: String, store: String, category: String = "", explicit: String = "") -> Identity? {
      let key = IdentitySeed(name: name, store: store, category: category, explicit: explicit)
      if let found = cache[key] { return found }
      let match = identity(name, store: store, category: category, explicit: explicit, aliases: aliases)
      if let match { cache[key] = match }
      return match
    }
    let orderPurchases = Set(book.orderList.compactMap(\.purchaseID))
    for p in book.history where !p.voided && p.date <= now && p.source != "order" && !orderPurchases.contains(p.id) {
      guard let zone = TimeZone(identifier: p.zone) else { continue }
      let day = ShoppingDay(p.date, zone: zone)
      // A receipt's primary confirmed rows are the most precise source for product concepts.
      // Never count secondary evidence as separate shopping.
      if let receiptID = p.receiptID, let r = receiptsByID[receiptID], r.status == .confirmed {
        guard r.datePrecision != "unknown" else { continue }
        for line in r.lines where line.include && line.kind == .product {
          // Unidentified receipt lines can contribute to spend, but not learning.
          guard !line.productKey.isEmpty,
            let id = identify(line.displayName, store: p.store, category: line.category,
              explicit: line.productKey) else { continue }
          let q = PriceInsights.quantity(line)
          result.append(Event(identity: id, name: line.displayName, store: p.store, day: day, date: p.date, quantity: q?.0, unit: q?.1))
        }
      } else {
        for line in p.lines {
          guard let id = identify(line.name, store: p.store, category: line.category) else { continue }
          let q = line.quantity.amount.flatMap { BasketComparison.normalized($0, unit: line.unit) }
          result.append(Event(identity: id, name: line.name, store: p.store, day: day, date: p.date, quantity: q?.0, unit: q?.1))
        }
      }
    }
    let voided = Set(book.history.filter(\.voided).map(\.id))
    for order in book.orderList where order.purchaseID.map({ !voided.contains($0) }) ?? true {
      for line in order.lines {
        guard let id = identify(line.name, store: order.platform, explicit: line.productKey) else { continue }
        // Physical returns reduce the latest received quantities, not financial refunds.
        var returned = order.returns.filter { $0.lineID == line.id && $0.date <= now }
          .compactMap { $0.quantity.amount }.reduce(Decimal(0), +)
        var packages = Set<String>()
        for delivery in order.deliveries.filter({ $0.lineID == line.id && $0.date <= now }).sorted(by: { $0.date > $1.date }) {
          guard let qty = delivery.quantity.amount else { continue }
          if returned >= qty { returned -= qty; continue }
          let netQty = qty - returned
          returned = 0
          let package = delivery.packageID.isEmpty ? delivery.eventKey : delivery.packageID
          guard packages.insert(package).inserted else { continue }
          // Order events have no stored zone in legacy schema; use UTC, not an unstable device zone.
          let q = BasketComparison.normalized(netQty, unit: line.unit)
          result.append(Event(identity: id, name: line.name, store: order.platform,
            day: ShoppingDay(delivery.date, zone: ShoppingDay.utc), date: delivery.date, quantity: q?.0, unit: q?.1, physicalStore: false))
        }
      }
    }
    return result
  }

  static func mergedPauses(_ pauses: [ShoppingPause]) -> [ClosedRange<Int>] {
    var result: [ClosedRange<Int>] = []
    for p in pauses.filter(\.valid).sorted(by: { $0.start < $1.start }) {
      let range = p.start.value...p.end.value
      if let last = result.last, range.lowerBound <= last.upperBound + 1 {
        result[result.count - 1] = last.lowerBound...max(last.upperBound, range.upperBound)
      } else { result.append(range) }
    }
    return result
  }
  static func activeDays(from a: ShoppingDay, to b: ShoppingDay, pauses: [ClosedRange<Int>]) -> Int {
    guard a < b else { return 0 }
    let inactive = pauses.reduce(0) { total, range in
      total + max(0, min(b.value, range.upperBound) - max(a.value + 1, range.lowerBound) + 1)
    }
    return max(0, b.value - a.value - inactive)
  }
  static func advance(_ day: ShoppingDay, active count: Int, pauses: [ClosedRange<Int>]) -> ShoppingDay {
    var target = day.value + count
    for range in pauses where range.upperBound > day.value && range.lowerBound <= target {
      target += range.upperBound - max(day.value + 1, range.lowerBound) + 1
    }
    return ShoppingDay(value: target)
  }
  static func median(_ values: [Int]) -> Int? {
    guard !values.isEmpty else { return nil }
    let s = values.sorted()
    let m = s.count / 2
    return s.count % 2 == 0 ? (s[m - 1] + s[m] + 1) / 2 : s[m]
  }
  static func predictions(in book: Book, now: Date = Date(), zone: TimeZone = .current) -> [PurchasePrediction] {
    let today = ShoppingDay(now, zone: zone)
    let pauses = mergedPauses(book.pauseList)
    let paused = pauses.contains { $0.contains(today.value) }
    let aliases = book.aliasList
    let grouped = Dictionary(grouping: events(book, now: now), by: { $0.identity.key })
    var feedback: [String: StockEvent] = [:]
    for e in (book.inventory ?? []).filter({ $0.date <= now }).sorted(by: { $0.date < $1.date }) {
      if let id = identity(e.name, explicit: e.productKey ?? "", aliases: aliases) { feedback[id.key] = e }
    }
    let prefs = Dictionary(book.preferenceList.map { ($0.key, $0) }, uniquingKeysWith: { _, last in last })
    let open = Set(book.visible.compactMap { identity($0.name, store: $0.store, aliases: aliases)?.key })
    let transit = Set(book.orderList.flatMap { order in order.inTransitLines.compactMap {
      identity($0.line.name, store: order.platform, explicit: $0.line.productKey, aliases: aliases)?.key
    } })
    let keys = Set(grouped.keys).union(feedback.keys).union(prefs.keys)
    return keys.compactMap { key -> PurchasePrediction? in
      let all = (grouped[key] ?? []).sorted { $0.date < $1.date }
      let recent = all.filter { $0.day.value >= today.value - 366 }
      let days = Array(Set(recent.map(\.day)).sorted().suffix(12))
      let intervals = Array(zip(days, days.dropFirst()).map { activeDays(from: $0, to: $1, pauses: pauses) }.filter { $0 > 0 }.suffix(6))
      let pref = prefs[key]
      let event = all.last
      let signal = feedback[key]
      let name = pref?.name ?? event?.name ?? signal?.name ?? key
      let cycle = pref?.manualCycle ?? (days.count >= 3 && intervals.count >= 2 ? median(intervals) : nil)
      let known = event?.identity.known ?? (ProductMemory.conceptMap[key] != nil)
      let eligible = pref?.consumable ?? (known || pref?.manualCycle != nil || signal != nil)
      // Unknown/durable products require explicit user input to join the learning engine.
      guard eligible || pref != nil else { return nil }
      let actual = signal.flatMap { e in (event.map { e.date > $0.date } ?? true) ? e : nil }
      let store = (pref?.preferredStore.isEmpty == false ? pref?.preferredStore : nil) ?? event?.store ?? ""
      let anchor = days.last
      let quantityEstimate = actual.flatMap { QuantityEvidence.estimate(events: recent, stock: $0, zone: zone, pauses: pauses) }
      let expected = quantityEstimate?.exhaustion ?? cycle.flatMap { c in anchor.map { advance($0, active: c, pauses: pauses) } }
      let lead = cycle.map { max(1, min(5, Int((Double($0) * 0.2).rounded()))) } ?? 0
      let suggestion = expected.map { $0.advanced(-lead) }
      let stable = cycle.map { c in intervals.allSatisfy { abs($0 - c) <= max(2, c / 3) } } ?? false
      let confidence: PredictionConfidence = cycle == nil ? .insufficient :
        (pref?.manualCycle != nil ? .low : (intervals.count >= 3 && stable ? .medium : .low))
      let reason: PredictionReason
      let due: Bool
      if pref?.ignored == true || pref?.consumable == false { reason = .ignored; due = false }
      else if open.contains(key) { reason = .onList; due = false }
      else if transit.contains(key) { reason = .inTransit; due = false }
      else if paused { reason = .paused; due = false }
      else if let end = pref?.snoozeUntil, today < end { reason = .snoozed; due = false }
      else if actual?.empty == true { reason = .empty; due = true }
      else if let quantityEstimate { reason = .quantity; due = today >= quantityEstimate.exhaustion.advanced(-max(1, lead)) }
      else if let actual, !actual.empty, ShoppingDay(actual.date, zone: zone).advanced(max(3, min(30, cycle ?? 7))) > today { reason = .stocked; due = false }
      else if let suggestion { reason = pref?.manualCycle != nil ? .manual : .cycle; due = today >= suggestion }
      else { reason = .insufficient; due = false }
      return PurchasePrediction(key: key, name: name, category: event?.identity.category ?? "",
        store: store, purchaseDays: days, intervals: intervals, cycle: cycle, nextDay: expected,
        suggestedDay: suggestion, confidence: confidence, reason: reason, due: due, quantityEstimate: quantityEstimate)
    }.sorted { a, b in
      if a.due != b.due { return a.due }
      if (a.reason == .empty) != (b.reason == .empty) { return a.reason == .empty }
      if a.suggestedDay != b.suggestedDay { return (a.suggestedDay?.value ?? Int.max) < (b.suggestedDay?.value ?? Int.max) }
      return a.key < b.key
    }
  }
}
