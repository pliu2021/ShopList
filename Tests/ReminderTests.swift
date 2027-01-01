import Foundation
import Testing
@testable import ShopCore

private let zone = TimeZone(secondsFromGMT: 0)!
private let now = Date(timeIntervalSince1970: 1_798_243_200)
private func timePlan(_ hours: Double) -> ShoppingPlan {
  ShoppingPlan(store: "Market", plannedAt: now.addingTimeInterval(hours * 3600), trigger: .time)
}
private func reconcile(_ book: Book, notification: Bool = true, location: Bool = true,
  pending: Set<String> = [], delivered: Set<String> = [], submitted: Set<String> = [], timeCap: Int = 20) -> ReminderReconciliation {
  ReminderPolicy.reconcile(book: book, now: now, zone: zone, notificationAllowed: notification,
    locationAllowed: location, pending: pending, delivered: delivered, submitted: submitted, timeCap: timeCap)
}

@Test func remindersOneShotAndCancel() throws {
  var book = Book()
  try book.saveShoppingPlan(timePlan(2))
  let p = book.planList[0], id = p.requestID
  #expect(reconcile(book).add.map(\.requestID) == [id])
  #expect(reconcile(book, pending: [id]).add.isEmpty)
  #expect(reconcile(book, submitted: [id]).states[p.id] == .alreadySubmitted)
  #expect(reconcile(book, delivered: [id]).add.isEmpty)
  book.removeShoppingPlan(p.id)
  #expect(reconcile(book, pending: [id]).remove == [id])
}
@Test func reminderDenialsAndTravel() throws {
  var book = Book()
  let place = ShoppingPlace(name: "Market", latitude: 47.2, longitude: -1.5)
  try book.savePlace(place)
  try book.saveShoppingPlan(ShoppingPlan(store: place.name, plannedAt: now, trigger: .place, placeID: place.id))
  let p = book.planList[0]
  #expect(reconcile(book, notification: false).states[p.id] == .notificationDenied)
  #expect(reconcile(book, location: false).states[p.id] == .locationDenied)
  #expect(reconcile(book).add.first?.place == place)
  let d = ShoppingDay(now, zone: zone)
  try book.addPause(ShoppingPause(start: d, end: d.advanced(3)))
  let paused = reconcile(book, pending: [p.requestID], submitted: [p.requestID])
  #expect(paused.states[p.id] == .paused)
  #expect(paused.remove == [p.requestID])
  #expect(paused.submitted.isEmpty)
  book.shoppingPauses = []
  #expect(reconcile(book, submitted: paused.submitted).add.count == 1)
  #expect(try Book.read(book.export()) == book)
}
@Test func reminderCapEditsAndExpiry() throws {
  var book = Book()
  try book.saveShoppingPlan(timePlan(1))
  try book.saveShoppingPlan(timePlan(2))
  try book.saveShoppingPlan(timePlan(-1))
  let result = reconcile(book, timeCap: 1)
  #expect(result.add.count == 1)
  #expect(result.states.values.contains(.capped))
  #expect(result.states.values.contains(.expired))
  var edit = book.planList[0]
  let old = edit.requestID
  edit.plannedAt = now.addingTimeInterval(4 * 3600)
  try book.saveShoppingPlan(edit)
  let updated = book.planList.first { $0.id == edit.id }!
  #expect(updated.requestID != old)
  #expect(reconcile(book, pending: [old]).remove == [old])
}
@Test func deletePlaceSafelyDisarmsLinkedPlans() throws {
  var book = Book()
  let place = ShoppingPlace(name: "Store", latitude: 47.0, longitude: -1.0)
  try book.savePlace(place)
  try book.saveShoppingPlan(ShoppingPlan(plannedAt: now, trigger: .place, placeID: place.id))
  let old = book.planList[0].requestID
  book.deletePlace(place.id)
  #expect(book.planList[0].trigger == .none)
  #expect(reconcile(book, pending: [old]).remove == [old])
  #expect(try Book.read(book.export()) == book)
}

@Test func regionDuplicateUsesSingleRequest() throws {
  var book = Book()
  let place = ShoppingPlace(name: "Store", latitude: 47.0, longitude: -1.0)
  try book.savePlace(place)
  try book.saveShoppingPlan(ShoppingPlan(plannedAt: now, trigger: .place, placeID: place.id))
  try book.saveShoppingPlan(ShoppingPlan(plannedAt: now.addingTimeInterval(1), trigger: .place, placeID: place.id))
  let r = reconcile(book)
  #expect(r.add.count == 1)
  #expect(r.states.values.contains(.duplicatePlace))
}
