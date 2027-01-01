import Foundation
import Testing
@testable import ShopCore

private let utc = TimeZone(secondsFromGMT: 0)!
private func day(_ d: Int) -> Date {
  ShoppingDay.calendar(utc).date(from: DateComponents(year: 2026, month: 12, day: d, hour: 12))!
}
private func purchase(_ d: Int, name: String = "Milk", store: String = "Market") -> Purchase {
  Purchase(date: day(d), zone: utc.identifier, store: store, lines: [Item(name: name, check: UUID())])
}

@Test func predictionWeeklyAndCrossLanguage() {
  var b = Book()
  b.history = [purchase(1), purchase(8, name: "牛奶"), purchase(15, name: "lait"), purchase(22)]
  let p = ShoppingPrediction.predictions(in: b, now: day(28), zone: utc).first!
  #expect(p.cycle == 7)
  #expect(p.nextDay == ShoppingDay(day(29), zone: utc))
  #expect(p.suggestedDay == ShoppingDay(day(28), zone: utc))
  #expect(p.due)
  #expect(p.confidence == .medium)
}
@Test func predictionDedupAndInsufficient() {
  var b = Book()
  b.history = [purchase(1), purchase(1), purchase(8)]
  let p = ShoppingPrediction.predictions(in: b, now: day(22), zone: utc).first!
  #expect(p.purchaseDays.count == 2)
  #expect(p.cycle == nil)
  #expect(!p.due)
}
@Test func predictionPreferencesAndFeedbackRoundTrip() throws {
  var b = Book()
  b.history = [purchase(1), purchase(8), purchase(15), purchase(22)]
  b.inventory = [StockEvent(name: "牛奶", date: day(23), empty: true)]
  #expect(ShoppingPrediction.predictions(in: b, now: day(24), zone: utc).first?.reason == .empty)
  try b.setPreference(ProductPreference(key: "milk", name: "Milk", snoozeUntil: ShoppingDay(day(27), zone: utc)))
  #expect(ShoppingPrediction.predictions(in: b, now: day(24), zone: utc).first?.reason == .snoozed)
  #expect(ShoppingPrediction.predictions(in: b, now: day(27), zone: utc).first?.due == true)
  try b.save(Item(name: "lait"))
  #expect(ShoppingPrediction.predictions(in: b, now: day(27), zone: utc).first?.reason == .onList)
  #expect(try Book.read(b.export()) == b)
}
@Test func overlappingTravelAndVoidedHistory() throws {
  var b = Book()
  b.history = [purchase(1), purchase(8), purchase(20), purchase(27)]
  try b.addPause(ShoppingPause(start: ShoppingDay(day(10), zone: utc), end: ShoppingDay(day(13), zone: utc)))
  try b.addPause(ShoppingPause(start: ShoppingDay(day(12), zone: utc), end: ShoppingDay(day(14), zone: utc)))
  let p = ShoppingPrediction.predictions(in: b, now: day(28), zone: utc).first!
  #expect(p.intervals == [7, 7, 7])
  b.history[2].voided = true
  #expect(ShoppingPrediction.predictions(in: b, now: day(28), zone: utc).first?.purchaseDays.count == 3)
  #expect(ShoppingPrediction.predictions(in: b, now: day(13), zone: utc).first?.reason == .paused)
}
@Test func orderPaidVersusDeliveredPrediction() {
  var b = Book()
  b.history = [purchase(1), purchase(8), purchase(15)]
  let line = OrderLine(name: "Milk", productKey: "milk", quantity: "2", unit: "pc")
  var order = OnlineOrder(platform: "Online", lines: [line])
  order.payments = [OrderPayment(eventKey: "paid", date: day(18), quantities: [OrderQuantity(lineID: line.id, quantity: "2")])]
  b.orders = [order]
  let p = ShoppingPrediction.predictions(in: b, now: day(22), zone: utc).first!
  #expect(p.purchaseDays.count == 3)
  #expect(p.reason == .inTransit)
  order.deliveries = [OrderQuantityEvent(eventKey: "delivery", packageID: "one", lineID: line.id, quantity: "2", date: day(21))]
  b.orders = [order]
  #expect(ShoppingPrediction.predictions(in: b, now: day(22), zone: utc).first?.purchaseDays.count == 4)
}
@Test func comparablePriceQuantity() {
  let line = ReceiptLine(name: "Milk", quantity: "2", unit: "pc", packageAmount: "500", packageUnit: "ml")
  #expect(PriceInsights.quantity(line)?.0 == 1)
  #expect(PriceInsights.quantity(line)?.1 == "L")
  #expect(PriceInsights.quantity(ReceiptLine(name: "Unknown", quantity: "3")) == nil)
}
