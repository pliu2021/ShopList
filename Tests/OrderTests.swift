import Foundation
import Testing

@testable import ShopCore

private func lineInput(_ name: String, _ qty: String, unit: String = "个") -> OrderImportLine {
  OrderImportLine(name: name, quantity: qty, unit: unit)
}

@Test func orderQuotePaymentShipmentInvoiceLifecycle() throws {
  var book = Book()

  // Quote: never reserves demand as paid, never posts spend.
  var quote = OrderImportInput(
    role: .quote, platform: "Joybuy", orderNumber: "JB-10001", currency: "EUR", totalMinor: 1000)
  quote.lines = [lineInput("洗衣液", "5")]
  let orderID = try book.applyOrderImport(quote)
  #expect(book.history.isEmpty)
  var order = try #require(book.orderList.first { $0.id == orderID })
  #expect(order.purchaseID == nil && order.payments.isEmpty)
  #expect(order.progress(for: order.lines[0].id)?.buyNow == 5) // quote does not occupy demand

  // Payment: one Purchase, committed quantities cover in-transit only once.
  var payment = OrderImportInput(
    role: .payment, platform: "Joybuy", orderNumber: "JB-10001", currency: "EUR", totalMinor: 1000,
    eventKey: "PAY-1")
  payment.lines = [lineInput("洗衣液", "4")]
  _ = try book.applyOrderImport(payment)
  #expect(book.history.count == 1)
  let pid = try #require(book.orderList[0].purchaseID)
  #expect(book.history[0].id == pid && book.history[0].totalMinor == 1000)
  order = book.orderList[0]
  var progress = try #require(order.progress(for: order.lines[0].id))
  #expect(progress.paid == 4 && progress.inTransit == 4 && progress.buyNow == 1)

  // Replaying payment never duplicates the Purchase or quantity.
  _ = try book.applyOrderImport(payment)
  #expect(book.history.count == 1)
  #expect(book.orderList[0].progress(for: order.lines[0].id)?.paid == 4)

  // Shipment is progress only; in-transit is unchanged.
  var ship = OrderImportInput(
    role: .shipment, platform: "Joybuy", orderNumber: "JB-10001", eventKey: "SHIP-PKG-1",
    packageID: "PKG-1")
  ship.lines = [lineInput("洗衣液", "4")]
  _ = try book.applyOrderImport(ship)
  order = book.orderList[0]
  progress = try #require(order.progress(for: order.lines[0].id))
  #expect(progress.shipped == 4 && progress.received == 0 && progress.inTransit == 4)

  // Partial delivery moves from in-transit to received; repeated package import is idempotent.
  var delivery = OrderImportInput(
    role: .delivery, platform: "Joybuy", orderNumber: "JB-10001", eventKey: "DELIV-PKG-1",
    packageID: "PKG-1")
  delivery.lines = [lineInput("洗衣液", "2")]
  _ = try book.applyOrderImport(delivery)
  _ = try book.applyOrderImport(delivery)
  order = book.orderList[0]
  progress = try #require(order.progress(for: order.lines[0].id))
  #expect(progress.received == 2 && progress.inTransit == 2 && progress.buyNow == 1)

  // Later invoice links to the existing order transaction without creating a second Purchase.
  var invoice = ReceiptRecord(
    store: "Joybuy", currency: "EUR", declaredTotalMinor: 1000, lines: [
      ReceiptLine(name: "洗衣液", amountMinor: 1000)
    ])
  invoice.purchasedAt = Date()
  invoice.datePrecision = "date"
  invoice.contentHash = String(repeating: "9", count: 64)
  try book.upsertReceiptDraft(invoice)
  try book.attachReceiptToOrder(receiptID: invoice.id, orderID: orderID)
  try book.attachReceiptToOrder(receiptID: invoice.id, orderID: orderID)
  #expect(book.history.count == 1)
  #expect(book.history[0].totalMinor == 1000)
  #expect(book.history[0].evidenceIDs == [invoice.id])
  #expect(book.orderList[0].evidenceReceiptIDs == [invoice.id])
}

@Test func orderPartialCancelMathAndPackageReplay() throws {
  var book = Book()
  var input = OrderImportInput(
    role: .quote, platform: "Joybuy", orderNumber: "JB-2026", currency: "EUR")
  input.lines = [lineInput("牛奶", "5", unit: "盒")]
  let oid = try book.applyOrderImport(input)
  var pay = OrderImportInput(
    role: .payment, platform: "Joybuy", orderNumber: "JB-2026", currency: "EUR", totalMinor: 800)
  pay.lines = [lineInput("牛奶", "4", unit: "盒")]
  _ = try book.applyOrderImport(pay)

  var del = OrderImportInput(
    role: .delivery, platform: "Joybuy", orderNumber: "JB-2026", eventKey: "PKG-42",
    packageID: "PKG-42")
  del.lines = [lineInput("牛奶", "2", unit: "盒")]
  var cancel = OrderImportInput(
    role: .cancellation, platform: "Joybuy", orderNumber: "JB-2026", eventKey: "CANCEL-1")
  cancel.lines = [lineInput("牛奶", "1", unit: "盒")]
  _ = try book.applyOrderImport(del)
  _ = try book.applyOrderImport(cancel)

  // A39: 需 5、付 4、收 2、取消 1 -> 已收 2、在途 1、仍可买 2.
  let order = try #require(book.orderList.first { $0.id == oid })
  let p = try #require(order.progress(for: order.lines[0].id))
  #expect(p.received == 2 && p.inTransit == 1 && p.buyNow == 2)

  // Replay same package and cancellation -> identical state.
  let snapshot = book
  _ = try book.applyOrderImport(del)
  _ = try book.applyOrderImport(cancel)
  #expect(book == snapshot)

  // Re-importing the package with a corrected quantity replaces package lines, never accumulates.
  var corrected = del
  corrected.lines = [lineInput("牛奶", "3", unit: "盒")]
  _ = try book.applyOrderImport(corrected)
  let p2 = book.orderList[0].progress(for: order.lines[0].id)!
  #expect(p2.received == 3 && p2.inTransit == 0 && p2.buyNow == 2)
}

@Test func orderRefundAndPhysicalReturnAreSeparate() throws {
  var book = Book()
  var create = OrderImportInput(
    role: .quote, platform: "Joybuy", orderNumber: "JB-R1", currency: "EUR")
  create.lines = [lineInput("咖啡", "2", unit: "袋")]
  _ = try book.applyOrderImport(create)

  var pay = OrderImportInput(
    role: .payment, platform: "Joybuy", orderNumber: "JB-R1", currency: "EUR", totalMinor: 2000)
  pay.lines = [lineInput("咖啡", "2", unit: "袋")]
  _ = try book.applyOrderImport(pay)

  var del = OrderImportInput(
    role: .delivery, platform: "Joybuy", orderNumber: "JB-R1", eventKey: "D1", packageID: "PK1")
  del.lines = [lineInput("咖啡", "2", unit: "袋")]
  _ = try book.applyOrderImport(del)

  // Refund without return changes money only.
  var refund = OrderImportInput(
    role: .refund, platform: "Joybuy", orderNumber: "JB-R1", currency: "EUR", totalMinor: 600,
    eventKey: "REF-1")
  _ = try book.applyOrderImport(refund)
  _ = try book.applyOrderImport(refund) // replay same refund key
  var order = book.orderList[0]
  let pid = try #require(order.purchaseID)
  let purchase = try #require(book.history.first { $0.id == pid })
  #expect(purchase.refundMinor == 600)
  #expect(purchase.netSpendMinor == 1400) // 20.00 - 6.00 once
  #expect(order.progress(for: order.lines[0].id)?.received == 2) // physical stock unchanged by refund

  // Separate physical return event: records physical event only, never credits money again.
  var ret = OrderImportInput(
    role: .physicalReturn, platform: "Joybuy", orderNumber: "JB-R1", eventKey: "RET-1")
  ret.lines = [lineInput("咖啡", "1", unit: "袋")]
  _ = try book.applyOrderImport(ret)
  _ = try book.applyOrderImport(ret)
  order = book.orderList[0]
  let p = order.progress(for: order.lines[0].id)!
  #expect(p.returnedPhysical == 1)
  #expect(book.history.first { $0.id == pid }?.netSpendMinor == 1400) // money not touched by return

  // Over-refund above paid amount is rejected atomically.
  let snapshot = book
  refund.eventKey = "REF-OVER"
  refund.totalMinor = 5000
  #expect(throws: ListError.self) { _ = try book.applyOrderImport(refund) }
  #expect(book == snapshot)
  _ = refund
}

@Test func orderTextParserProducesReviewableDraft() {
  let text = """
  Joybuy
  Order number: JB778899
  洗衣液 2 x 瓶装 5.00
  2 x 咖啡 3.50
  Order total 8.50
  €
  """
  let parsed = OrderTextParser.parse(text)
  #expect(parsed.platform == "Joybuy")
  #expect(parsed.orderNumber == "JB778899")
  #expect(parsed.currency == "EUR")
  #expect(parsed.lines.count == 2)
  #expect(parsed.lines.contains { $0.quantity == "2" })
}
