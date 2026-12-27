import Foundation
import Testing

@testable import ShopCore

private func visionPayloadJSON(amountMilk: String = "4.76", page: Int = 0) -> String {
  """
  {
    "store": "E.Leclerc",
    "reference": "12/12/26 0 9TEST 9ZZ99",
    "dateText": "12 décembre 2026",
    "timeText": "18:30",
    "currency": "EUR",
    "subtotal": "9.05",
    "declaredTotal": "8.75",
    "declaredItemCount": 3,
    "lines": [
      {"page": \(page), "sourceLine": "2 x LAIT 1/2 ECR 1L \(amountMilk)", "kind": "product", "name": "LAIT 1/2 ECR 1L", "canonicalName": "半脱脂牛奶", "quantity": "2", "packageAmount": "1", "packageUnit": "L", "amount": "\(amountMilk)"},
      {"page": \(page), "sourceLine": "OEUFS X12 3.29", "kind": "product", "name": "OEUFS X12", "canonicalName": "鸡蛋", "packageAmount": "12", "amount": "3.29"},
      {"page": \(page), "sourceLine": "CAROTTE SABLE 1.00", "kind": "product", "name": "CAROTTE SABLE", "canonicalName": "胡萝卜", "amount": "1.00"},
      {"page": \(page), "sourceLine": "Bon immediat 0.30", "kind": "discount", "name": "Bon immediat", "amount": "0.30"},
      {"page": \(page), "sourceLine": "OEUFS 0.30", "kind": "discount", "name": "OEUFS", "couponDetail": true, "amount": "0.30"}
    ]
  }
  """
}

private func chatToolData(_ args: String, id: String = "call1") throws -> Data {
  try JSONSerialization.data(withJSONObject: [
    "choices": [
      [
        "finish_reason": "tool_calls",
        "message": [
          "role": "assistant",
          "tool_calls": [["id": id, "type": "function", "function": ["name": "submitReceipt", "arguments": args]]],
        ],
      ]
    ]
  ])
}

private let testPages = [
  ReceiptVisionPage(
    pageIndex: 0, jpegData: Data([0xFF, 0xD8, 0xFF, 0xD9]),
    localText: "LAIT 1/2 ECR 1L 4.76\nOEUFS X12 3.29\nCAROTTE 1.00 SECRET_LOCAL_OCR_MARKER")
]

@Test func visionChatCompletionsDirectImageParsingAndLocalCrossCheck() async throws {
  let endpoint = Endpoint(address: "https://vision.invalid/v1", key: "key", model: "vision-model")
  let api = RemoteAPI(endpoint: endpoint) { req in
    // Model receives image data URLs directly, and NEVER receives local OCR cross-check text.
    let obj = try JSONSerialization.jsonObject(with: req.httpBody!) as! JSONObject
    let messages = try #require(obj["messages"] as? [JSONObject])
    let user = try #require(messages.last)
    let content = try #require(user["content"] as? [JSONObject])
    let imageParts = content.filter { $0["type"] as? String == "image_url" }
    #expect(imageParts.count == 1)
    let urlObj = try #require(imageParts.first?["image_url"] as? JSONObject)
    let dataURL = try #require(urlObj["url"] as? String)
    #expect(dataURL.hasPrefix("data:image/jpeg;base64,"))
    #expect(!dataURL.contains("SECRET_LOCAL_OCR_MARKER"))
    #expect(!String(decoding: req.httpBody!, as: UTF8.self).contains("SECRET_LOCAL_OCR_MARKER"))
    return try chatToolData(visionPayloadJSON())
  }

  // Import starts extraction immediately without any pre-upload permission or confirmation gate.
  let draft = try await api.extractReceiptDraft(
    pages: testPages, mode: .current, sourceKind: .pdf, contentHash: Data("x".utf8).sha256Hex,
    assetName: "receipt-vision.pdf", assetKind: "pdf", assetByteCount: 2, keepAsset: true,
    book: Book(), zone: "Europe/Paris")

  #expect(draft.currency == "EUR" && draft.store == "E.Leclerc")
  #expect(draft.datePrecision == "datetime" && draft.purchasedAt != nil)
  #expect(draft.declaredTotalMinor == 875 && draft.declaredItemCount == 3)
  // Local OCR evidence stays only on device (never in HTTP body above) and is kept for local audit.
  #expect(draft.rawText.contains("LAIT 1/2 ECR 1L"))

  let review = ReceiptEngine.review(draft, in: Book())
  #expect(review.canConfirm)
  #expect(review.reconciliation.expectedTotalMinor == 875)
  #expect(review.reconciliation.discountMinor == 30)
  #expect(review.autoPostEligible)
  let milk = try #require(draft.lines.first { $0.productKey == "milk.semi" })
  #expect(milk.crossChecked)
  #expect(milk.quantity == "2" && milk.packageUnit == "L")
}

@Test func visionResponsesProtocolUsesInputImageAndStoreFalse() async throws {
  let ep = Endpoint(
    address: "https://custom.invalid/v1", key: "k", model: "m", style: .responses)
  let api = RemoteAPI(endpoint: ep) { req in
    let obj = try JSONSerialization.jsonObject(with: req.httpBody!) as! JSONObject
    #expect(obj["store"] as? Bool == false)
    #expect(obj["stream"] as? Bool == false)
    let input = try #require(obj["input"] as? [JSONObject])
    let content = try #require(input.first?["content"] as? [JSONObject])
    #expect(content.contains { $0["type"] as? String == "input_image" })
    #expect(!content.contains { $0["type"] as? String == "image_url" })
    return try JSONSerialization.data(withJSONObject: [
      "status": "completed",
      "output": [
        ["type": "function_call", "name": "submitReceipt", "call_id": "c1", "arguments": visionPayloadJSON()]
      ],
    ])
  }
  let draft = try await api.extractReceiptDraft(
    pages: testPages, mode: .current, sourceKind: .photo, contentHash: Data("y".utf8).sha256Hex,
    book: Book())
  #expect(ReceiptEngine.review(draft, in: Book()).canConfirm)
}

@Test func visionChatGPTSubscriptionStreamWithNamespaceTool() async throws {
  let ep = Endpoint(
    address: "https://api.openai.com/v1", key: "tok", model: "gpt-test", style: .responses)
  let api = RemoteAPI(endpoint: ep, subscription: true) { req in
    let obj = try JSONSerialization.jsonObject(with: req.httpBody!) as! JSONObject
    #expect(obj["store"] as? Bool == false)
    #expect(obj["stream"] as? Bool == true)
    let tools = try #require(obj["tools"] as? [JSONObject])
    #expect(tools.first?["type"] as? String == "namespace")
    let response: JSONObject = [
      "status": "completed",
      "output": [
        ["type": "function_call", "name": "submitReceipt", "call_id": "c9", "arguments": visionPayloadJSON()]
      ],
    ]
    let event: JSONObject = ["type": "response.completed", "response": response]
    return Data("event: response.completed\r\ndata: ".utf8)
      + (try JSONSerialization.data(withJSONObject: event)) + Data("\r\n\r\n".utf8)
  }
  let draft = try await api.extractReceiptDraft(
    pages: testPages, mode: .current, sourceKind: .scan, contentHash: Data("z".utf8).sha256Hex,
    book: Book())
  #expect(draft.declaredTotalMinor == 875)
}

@Test func visionAmountsNeverGuessedAndUnverifiedLinesFlagged() async throws {
  let ep = Endpoint(address: "https://vision.invalid/v1", key: "key", model: "m")
  // Model hallucinated milk amount 9.99 that is NOT in local evidence; totals adjusted to still balance
  // (4.76 -> 9.99, declared 8.75 -> 14.00). Math alone balances, cross-check must catch unverified line.
  let tamperedArgs = visionPayloadJSON(amountMilk: "9.99")
    .replacingOccurrences(of: #""sourceLine": "2 x LAIT 1/2 ECR 1L 9.99""#, with: #""sourceLine": "HALLUCINATED ROW 9.99""#)
    .replacingOccurrences(of: #""declaredTotal": "8.75""#, with: #""declaredTotal": "13.98""#)
    .replacingOccurrences(of: #""subtotal": "9.05""#, with: #""subtotal": "14.28""#)
  let api = RemoteAPI(endpoint: ep) { _ in try chatToolData(tamperedArgs) }
  let draft = try await api.extractReceiptDraft(
    pages: testPages, mode: .current, sourceKind: .photo, contentHash: Data("q".utf8).sha256Hex,
    book: Book())
  let review = ReceiptEngine.review(draft, in: Book())
  #expect(review.canConfirm) // arithmetic reconciles, so user may confirm after reviewing highlighted row
  #expect(!review.autoPostEligible)
  #expect(review.reconciliation.warnings.contains("unverifiedLineAmount"))
  let milk = draft.lines.first { $0.name.contains("LAIT") }
  #expect(milk?.crossChecked == false)

  // Malformed price string never converts into a guessed amount and blocks write until user fixes it.
  let badAmount = visionPayloadJSON(amountMilk: "abc")
  let badAPI = RemoteAPI(endpoint: ep) { _ in try chatToolData(badAmount) }
  let badDraft = try await badAPI.extractReceiptDraft(
    pages: testPages, mode: .current, sourceKind: .photo, contentHash: Data("w".utf8).sha256Hex,
    book: Book())
  #expect(badDraft.lines.first { $0.name.contains("LAIT") }?.amountMinor == nil)
  #expect(!ReceiptEngine.review(badDraft, in: Book()).canConfirm)
}

private final class CallCounter: @unchecked Sendable {
  private let lock = NSLock()
  private var count = 0
  func next() -> Int {
    lock.lock()
    defer { lock.unlock() }
    count += 1
    return count
  }
  var value: Int {
    lock.lock()
    defer { lock.unlock() }
    return count
  }
}

@Test func visionInvalidPageNumberRetriesOnceAndExtraFieldsRejected() async throws {
  let ep = Endpoint(address: "https://vision.invalid/v1", key: "key", model: "m")
  let counter = CallCounter()
  let retryAPI = RemoteAPI(endpoint: ep) { req in
    let n = counter.next()
    if n == 1 {
      // Page 99 is not an allowed pageIndex for this image chunk.
      return try chatToolData(visionPayloadJSON(page: 99))
    }
    let body = String(decoding: req.httpBody!, as: UTF8.self)
    #expect(body.contains("tool_call_id")) // previous tool error feedback was appended per protocol
    return try chatToolData(visionPayloadJSON(page: 0), id: "call2")
  }
  let draft = try await retryAPI.extractReceiptDraft(
    pages: testPages, mode: .current, sourceKind: .photo, contentHash: Data("r".utf8).sha256Hex,
    book: Book())
  #expect(counter.value == 2)
  #expect(draft.lines.allSatisfy { $0.page == 0 })

  // Unknown fields (e.g. unexpected extra payload) are rejected on both attempts.
  let strictAPI = RemoteAPI(endpoint: ep) { _ in
    try chatToolData(#"{"lines":[{"page":0,"sourceLine":"A 1.00","kind":"product","name":"A","amount":"1.00","hack":1}]}"#)
  }
  await #expect(throws: RemoteError.self) {
    try await strictAPI.extractReceiptDraft(
      pages: testPages, mode: .current, sourceKind: .photo, contentHash: "1", book: Book())
  }
}

@Test func multiPageModelExtractionChunksAndKeepsLastPayableTotal() async throws {
  let ep = Endpoint(address: "https://vision.invalid/v1", key: "key", model: "m")
  let counter = CallCounter()
  let api = RemoteAPI(endpoint: ep) { req in
    let currentCall = counter.next()
    let obj = try JSONSerialization.jsonObject(with: req.httpBody!) as! JSONObject
    let messages = obj["messages"] as! [JSONObject]
    let content = messages.last!["content"] as! [JSONObject]
    let imageCount = content.filter { $0["type"] as? String == "image_url" }.count
    if currentCall == 1 {
      #expect(imageCount == 4) // chunk size 4
      let chunk: JSONObject = ["lines": [
        ["page": 0, "sourceLine": "LAIT 2.00", "kind": "product", "name": "LAIT", "amount": "2.00"] as JSONObject
      ], "store": "Lidl", "currency": "EUR", "dateText": "01/12/2026"]
      return try chatToolData(String(decoding: try JSONSerialization.data(withJSONObject: chunk), as: UTF8.self))
    } else {
      #expect(imageCount == 2) // 5 remaining pages? pages.count = 6 -> 4 + 2
      let chunk: JSONObject = [
        "declaredTotal": "7.50",
        "lines": [["page": 4, "sourceLine": "CAFE 5.50", "kind": "product", "name": "CAFE", "amount": "5.50"] as JSONObject],
      ]
      return try chatToolData(String(decoding: try JSONSerialization.data(withJSONObject: chunk), as: UTF8.self))
    }
  }
  let pages = (0..<6).map { ReceiptVisionPage(pageIndex: $0, jpegData: Data([1, 2, 3])) }
  let draft = try await api.extractReceiptDraft(
    pages: pages, mode: .current, sourceKind: .scan, contentHash: "m", book: Book())
  #expect(counter.value == 2)
  #expect(draft.store == "Lidl")
  #expect(draft.declaredTotalMinor == 750) // later page payable total wins
  #expect(draft.lines.filter { $0.kind == .product }.count == 2)
  // 2.00 + 5.50 = 7.50 -> balances
  #expect(ReceiptEngine.review(draft, in: Book()).canConfirm)
}
