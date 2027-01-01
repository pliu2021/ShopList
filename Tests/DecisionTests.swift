import Foundation
import Testing
@testable import ShopCore

private let zone = TimeZone(secondsFromGMT: 0)!
private func date(_ d: Int) -> Date {
  ShoppingDay.calendar(zone).date(from: DateComponents(year: 2026, month: 12, day: d, hour: 12))!
}
private func day(_ d: Int) -> ShoppingDay { ShoppingDay(date(d), zone: zone) }

@Test func storeRhythmIgnoresSmallTopUp() {
  func batch(_ d: Int, _ names: [String]) -> Purchase {
    Purchase(date: date(d), zone: zone.identifier, store: "Market", lines: names.map { Item(name: $0, check: UUID()) })
  }
  var b = Book()
  b.history = [batch(1, ["Milk", "Eggs", "Bread"]), batch(8, ["Milk", "Eggs", "Bread"]),
    batch(15, ["Milk", "Eggs", "Bread"]), batch(18, ["Milk"])]
  let rhythm = ShoppingPrediction.stores(in: b, now: date(20), zone: zone).first
  #expect(rhythm?.cycle == 7)
  #expect(rhythm?.nextDay == day(22))
  #expect(rhythm?.regularDays.count == 3)
}

@Test func basketShippingAndArrival() {
  let demand = BasketDemand(id: UUID(), name: "Milk", quantity: 1, unit: "L")
  let store = BasketQuote(demandID: demand.id, seller: "Market", currency: "EUR", packageQuantity: 1, packageUnit: "L",
    packageMinor: 1000, shippingMinor: 0, arrivesBy: nil, inStore: true)
  let online = BasketQuote(demandID: demand.id, seller: "Online", currency: "EUR", packageQuantity: 500, packageUnit: "ml",
    packageMinor: 400, shippingMinor: 300, arrivesBy: day(20), inStore: false)
  let options = BasketComparison.compare(demands: [demand], quotes: [store, online], needBy: day(22), currency: "EUR")
  #expect(options.first?.totalMinor == 1000)
  #expect(options.last?.totalMinor == 1100)
  #expect(options.last?.packages[online.id] == 2)
  #expect(BasketComparison.compare(demands: [demand], quotes: [online], needBy: day(19), currency: "EUR").isEmpty)
  let unknown = BasketQuote(demandID: demand.id, seller: "Other", currency: "EUR", packageQuantity: 1, packageUnit: "L",
    packageMinor: 300, shippingMinor: nil, arrivesBy: nil, inStore: false)
  let conditional = BasketComparison.compare(demands: [demand], quotes: [unknown], needBy: day(22), currency: "EUR").first
  #expect(conditional?.totalMinor == nil)
  #expect(conditional?.arrivalConfirmed == false)
}

@Test func basketGroupShippingCountedOnce() {
  let a = BasketDemand(id: UUID(), name: "Milk", quantity: 1, unit: "L")
  let b = BasketDemand(id: UUID(), name: "Eggs", quantity: 6, unit: "pc")
  let qa = BasketQuote(demandID: a.id, seller: "Online", currency: "EUR", packageQuantity: 1, packageUnit: "L",
    packageMinor: 100, shippingMinor: 200, arrivesBy: day(20), inStore: false)
  let qb = BasketQuote(demandID: b.id, seller: "Online", currency: "EUR", packageQuantity: 6, packageUnit: "pc",
    packageMinor: 300, shippingMinor: 200, arrivesBy: day(20), inStore: false)
  #expect(BasketComparison.compare(demands: [a,b], quotes: [qa,qb], needBy: day(22), currency: "EUR").first?.totalMinor == 600)
  #expect(BasketComparison.compare(demands: [a,b], quotes: [qa,qb], needBy: day(22), currency: "USD").isEmpty)
}
@Test func explicitQuantityEvidenceOnly() {
  var b = Book()
  b.history = [1,8,15,22].map { d in
    Purchase(date: date(d), zone: zone.identifier, store: "Market",
      lines: [Item(name: "Milk", quantity: "7", unit: "L", check: UUID())])
  }
  b.inventory = [StockEvent(name: "Milk", date: date(23), empty: false,
    productKey: "milk", remainingQuantity: "3", remainingUnit: "L", regularConsumption: true)]
  let estimate = ShoppingPrediction.predictions(in: b, now: date(24), zone: zone).first?.quantityEstimate
  #expect(estimate?.ratePerActiveDay == 1)
  #expect(estimate?.exhaustion == day(26))
  b.inventory?[0].regularConsumption = false
  #expect(ShoppingPrediction.predictions(in: b, now: date(24), zone: zone).first?.quantityEstimate == nil)
}
@Test func transitAllocatedOnceAndQuotesRoundTrip() throws {
  var b = Book()
  let a = Item(name: "Milk", quantity: "1", unit: "L")
  let c = Item(name: "lait", quantity: "2", unit: "L")
  try b.save(a); try b.save(c)
  let line = OrderLine(name: "Milk", productKey: "milk", quantity: "1500", unit: "ml")
  var order = OnlineOrder(platform: "Online", lines: [line])
  order.payments = [OrderPayment(eventKey: "paid", quantities: [OrderQuantity(lineID: line.id, quantity: "1500")])]
  b.orders = [order]
  let covered = b.transitCoverage()
  #expect(covered[a.id] == 1)
  #expect(covered[c.id] == Decimal(string: "0.5"))
  #expect(b.visible.count == 2)
  let q = BasketQuote(demandID: b.visible[0].revision, seller: "Store", currency: "EUR",
    packageQuantity: 1, packageUnit: "L", packageMinor: 250, shippingMinor: 0, arrivesBy: nil, inStore: true)
  try b.saveQuote(q)
  #expect(try Book.read(b.export()) == b)
}
