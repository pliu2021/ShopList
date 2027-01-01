import Foundation
import Testing
@testable import ShopCore

private func inventoryDate(_ day: Int) -> Date {
  Date(timeIntervalSince1970: 1_800_000_000 + Double(day * 86_400))
}

@Test func inventoryObservationMutationAndBackup() throws {
  var book = Book()
  try book.save(Item(name: "Shopping list item"))
  let beforeItems = book.items
  try book.recordInventory(name: "Milk", quantity: "2,5", unit: "L", expected: nil, now: inventoryDate(1))
  let row = try #require(book.inventoryOverview(now: inventoryDate(2)).first)
  #expect(row.quantity == Decimal(string: "2.5") && row.unit == "L")
  #expect(throws: ListError.self) {
    try book.recordInventory(name: "milk", quantity: "9", unit: "L", expected: nil, now: inventoryDate(2))
  }
  #expect(throws: ListError.self) {
    try book.recordInventory(name: "Milk", quantity: "3", unit: "L", deduct: true, expected: row, now: inventoryDate(2))
  }
  try book.recordInventory(name: "Milk", quantity: "0.5", unit: "L", deduct: true, expected: row, now: inventoryDate(2))
  let new = try #require(book.inventoryOverview(now: inventoryDate(2)).first)
  #expect(new.quantity == 2)
  #expect(throws: ListError.self) {
    try book.recordInventory(name: "Milk", quantity: "1", unit: "L", expected: row, now: inventoryDate(3))
  }
  try book.recordInventory(name: "Milk", quantity: "2", unit: "L", deduct: true, expected: new, now: inventoryDate(3))
  let empty = try #require(book.inventoryOverview(now: inventoryDate(3)).first)
  #expect(empty.quantity == 0 && empty.observation?.empty == true)
  try book.recordInventory(name: "Milk", quantity: nil, unit: "", expected: empty, now: inventoryDate(4))
  #expect(book.inventoryOverview(now: inventoryDate(4)).first?.quantity == nil)
  #expect(book.items == beforeItems && book.history.isEmpty)
  #expect(try Book.read(book.export()) == book)
  #expect(Book.stockAmount("0,000") == 0 && Book.stockAmount("-1") == nil)
}

@Test func inventoryReceiptsAreCandidatesAndNeverDuplicateObservations() throws {
  var book = Book()
  var receipt = parseFixture()
  receipt.mode = .history
  try book.upsertReceiptDraft(receipt)
  #expect(book.inventoryOverview().isEmpty)
  let id = try book.confirmReceipt(id: receipt.id)
  let after = inventoryDate(10)
  let rows = book.inventoryOverview(now: after)
  #expect(!rows.isEmpty && rows.allSatisfy { $0.quantity == nil })
  #expect(book.inventory == nil)
  let row = try #require(rows.first)
  try book.recordInventory(name: row.name, quantity: "3", unit: "pcs", expected: row, now: after)
  let checkpoint = book.inventoryOverview(now: after)
  var duplicate = parseFixture()
  duplicate.id = UUID()
  try book.upsertReceiptDraft(duplicate)
  #expect(try book.confirmReceipt(id: duplicate.id) == id)
  #expect(book.history.count == 1 && book.inventory?.count == 1)
  #expect(book.inventoryOverview(now: after) == checkpoint)
  let source = try #require(book.history.first)
  var voided = source
  voided.voided = true
  try book.correct(voided)
  #expect(book.inventoryOverview(now: after).count == 1)
  #expect(book.inventoryOverview(now: after).first?.quantity == 3)
}

@Test func inventoryLaterMovementRequiresRecountAndPaidOrderIsNotStock() throws {
  var book = Book()
  try book.recordInventory(name: "Rice", quantity: "1", unit: "kg", expected: nil, now: inventoryDate(1))
  book.history = [Purchase(date: inventoryDate(2), lines: [Item(name: "Rice", quantity: "2", unit: "kg", check: UUID())])]
  let row = try #require(book.inventoryOverview(now: inventoryDate(3)).first)
  #expect(row.needsRecount && row.quantity == nil)
  #expect(throws: ListError.self) {
    try book.recordInventory(name: "Rice", quantity: "1", unit: "kg", deduct: true, expected: row, now: inventoryDate(3))
  }
  try book.recordInventory(name: "Rice", quantity: "4", unit: "kg", expected: row, now: inventoryDate(3))
  #expect(book.inventoryOverview(now: inventoryDate(3)).first?.quantity == 4)
  let line = OrderLine(name: "Tea", quantity: "1", unit: "box")
  var order = OnlineOrder(platform: "Example", lines: [line])
  order.payments = [OrderPayment(eventKey: "paid", date: inventoryDate(2), quantities: [OrderQuantity(lineID: line.id, quantity: "1")])]
  book.orders = [order]
  #expect(!book.inventoryOverview(now: inventoryDate(4)).contains { $0.name == "Tea" })
  order.deliveries = [OrderQuantityEvent(eventKey: "received", lineID: line.id, quantity: "1", date: inventoryDate(3))]
  book.orders = [order]
  #expect(book.inventoryOverview(now: inventoryDate(4)).first { $0.name == "Tea" }?.quantity == nil)
  #expect(book.inventoryOverview(now: inventoryDate(4)).contains { $0.name == "Tea" })
}
