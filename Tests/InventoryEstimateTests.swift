import Foundation
import Testing
@testable import ShopCore

private func estimateDate(_ day: Int) -> Date { Date(timeIntervalSince1970: 1_800_000_000 + Double(day * 86_400)) }
private func estimatePurchase(_ name: String, _ amount: String, _ unit: String, day: Int) -> Purchase {
  Purchase(date: estimateDate(day), lines: [Item(name: name, quantity: amount, unit: unit, check: UUID())])
}

@Test func inventoryEstimateClearBoundAndNoUndeliveredOrder() throws {
  var book = Book()
  book.history = [estimatePurchase("Milk", "2", "L", day: 1)]
  let first = try #require(book.inventoryEstimation(now: estimateDate(2)).first)
  #expect(first.candidate?.evidence.upperBound == "2")
  #expect(first.candidate?.evidence.unit == "L")
  try book.recordInventory(name: "Milk", quantity: "0", unit: "", expected: first.row, now: estimateDate(2))
  #expect(book.inventoryEstimation(now: estimateDate(3)).first?.cleared == true)
  #expect(book.inventoryEstimation(now: estimateDate(3)).first?.candidate == nil)
  let line = OrderLine(name: "Milk", quantity: "5", unit: "L")
  var order = OnlineOrder(platform: "Example", lines: [line])
  order.payments = [OrderPayment(eventKey: "paid", date: estimateDate(3), quantities: [OrderQuantity(lineID: line.id, quantity: "5")])]
  book.orders = [order]
  #expect(book.inventoryEstimation(now: estimateDate(4)).first?.cleared == true)
  order.deliveries = [OrderQuantityEvent(eventKey: "delivered", packageID: "p", lineID: line.id, quantity: "1", date: estimateDate(4)), OrderQuantityEvent(eventKey: "replay", packageID: "p", lineID: line.id, quantity: "1", date: estimateDate(4))]
  book.orders = [order]
  let after = try #require(book.inventoryEstimation(now: estimateDate(4)).first?.candidate)
  #expect(after.evidence.upperBound == "1")
  #expect(after.evidence.countedQuantity == "0")
  #expect(book.inventory?.count == 1)
}

@Test func inventoryEstimateKnownUnitsAndMalformedResponse() throws {
  var book = Book()
  book.history = [estimatePurchase("Milk", "2", "L", day: 1), estimatePurchase("Milk", "500", "mL", day: 2), estimatePurchase("Apples", "", "", day: 1)]
  let rows = book.inventoryEstimation(now: estimateDate(3))
  let candidate = try #require(rows.first { $0.row.name == "Milk" }?.candidate)
  #expect(Book.stockAmount(candidate.evidence.upperBound) == 2500)
  #expect(rows.first { $0.row.name == "Apples" }?.candidate == nil)
  let accepted = try StockEstimation.decode(#"{"estimates":[{"id":0,"quantity":"1000","confidence":"low"}]}"#, candidates: [candidate])
  #expect(accepted.first?.quantity == 1000)
  for invalid in [
    #"{"estimates":[{"id":0,"quantity":"2501","confidence":"low"}]}"#,
    #"{"estimates":[{"id":0,"quantity":"-1","confidence":"low"}]}"#,
    #"{"estimates":[{"id":1,"quantity":"1","confidence":"low"}]}"#,
    #"{"estimates":[{"id":0,"quantity":"1","confidence":"high"}]}"#,
    #"{"estimates":[{"id":0,"quantity":"1","confidence":"low","unit":"kg"}]}"#,
    #"{"estimates":[{"id":0,"quantity":"1","confidence":"low"},{"id":0,"quantity":"1","confidence":"low"}]}"#,
  ] { #expect(throws: RemoteError.self) { try StockEstimation.decode(invalid, candidates: [candidate]) } }
  #expect(try StockEstimation.decode(#"{"estimates":[{"id":0,"quantity":"","confidence":"low"}]}"#, candidates: [candidate]).first?.quantity == nil)
  book.history.append(estimatePurchase("Milk", "1", "kg", day: 3))
  #expect(book.inventoryEstimation(now: estimateDate(4)).first { $0.row.name == "Milk" }?.candidate == nil)
}

@Test func inventoryEstimateConfiguredTransportsUseOnlyBoundedEvidence() async throws {
  let candidate = StockEstimateCandidate(key: "private-local-id", evidence: StockEstimateEvidence(product: "Milk", unit: "L", upperBound: "2", countedQuantity: nil, countedDaysAgo: nil, movements: [StockMovementEvidence(daysAgo: 3, quantity: "2", returned: false)]))
  for (style, subscriber) in [(APIStyle.chat, false), (.responses, false), (.responses, true)] {
    let endpoint = Endpoint(address: subscriber ? "https://api.openai.com/v1" : "https://service.invalid/v1", key: "fixture", model: "fake", style: style)
    let api = RemoteAPI(endpoint: endpoint, subscription: subscriber, allowRead: false) { req in
      let body = String(decoding: req.httpBody!, as: UTF8.self)
      #expect(body.contains("Milk") && body.contains("submitStockEstimates"))
      #expect(!body.contains("private-local-id") && !body.contains("fixture") && !body.contains("readList"))
      let answer = #"{"estimates":[{"id":0,"quantity":"1.5","confidence":"medium"}]}"#
      if style == .chat {
        return try JSONSerialization.data(withJSONObject: ["choices": [["finish_reason": "tool_calls", "message": ["tool_calls": [["function": ["name": "submitStockEstimates", "arguments": answer]]]]]]])
      }
      let obj = try JSONSerialization.jsonObject(with: req.httpBody!) as! JSONObject
      #expect(obj["store"] as? Bool == false && obj["stream"] as? Bool == subscriber)
      let response: JSONObject = ["status": "completed", "output": [["type": "function_call", "name": "submitStockEstimates", "arguments": answer]]]
      if subscriber { return Data("data: ".utf8) + (try JSONSerialization.data(withJSONObject: ["type": "response.completed", "response": response])) + Data("\n".utf8) }
      return try JSONSerialization.data(withJSONObject: response)
    }
    #expect(try await api.estimateInventory([candidate]).first?.quantity == Decimal(string: "1.5"))
  }
}
