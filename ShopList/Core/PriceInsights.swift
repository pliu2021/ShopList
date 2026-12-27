import Foundation

struct UnitPriceObservation: Equatable, Sendable {
  let key: String
  let variant: String
  let name: String
  let store: String
  let currency: String
  let unit: String
  let quantity: Decimal
  let paidMinor: Int64
  let promoted: Bool
  let day: ShoppingDay
  var unitMinor: Decimal { Decimal(paidMinor) / quantity }
}
struct HistoricalPrice: Identifiable, Equatable, Sendable {
  var id: String { [key, variant, store, currency, unit, String(promoted)].joined(separator: "|") }
  let key: String
  let variant: String
  let name: String
  let store: String
  let currency: String
  let unit: String
  let promoted: Bool
  let samples: Int
  let latest: ShoppingDay
  let medianMinor: Decimal
}
enum PriceInsights {
  // Standard quantity expressed in kg, L or a count. Incompatible dimensions
  // never compare; a missing package quantity cannot be assumed.
  static func scale(_ amount: Decimal, unit: String) -> (Decimal, String)? {
    switch unit.key {
    case "kg", "公斤", "千克": return (amount, "kg")
    case "g", "克": return (amount / 1000, "kg")
    case "l", "litre", "liter", "升": return (amount, "L")
    case "ml", "毫升": return (amount / 1000, "L")
    case "pcs", "pc", "piece", "pièce", "pieces", "pièces", "件", "个", "unit", "unité": return (amount, "pc")
    default: return nil
    }
  }
  static func quantity(_ line: ReceiptLine) -> (Decimal, String)? {
    guard let count = line.quantity.amount else { return nil }
    if let package = line.packageAmount.amount,
      let (normalized, unit) = scale(package, unit: line.packageUnit),
      line.unit.isEmpty || scale(count, unit: line.unit)?.1 == "pc" {
      return (normalized * count, unit)
    }
    return scale(count, unit: line.unit)
  }
  static func observations(in book: Book, now: Date = Date()) -> [UnitPriceObservation] {
    var result: [UnitPriceObservation] = []
    for p in book.history where !p.voided && p.source != "order" && p.date <= now && (p.refundMinor ?? 0) == 0 {
      guard let rid = p.receiptID, let r = book.receipt(rid), r.status == .confirmed,
        r.datePrecision != "unknown", let zone = TimeZone(identifier: p.zone),
        Money.validCurrency(r.currency), !p.store.clean.isEmpty else { continue }
      let reconciliation = ReceiptEngine.reconcile(r)
      // An unallocated basket discount makes line-level net prices uncertain.
      guard reconciliation.canConfirm, reconciliation.chargesMinor == 0, reconciliation.refundMinor == 0,
        reconciliation.discountMinor == reconciliation.discountByLineID.values.reduce(0, +) else { continue }
      let day = ShoppingDay(p.date, zone: zone)
      for line in r.lines where line.include && line.kind == .product {
        guard !line.productKey.isEmpty, let net = reconciliation.netByLineID[line.id],
          let (qty, unit) = quantity(line), qty > 0 else { continue }
        // Raw labels conservatively preserve distinguishable brands/recipes.
        let variant = ProductMemory.normalize(line.name)
        guard !variant.isEmpty else { continue }
        result.append(UnitPriceObservation(key: line.productKey, variant: variant,
          name: line.displayName, store: p.store, currency: r.currency, unit: unit,
          quantity: qty, paidMinor: net, promoted: (reconciliation.discountByLineID[line.id] ?? 0) > 0, day: day))
      }
    }
    return result
  }
  static func history(in book: Book, now: Date = Date(), zone: TimeZone = .current) -> [HistoricalPrice] {
    let today = ShoppingDay(now, zone: zone)
    let recent = observations(in: book, now: now).filter { $0.day.value >= today.value - 180 }
    let grouped = Dictionary(grouping: recent) {
      [$0.key, $0.variant, ProductMemory.storeKey($0.store), $0.currency, $0.unit, String($0.promoted)]
    }
    return grouped.values.compactMap { rows -> HistoricalPrice? in
      guard let newest = rows.max(by: { $0.day < $1.day }) else { return nil }
      let prices = rows.map(\.unitMinor).sorted()
      let mid = prices.count / 2
      let median = prices.count % 2 == 0 ? (prices[mid - 1] + prices[mid]) / 2 : prices[mid]
      return HistoricalPrice(key: newest.key, variant: newest.variant, name: newest.name,
        store: newest.store, currency: newest.currency, unit: newest.unit, promoted: newest.promoted,
        samples: prices.count, latest: newest.day, medianMinor: median)
    }.sorted {
      if $0.key != $1.key { return $0.key < $1.key }
      if $0.variant != $1.variant { return $0.variant < $1.variant }
      if $0.currency != $1.currency { return $0.currency < $1.currency }
      if $0.unit != $1.unit { return $0.unit < $1.unit }
      if $0.promoted != $1.promoted { return !$0.promoted }
      if $0.medianMinor != $1.medianMinor { return $0.medianMinor < $1.medianMinor }
      return $0.store < $1.store
    }
  }
}
