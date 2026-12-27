import Foundation

struct StoreRhythm: Identifiable, Equatable, Sendable {
  var id: String { ProductMemory.storeKey(store) }
  let store: String
  let regularDays: [ShoppingDay]
  let cycle: Int?
  let nextDay: ShoppingDay?
}
extension ShoppingPrediction {
  static func stores(in book: Book, now: Date = Date(), zone: TimeZone = .current) -> [StoreRhythm] {
    let today = ShoppingDay(now, zone: zone)
    let byStore = Dictionary(grouping: events(book, now: now).filter {
      $0.physicalStore && !$0.store.clean.isEmpty && $0.day.value >= today.value - 366
    }, by: { ProductMemory.storeKey($0.store) })
    let pauses = mergedPauses(book.pauseList)
    return byStore.values.compactMap { events -> StoreRhythm? in
      guard let latest = events.max(by: { $0.date < $1.date }) else { return nil }
      let days = Dictionary(grouping: events, by: \.day)
      // A shopping trip must have enough breadth. A one-product top-up
      // does not reset a learned regular shopping rhythm.
      let sizes = days.values.map { Set($0.map { $0.identity.key }).count }
      let typical = median(sizes) ?? 0
      let minProducts = max(3, (typical + 1) / 2)
      let regular = days.filter { _, products in
        let distinct = Set(products.map { $0.identity.key }).count
        let categories = Set(products.map { $0.identity.category }.filter { !$0.isEmpty })
        return distinct >= minProducts && (categories.count >= 2 || distinct >= 5)
      }.keys.sorted()
      let recent = Array(regular.suffix(7))
      let gaps = zip(recent, recent.dropFirst()).map { activeDays(from: $0, to: $1, pauses: pauses) }.filter { $0 > 0 }
      let cycle = gaps.count >= 2 ? median(gaps) : nil
      let predicted = cycle.flatMap { c in recent.last.map { advance($0, active: c, pauses: pauses) } }
      return StoreRhythm(store: latest.store, regularDays: recent, cycle: cycle, nextDay: predicted)
    }.sorted { $0.store.localizedStandardCompare($1.store) == .orderedAscending }
  }
}

struct BasketDemand: Identifiable, Equatable, Sendable {
  let id: UUID
  let name: String
  let quantity: Decimal
  let unit: String
}
struct BasketQuote: Codable, Identifiable, Equatable, Sendable {
  var id = UUID()
  let demandID: UUID
  let seller: String
  let currency: String
  let packageQuantity: Decimal
  let packageUnit: String
  let packageMinor: Int64
  // Explicit zero represents shipping included, nil represents unknown.
  let shippingMinor: Int64?
  let arrivesBy: ShoppingDay?
  let inStore: Bool
  var recordedAt: Date = Date()
  var valid: Bool {
    !seller.clean.isEmpty && seller.count <= 256 && !seller.contains(where: \.isNewline)
      && Money.validCurrency(currency) && packageQuantity > 0 && packageQuantity <= 1_000_000
      && !packageUnit.clean.isEmpty && packageUnit.count <= 64 && packageMinor >= 0
      && packageMinor <= 1_000_000_000_000
      && (shippingMinor.map { (0...1_000_000_000_000).contains($0) } ?? true)
      && (arrivesBy?.valid ?? true) && abs(recordedAt.timeIntervalSince1970) < 1e11
  }
}
struct BasketOption: Equatable, Sendable {
  let quotes: [BasketQuote]
  let packages: [UUID: Int]
  let currency: String
  let productsMinor: Int64
  let shippingMinor: Int64?
  var arrivalConfirmed: Bool { quotes.allSatisfy { $0.inStore || $0.arrivesBy != nil } }
  var totalMinor: Int64? {
    guard let shippingMinor else { return nil }
    let add = productsMinor.addingReportingOverflow(shippingMinor)
    return add.overflow ? nil : add.partialValue
  }
}
enum BasketComparison {
  // A bounded exhaustive search over only explicitly supplied alternatives
  // for needed items. Never invents freight, prices, or delivery estimates.
  static func compare(demands: [BasketDemand], quotes: [BasketQuote], needBy: ShoppingDay,
    currency: String, limit: Int = 10_000) -> [BasketOption] {
    guard !demands.isEmpty, demands.count <= 12, limit > 0, Money.validCurrency(currency),
      Set(demands.map(\.id)).count == demands.count else { return [] }
    let choices = demands.map { demand in
      quotes.filter { quote in
        quote.valid && quote.demandID == demand.id && quote.currency == currency
          && demand.quantity > 0 && quote.packageQuantity > 0
          && quote.packageMinor >= 0 && (quote.shippingMinor.map { $0 >= 0 } ?? true)
          && !quote.packageUnit.isEmpty
          && (quote.inStore || (quote.arrivesBy.map { $0 <= needBy } ?? true))
          && normalized(demand.quantity, unit: demand.unit)?.1 == normalized(quote.packageQuantity, unit: quote.packageUnit)?.1
          && normalized(demand.quantity, unit: demand.unit) != nil
      }
    }
    guard choices.allSatisfy({ !$0.isEmpty }) else { return [] }
    var results: [BasketOption] = []
    var inspected = 0
    func walk(_ index: Int, _ selected: [BasketQuote], _ packages: [UUID: Int], _ cost: Int64) {
      guard inspected < limit else { return }
      inspected += 1
      if index == demands.count {
        let groups = Dictionary(grouping: selected) { ProductMemory.storeKey($0.seller) + ($0.inStore ? "|store" : "|online") }
        var shipping: Int64? = 0
        for rows in groups.values {
          let fees = Set(rows.map(\.shippingMinor))
          guard fees.count == 1, let fee = fees.first ?? nil, let current = shipping else {
            shipping = nil; break
          }
          let next = current.addingReportingOverflow(fee)
          if next.overflow { shipping = nil; break }
          shipping = next.partialValue
        }
        results.append(BasketOption(quotes: selected, packages: packages, currency: currency,
          productsMinor: cost, shippingMinor: shipping))
        return
      }
      let demand = demands[index]
      for quote in choices[index] {
        guard inspected < limit,
          let (needed, _) = normalized(demand.quantity, unit: demand.unit),
          let (pack, _) = normalized(quote.packageQuantity, unit: quote.packageUnit) else { continue }
        var ratio = needed / pack
        var rounded = Decimal()
        NSDecimalRound(&rounded, &ratio, 0, .up)
        guard rounded >= 1, rounded <= 1_000_000 else { continue }
        let count = NSDecimalNumber(decimal: rounded).intValue
        let product = quote.packageMinor.multipliedReportingOverflow(by: Int64(count))
        guard !product.overflow else { continue }
        let sum = cost.addingReportingOverflow(product.partialValue)
        guard !sum.overflow else { continue }
        var p = packages
        p[quote.id] = count
        walk(index + 1, selected + [quote], p, sum.partialValue)
      }
    }
    walk(0, [], [:], 0)
    // If the search cap was hit, the result must not claim global optimality.
    return results.sorted {
      if $0.arrivalConfirmed != $1.arrivalConfirmed { return $0.arrivalConfirmed }
      if let a = $0.totalMinor, let b = $1.totalMinor { return a < b }
      if $0.totalMinor != nil { return true }
      if $1.totalMinor != nil { return false }
      return $0.productsMinor < $1.productsMinor
    }
  }
  static func normalized(_ amount: Decimal, unit: String) -> (Decimal, String)? {
    if let scale = PriceInsights.scale(amount, unit: unit) { return scale }
    let key = unit.key
    return key.isEmpty ? nil : (amount, "literal:" + key)
  }
}

extension Book {
  var quoteList: [BasketQuote] { basketQuotes ?? [] }
  mutating func saveQuote(_ q: BasketQuote) throws {
    guard q.valid, visible.contains(where: { $0.revision == q.demandID }) else { throw ListError.invalid }
    // Quotes tied to superseded demand revisions cannot silently be reused.
    let live = Set(visible.map(\.revision))
    var list = quoteList.filter { live.contains($0.demandID) && $0.id != q.id }
    guard list.count < 500 else { throw ListError.invalid }
    list.append(q)
    basketQuotes = list
  }
  var basketDemands: [BasketDemand] {
    visible.compactMap { item in
      guard let amount = item.quantity.amount, !item.unit.isEmpty else { return nil }
      return BasketDemand(id: item.revision, name: item.name, quantity: amount, unit: item.unit)
    }
  }

  // Transit coverage is derived display information and never deletes underlying demand.
  // Allocate per concept and compatible unit once across demand rows.
  func transitCoverage() -> [UUID: Decimal] {
    var available: [String: Decimal] = [:]
    for order in orderList {
      for progress in order.inTransitLines {
        guard let id = ShoppingPrediction.identity(progress.line.name, store: order.platform,
          explicit: progress.line.productKey, aliases: aliasList),
          let (quantity, unit) = BasketComparison.normalized(progress.inTransit, unit: progress.line.unit)
        else { continue }
        available[id.key + "|" + unit, default: 0] += quantity
      }
    }
    var result: [UUID: Decimal] = [:]
    for item in visible {
      guard let quantity = item.quantity.amount, let identity = ShoppingPrediction.identity(item.name,
        store: item.store, aliases: aliasList),
        let (normalized, unit) = BasketComparison.normalized(quantity, unit: item.unit) else { continue }
      let key = identity.key + "|" + unit
      let covered = min(normalized, available[key, default: 0])
      guard covered > 0, normalized > 0 else { continue }
      result[item.id] = quantity * covered / normalized
      available[key, default: 0] -= covered
    }
    return result
  }
}

struct QuantityEstimate: Equatable, Sendable {
  let exhaustion: ShoppingDay
  let observedDay: ShoppingDay
  let observedQuantity: Decimal
  let unit: String
  let ratePerActiveDay: Decimal
  let sampleCount: Int
}
enum QuantityEvidence {
  // A separately labelled experimental estimate requires explicit remaining
  // quantity and affirmation that this is a regular non-stockpiled item.
  static func estimate(events: [ShoppingPrediction.Event], stock: StockEvent, zone: TimeZone,
    pauses: [ClosedRange<Int>]) -> QuantityEstimate? {
    guard !stock.empty, stock.regularConsumption == true,
      let q = stock.remainingQuantity?.amount, let rawUnit = stock.remainingUnit,
      let (remaining, unit) = BasketComparison.normalized(q, unit: rawUnit)
    else { return nil }
    let prior = events.filter { $0.date <= stock.date }
    let groups = Dictionary(grouping: prior, by: \.day)
    let dates = Array(groups.keys.sorted().suffix(7))
    guard dates.count >= 4 else { return nil }
    var rates: [Decimal] = []
    for (a, b) in zip(dates, dates.dropFirst()) {
      guard let rows = groups[a], rows.allSatisfy({ $0.unit == unit && $0.quantity != nil }) else { return nil }
      let days = ShoppingPrediction.activeDays(from: a, to: b, pauses: pauses)
      guard days > 0 else { return nil }
      let amount = rows.compactMap(\.quantity).reduce(0, +)
      guard amount > 0 else { return nil }
      rates.append(amount / Decimal(days))
    }
    guard rates.count >= 3 else { return nil }
    let ordered = rates.sorted()
    let m = ordered.count / 2
    let median = ordered.count % 2 == 0 ? (ordered[m-1] + ordered[m]) / 2 : ordered[m]
    guard median > 0, rates.allSatisfy({ abs($0 - median) <= median / 4 }) else { return nil }
    var duration = remaining / median
    var rounded = Decimal()
    NSDecimalRound(&rounded, &duration, 0, .up)
    guard rounded >= 1 && rounded <= 365 else { return nil }
    let day = ShoppingDay(stock.date, zone: zone)
    return QuantityEstimate(exhaustion: ShoppingPrediction.advance(day, active: NSDecimalNumber(decimal: rounded).intValue, pauses: pauses),
      observedDay: day, observedQuantity: remaining, unit: unit, ratePerActiveDay: median, sampleCount: rates.count)
  }
}
