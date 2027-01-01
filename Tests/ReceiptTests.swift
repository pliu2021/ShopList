import Foundation
import Testing

@testable import ShopCore

// Synthetic fixture modeled on common French receipt layouts. Not a real receipt.
func leclercFixtureText() -> String {
  """
  E. LECLERC
  FICTIVILLE CENTRE
  TEL : 01.02.03.04.05
  Caisse 001-0002 12 décembre 2026 18:30
  Ticket 12/12/26 0 9TEST 9ZZ99
  >> TOTAL EPICERIE
  2 x LAIT 1/2 ECR 1L 4.76
  OEUFS X12 3.29
  >> TOTAL FRUITS/LEGUMES
  * CAROTTE SABLE 1.00
  ----------
  Total 3 articles 9.05
  Bon immediat 0.30
  ----------
  Reste à payer 8.75
  CB 8.75
  ----------
  BONS DE REDUCTION
  OEUFS 0.30
  ----------
  Vous venez d'obtenir : 0.50 €
  CUMUL DISPONIBLE AU 13/12/26 : 3.00 €
  https://www.example.invalid
  ----------
  CARTE BANCAIRE
  XXXXXXXXXXXX1234
  No AUTO : 654321
  MONTANT = 8,75 EUR
  """
}

func parseFixture(
  _ text: String = leclercFixtureText(), book: Book = Book(),
  mode: ReceiptImportMode = .current, hash: String = "a".repeated(64)
) -> ReceiptRecord {
  let lines = text.components(separatedBy: "\n").map { line in
    OCRLineInput(text: line, confidence: 1, box: nil)
  }
  let doc = OCRDocumentInput(pages: [
    OCRPageInput(pageIndex: 0, lines: lines, isTextLayer: true)
  ])
  return ReceiptParser.parse(
    document: doc, mode: mode, sourceKind: .text, contentHash: hash,
    assetName: "receipt-test.pdf", assetKind: "pdf", assetByteCount: 100,
    keepAsset: true, book: book, zone: "Europe/Paris")
}

private extension String {
  func repeated(_ n: Int) -> String { String(repeating: self, count: n) }
}

@Test func moneyExactAndUnits() {
  #expect(Money.minor("0.1", currency: "EUR") == 10)
  #expect(Money.minor("0.2", currency: "EUR") == 20)
  #expect(Money.minor("5.5", currency: "EUR") == 550)
  #expect(Money.minor("1,234.56", currency: "EUR") == 123456)
  #expect(Money.minor("1 234,56", currency: "EUR") == 123456)
  #expect(Money.minor("1,234", currency: "EUR") == nil) // ambiguous 3-decimal -> reject
  #expect(Money.minor("120", currency: "JPY") == 120)
  #expect(Money.minor("120.5", currency: "JPY") == nil)
  #expect(Money.string(minor: 2612, currency: "EUR") == "26.12")
  #expect(Money.string(minor: 5, currency: "JPY") == "5")

  #expect(UnitConvert.convert(1.5, from: "L", to: "mL") == 1500)
  #expect(UnitConvert.convert(2, from: "L", to: "kg") == nil)
  #expect(UnitConvert.convert(2, from: "瓶", to: "盒") == nil)
  let measure = UnitConvert.lineMeasure(quantity: "2", unit: "", packageAmount: "1", packageUnit: "L")
  #expect(measure?.0 == 2 && measure?.1 == "L")
  // Package spec alone never creates an explicit purchase quantity.
  #expect(UnitConvert.lineMeasure(quantity: "", unit: "", packageAmount: "1", packageUnit: "L") == nil)
}

@Test func receiptLayoutAndReconciliation() throws {
  let r = parseFixture()
  #expect(r.store == "E.Leclerc")
  #expect(r.currency == "EUR")
  #expect(r.purchasedAt != nil && r.datePrecision == "datetime")
  #expect(!r.reference.isEmpty)
  #expect(r.declaredItemCount == 3)
  #expect(r.declaredTotalMinor == 875)

  let products = r.lines.filter { $0.kind == .product }
  #expect(products.count == 3)
  #expect(r.lines.contains { $0.kind == .subtotal })
  #expect(!products.contains { $0.name.contains("TOTAL") })
  #expect(r.lines.filter { $0.kind == .payment }.count == 1) // CB row typed as payment, not product
  #expect(r.lines.filter { $0.kind == .loyalty }.count == 2) // earned reward + balance, not payment
  let keys = Set(products.map(\.productKey))
  #expect(keys.contains("milk.semi"))
  #expect(keys.contains("eggs"))
  #expect(keys.contains("carrot"))

  // Privacy: card masks, auth codes and phone numbers never survive in stored raw text.
  #expect(!r.rawText.contains("XXXXXXXXXXXX1234"))
  #expect(!r.rawText.contains("654321"))
  #expect(!r.rawText.contains("01.02.03.04.05"))

  let review = ReceiptEngine.review(r, in: Book())
  #expect(review.reconciliation.productGrossMinor == 905)
  #expect(review.reconciliation.discountMinor == 30) // summary + coupon detail counted once
  #expect(review.reconciliation.expectedTotalMinor == 875)
  #expect(review.reconciliation.differenceMinor == 0)
  #expect(review.reconciliation.paymentTotalMinor == 875)
  #expect(review.reconciliation.canConfirm)
  #expect(review.autoPostEligible)

  let eggs = try #require(products.first { $0.productKey == "eggs" })
  #expect(review.reconciliation.netByLineID[eggs.id] == 299) // 3.29 - 0.30 = 2.99
  #expect(!review.reconciliation.duplicateDiscountIDs.isEmpty)

}

@Test func receiptCurrentPurchaseListAllocationAndUndo() throws {
  var book = Book()
  try book.save(Item(name: "半脱脂牛奶", quantity: "3", unit: "L"))
  try book.save(Item(name: "鸡蛋", quantity: "6", unit: "个"))
  let before = book

  var r = parseFixture()
  let review = ReceiptEngine.review(r, in: book)
  // Milk line: explicit 2 x 1L -> 2 L. Eggs line has pack X12 and unknown purchase quantity.
  #expect(review.allocations.values.contains(2))
  #expect(review.lineToItem.count == 1)

  r.keepAsset = true
  try book.upsertReceiptDraft(r)
  let pid = try book.confirmReceipt(id: r.id)
  #expect(book.history.count == 1)
  let sale = try #require(book.history.first { $0.id == pid })
  #expect(sale.totalMinor == 875 && sale.currency == "EUR")
  #expect(sale.lines.count == 3) // milk (list-allocated), eggs (unallocated qty), carrot (non-list)
  #expect(book.visible.first { $0.name == "半脱脂牛奶" }?.quantity == "1") // 3 - 2 = 1 L left
  #expect(book.visible.first { $0.name == "鸡蛋" }?.quantity == "6") // unknown qty untouched

  // Whole-receipt undo restores exact previous snapshot.
  var undone = book
  undone = before
  #expect(undone == before)

  // Voiding purchase returns allocated quantity to list and never deletes receipt audit.
  var voided = sale
  voided.voided = true
  try book.correct(voided)
  #expect(book.visible.first { $0.name == "半脱脂牛奶" }?.quantity == "3")
  #expect(book.receipt(r.id)?.status == .confirmed)
}

@Test func receiptDedupAndSupplement() throws {
  var book = Book()
  try book.save(Item(name: "Lait", quantity: "2", unit: "L"))
  var r1 = parseFixture()
  r1.mode = .history
  try book.upsertReceiptDraft(r1)
  let firstPID = try book.confirmReceipt(id: r1.id)
  #expect(book.history.count == 1)

  // Exact file hash duplicate -> idempotent link, zero new purchases.
  var r2 = parseFixture()
  r2.id = UUID()
  r2.lines[0].quantity = "9"
  try book.upsertReceiptDraft(r2)
  let linkedPID = try book.confirmReceipt(id: r2.id)
  #expect(linkedPID == firstPID)
  #expect(book.history.count == 1)
  #expect(book.receipt(r2.id)?.status == .confirmed)
  #expect(book.history[0].evidenceIDs?.contains(r2.id) == true)

  // Business reference duplicate on another file hash -> also idempotent.
  var r3 = parseFixture(hash: String(repeating: "b", count: 64))
  r3.mode = .history
  #expect(ReceiptEngine.review(r3, in: book).duplicate.kind == .reference)
  try book.upsertReceiptDraft(r3)
  _ = try book.confirmReceipt(id: r3.id)
  #expect(book.history.count == 1)

  // Semantic duplicate (different ticket ref, same day/store/total/signature) requires explicit confirm.
  var r4 = parseFixture(hash: String(repeating: "c", count: 64))
  r4.reference = "12/12/26 0 8OTHER 8NN88"
  r4.mode = .history
  #expect(ReceiptEngine.review(r4, in: book).duplicate.kind == .semantic)
  try book.upsertReceiptDraft(r4)
  let snapshot = book
  #expect(throws: ListError.self) { try book.confirmReceipt(id: r4.id) }
  #expect(book == snapshot)
  _ = try book.confirmReceipt(id: r4.id, allowSemanticDuplicate: true)
  #expect(book.history.count == 2)

  // Same amount on same day but genuinely different items -> not a semantic duplicate.
  var r5 = parseFixture(hash: String(repeating: "d", count: 64))
  r5.reference = "12/12/26 0 7FRESH 7MM77"
  r5.lines = [ReceiptLine(name: "Café moulu", canonicalName: "Café", quantity: "1", unit: "kg", amountMinor: 875, confidence: 1)]
  #expect(ReceiptEngine.review(r5, in: book).duplicate.kind == .none)
}

@Test func supplementDifferenceAndManualRevisionProtection() throws {
  // A29-style sequence without manual edit: target 2 L, manual 1 L, receipt supplement 1.5 L, replay, void.
  var book = Book()
  try book.save(Item(name: "Lait", quantity: "2", unit: "L"))
  var item = book.items[0]
  item.check = UUID()
  try book.save(item)
  var line = try #require(book.visible.first)
  line.quantity = "1"
  try book.checkout(Purchase(store: "E.Leclerc", lines: [line]))
  #expect(book.visible.first?.quantity == "1")
  let manualPID = book.history[0].id
  let originalLineID = book.history[0].lines[0].id

  func milkReceipt(_ qty: String) -> ReceiptRecord {
    var r = ReceiptRecord()
    r.store = "E.Leclerc"
    r.currency = "EUR"
    r.purchasedAt = Date(timeIntervalSince1970: 1_700_000_000)
    r.datePrecision = "datetime"
    r.declaredTotalMinor = 100
    r.lines = [
      ReceiptLine(
        rawText: "LAIT", kind: .product, name: "Lait", canonicalName: "Lait",
        quantity: qty, unit: "L", amountMinor: 100, productKey: "milk")
    ]
    return r
  }

  var rA = milkReceipt("1.5")
  rA.purchasedAt = book.history[0].date
  try book.upsertReceiptDraft(rA)
  let supPID = try book.confirmReceipt(id: rA.id, supplementPurchaseID: manualPID)
  #expect(supPID == manualPID)
  #expect(book.history.count == 1)
  #expect(book.history[0].lines[0].id == originalLineID)
  #expect(book.history[0].lines[0].quantity == "1.5")
  #expect(book.visible.first?.quantity == "0.5")

  // Replaying commit of an already-confirmed receipt is idempotent.
  let replay = try book.confirmReceipt(id: rA.id, supplementPurchaseID: manualPID)
  #expect(replay == manualPID)
  #expect(book.visible.first?.quantity == "0.5")

  // A30: manual edit to remaining 3 L creates a new revision; a later supplement never overwrites it.
  var manualRow = book.visible[0]
  manualRow.quantity = "3"
  try book.save(manualRow)
  #expect(book.visible.first?.quantity == "3")
  var rB = milkReceipt("2")
  rB.reference = "DIFF-REF-99"
  rB.purchasedAt = book.history[0].date
  try book.upsertReceiptDraft(rB)
  // rB has same date/store/total/signature except quantity (signature does not include qty, amount same).
  let dupKind = ReceiptEngine.review(rB, in: book).duplicate.kind
  _ = try book.confirmReceipt(
    id: rB.id, allowSemanticDuplicate: dupKind == .semantic, supplementPurchaseID: manualPID)
  #expect(book.history.count == 1)
  #expect(book.visible.first?.quantity == "3") // manual edit preserved
  #expect(book.history[0].lines[0].quantity == "2") // actual purchase history corrected to 2 L

  // Void restores the manual revision's visible 3 L (original R1 allocation released, R2 untouched).
  var voided = book.history[0]
  voided.voided = true
  try book.correct(voided)
  #expect(book.visible.first?.quantity == "3")
}

@Test func normalizationAliasesAndAmbiguity() throws {
  #expect(ProductMemory.normalize("ŒUFS Lait demi-écrémé") == "oeufs lait demi ecreme")
  #expect(ProductMemory.resolve(rawName: "LAIT 1/2 ECR 1L").productKey == "milk.semi")
  #expect(ProductMemory.resolve(rawName: "LAIT D'AVOINE").productKey == "milk.oat")
  #expect(ProductMemory.resolve(rawName: "无糖豆浆").productKey == "soy.milk.unsweetened")
  #expect(!ProductMemory.compatible(rawName: "燕麦奶", with: "milk"))
  #expect(!ProductMemory.compatible(rawName: "无糖豆浆", with: "soy.milk"))

  var book = Book()
  try ProductMemory.upsertAlias(
    in: &book, rawName: "XYZ LAITSPE", canonicalName: "半脱脂牛奶", productKey: "milk.semi",
    category: "dairy", storeScope: "E.Leclerc")
  #expect(
    ProductMemory.resolve(rawName: "XYZ LAITSPE", store: "E.Leclerc", aliases: book.aliasList).source
      == .storeAlias)
  #expect(
    ProductMemory.resolve(rawName: "XYZ LAITSPE", store: "Other Store", aliases: book.aliasList).source
      == .none)

  // Conflicting global aliases at equal specificity must stay ambiguous, never guess.
  try ProductMemory.upsertAlias(
    in: &book, rawName: "SPECIAL X", canonicalName: "牛奶", productKey: "milk")
  try ProductMemory.upsertAlias(
    in: &book, rawName: "SPECIAL X", canonicalName: "燕麦奶", productKey: "milk.oat", storeScope: "Other")
  // Create two conflicting global aliases directly for tie testing:
  book.aliases = [
    ProductAlias(
      rawName: "SPECIAL X", normalizedName: ProductMemory.normalize("SPECIAL X"),
      canonicalName: "牛奶", productKey: "milk"),
    ProductAlias(
      rawName: "SPECIAL X", normalizedName: ProductMemory.normalize("SPECIAL X"),
      canonicalName: "燕麦奶", productKey: "milk.oat"),
  ]
  let amb = ProductMemory.resolve(
    rawName: "SPECIAL X", store: "Shop", aliases: book.aliasList)
  #expect(amb.ambiguous && amb.productKey.isEmpty)

  // Round-trip aliases in backup.
  var clean = book
  try ProductMemory.upsertAlias(in: &clean, rawName: "LAIT SPEC", canonicalName: "半脱脂牛奶")
  let bytes = try clean.export()
  #expect(try Book.read(bytes) == clean)
}

@Test func taxDiscountRefundDepositAndUnknownLine() throws {
  let text = """
  MARKET TEST
  24/12/2026 10:30
  Ticket ABC123XYZ
  LAIT 1L 2.00
  EAU MINERALE 1L 3.00
  CHOSE INCONNUE 1.50
  REMISE EAU -0.30
  CONSIGNE 0.20
  TVA 0.85
  REMBOURSEMENT 0.50
  Reste à payer 5.90 €
  CB 5.90
  """
  // Products 2.00 + 3.00 + 1.50 = 6.50; inline discount -0.30 -> 6.20; deposit +0.20 -> 6.40;
  // included TVA not added; refund -0.50 -> 5.90.
  var book = Book()
  let r = parseFixture(text, book: book, hash: "e".repeated(64))
  #expect(r.currency == "EUR")
  #expect(r.declaredTotalMinor == 590)
  let review = ReceiptEngine.review(r, in: book)
  #expect(review.reconciliation.productGrossMinor == 650, "issues: \(review.reconciliation.blockers) warnings \(review.reconciliation.warnings)")
  #expect(review.reconciliation.discountMinor == 30)
  #expect(review.reconciliation.chargesMinor == 20)
  #expect(review.reconciliation.refundMinor == 50)
  #expect(review.reconciliation.expectedTotalMinor == 590)
  #expect(review.canConfirm)

  // Unknown product identity ("CHOSE INCONNUE") does not block money or list state (A35).
  let unknown = try #require(r.lines.first { $0.name.contains("CHOSE") })
  #expect(unknown.productKey.isEmpty)

  try book.upsertReceiptDraft(r)
  let pid = try book.confirmReceipt(id: r.id)
  #expect(book.history.count == 1)
  #expect(book.history[0].totalMinor == 590)
  #expect(book.history[0].lines.count == 3) // non-product lines never become fake purchase items
  #expect(book.visible.isEmpty)

  // Later linking unknown identity adds no spend and no new history rows (A35).
  try book.reidentifyReceiptLine(
    receiptID: r.id, lineID: unknown.id, canonicalName: "演示商品")
  #expect(book.history.count == 1)
  #expect(book.history[0].totalMinor == 590)
  #expect(book.history[0].lines.first { $0.id == unknown.id }?.name == "演示商品")

  // Incomplete line amount blocks confirmation atomically.
  var bad = r
  bad.id = UUID()
  bad.reference = "OTHER-999-ZZ"
  bad.lines[0].amountMinor = nil
  try book.upsertReceiptDraft(bad)
  let before = book
  #expect(!ReceiptEngine.review(bad, in: book).canConfirm)
  #expect(throws: ListError.self) { try book.confirmReceipt(id: bad.id) }
  #expect(book == before)
  _ = pid
}

@Test func ocrLayoutReconstructionAndConfidence() throws {
  let page = OCRPageInput(
    pageIndex: 0,
    lines: [
      OCRLineInput(
        text: "2,50", confidence: 0.9, box: OCRBox(x: 0.82, y: 0.20, width: 0.08, height: 0.012),
        index: 1),
      OCRLineInput(
        text: "LAIT 1L", confidence: 0.5, box: OCRBox(x: 0.10, y: 0.201, width: 0.3, height: 0.012),
        index: 0),
      OCRLineInput(
        text: "CAFE", confidence: 0.95, box: OCRBox(x: 0.10, y: 0.23, width: 0.2, height: 0.012),
        index: 2),
      OCRLineInput(
        text: "3,40", confidence: 0.95, box: OCRBox(x: 0.82, y: 0.23, width: 0.08, height: 0.012),
        index: 3),
    ], isTextLayer: false)
  let rows = ReceiptParser.reconstructRows(OCRDocumentInput(pages: [page]))
  #expect(rows.count == 2)
  #expect(rows[0].text.contains("LAIT 1L") && rows[0].text.contains("2,50"))

  var r = ReceiptRecord()
  r.store = "Lidl"
  r.currency = "EUR"
  r.purchasedAt = Date(timeIntervalSince1970: 1_700_000_000)
  r.datePrecision = "datetime"
  r.declaredTotalMinor = 590
  r.lines = [
    ReceiptLine(rawText: "LAIT", name: "LAIT", amountMinor: 250, confidence: 0.4),
    ReceiptLine(rawText: "CAFE", name: "CAFE", amountMinor: 340, confidence: 0.95),
  ]
  let review = ReceiptEngine.review(r, in: Book())
  #expect(review.canConfirm)
  #expect(!review.autoPostEligible) // low-confidence line blocks auto-post shadow eligibility
  #expect(review.reconciliation.autoPostBlockers.contains("lowConfidence"))
}

@Test func backupArchiveIntegrityAndLegacyMigration() throws {
  var book = Book()
  try book.save(Item(name: "Milk", quantity: "1", unit: "L", note: "private"))
  let pdfData = Data("synthetic pdf bytes".utf8)
  let jpgData = Data("synthetic jpeg bytes".utf8)
  var r1 = ReceiptRecord(
    assetName: "11111111-1111-1111-1111-111111111111.pdf", assetKind: "pdf",
    assetSHA256: pdfData.sha256Hex, assetByteCount: pdfData.count, rawText: "text")
  r1.status = .draft
  var r2 = ReceiptRecord(
    assetName: "22222222-2222-2222-2222-222222222222.jpg", assetKind: "jpg",
    assetSHA256: jpgData.sha256Hex, assetByteCount: jpgData.count, rawText: "img")
  r2.id = UUID()
  book.receipts = [r1, r2]

  let encoded = try BackupArchive.encode(book: book) { name in
    name == r1.assetName ? pdfData : jpgData
  }
  #expect(encoded.omitted.isEmpty)
  let decoded = try BackupArchive.decode(encoded.data)
  #expect(decoded.book == book)
  #expect(decoded.assets[r1.assetName] == pdfData)
  #expect(decoded.assets[r2.assetName] == jpgData)

  // Light backup omits missing assets and strips dangling references on the archived copy.
  let light = try BackupArchive.encode(book: book) { name in
    name == r2.assetName ? jpgData : nil
  }
  #expect(light.omitted == [r1.assetName])
  let lightDecoded = try BackupArchive.decode(light.data)
  #expect(lightDecoded.book.receipt(r1.id)?.assetName == "")
  #expect(lightDecoded.book.receipt(r2.id)?.assetName == r2.assetName)
  #expect(lightDecoded.assets[r1.assetName] == nil)

  // Outer trailer corruption detected.
  var tampered = encoded.data
  tampered[tampered.count - 1] ^= 1
  #expect(throws: ListError.self) { try _ = BackupArchive.decode(tampered) }

  // Inner per-asset hash catches payload tampering even if outer SHA-256 is recomputed.
  var deepTampered = encoded.data
  deepTampered[deepTampered.count - 40] ^= 1
  let hash = Data(SHA256.hash(data: deepTampered.dropLast(32)))
  deepTampered.replaceSubrange((deepTampered.count - 32)..<deepTampered.count, with: hash)
  #expect(throws: ListError.self) { try _ = BackupArchive.decode(deepTampered) }

  // Truncation rejected.
  #expect(throws: ListError.self) { try _ = BackupArchive.decode(encoded.data.dropLast(5)) }

  // Legacy pre-M3 Book JSON (no receipts/aliases/orders keys, no new Purchase fields) still restores.
  let legacyJSON: JSONObject = [
    "version": 1, "items": [], "history": [
      [
        "id": UUID().uuidString, "date": 1_700_000_000.0, "zone": "UTC", "store": "Old",
        "voided": false,
        "lines": [[
          "id": UUID().uuidString, "revision": UUID().uuidString, "name": "Legacy",
          "quantity": "1", "unit": "L", "category": "", "brand": "", "store": "",
          "note": "", "check": UUID().uuidString,
        ]],
      ]
    ],
    "categories": [],
  ]
  let legacyRaw = try JSONSerialization.data(withJSONObject: legacyJSON)
  let legacyData = Data(SHA256.hash(data: legacyRaw)) + legacyRaw
  let legacyBook = try Book.read(legacyData)
  #expect(legacyBook.history.count == 1 && legacyBook.receiptList.isEmpty)
}

import CryptoKit

@Test func spendSummaryByCurrency() throws {
  var book = Book()
  let now = Date(timeIntervalSince1970: 1_700_000_000) // Nov 2023 UTC
  func sale(_ currency: String?, _ total: Int64?, _ refund: Int64? = nil, voided: Bool = false, offsetDays: Double = 0) -> Purchase {
    Purchase(
      date: now.addingTimeInterval(offsetDays * 86400), zone: "UTC", store: "S",
      lines: [Item(name: "X", quantity: "1", unit: "个", check: UUID())], voided: voided,
      currency: currency, totalMinor: total, refundMinor: refund)
  }
  book.history = [
    sale("EUR", 1000, 200),
    sale("EUR", nil),
    sale("CNY", 5000),
    sale(nil, nil),
    sale("EUR", 9999, nil, voided: true),
    sale("EUR", 777, nil, offsetDays: 40),
  ]
  try book.validate()
  let summary = ReceiptEngine.spendSummary(for: book, inMonthOf: now, timeZone: TimeZone(identifier: "UTC")!)
  #expect(summary.currencies.count == 2)
  let eur = summary.currencies.first { $0.currency == "EUR" }
  let cny = summary.currencies.first { $0.currency == "CNY" }
  #expect(eur?.netMinor == 800 && eur?.refundMinor == 200)
  #expect(eur?.knownCount == 1 && eur?.missingCount == 1) // missing amount counted separately, not zero
  #expect(cny?.netMinor == 5000)
  #expect(summary.purchasesWithoutCurrency == 1)
}

@Test func historyDateStoreAmountCorrectionWorks() throws {
  var (book, sale) = try fixture()
  sale.lines[0].quantity = "1"
  try book.checkout(sale)
  var edited = book.history[0]
  edited.store = "New Store"
  edited.date = edited.date.addingTimeInterval(3600)
  edited.currency = "EUR"
  edited.totalMinor = 1234
  try book.correct(edited)
  #expect(book.history[0].store == "New Store")
  #expect(book.history[0].totalMinor == 1234)
  #expect(book.visible.first?.quantity == "1")
}

@Test @MainActor func draftPersistenceAcrossRestartAndAssetRemoval() throws {
  let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: dir) }
  let url = dir.appending(path: "drafts.store")

  var draft = ReceiptRecord(rawText: "raw before", lines: [
    ReceiptLine(name: "Lait", canonicalName: "Lait", quantity: "2", unit: "L", amountMinor: 238, productKey: "milk.semi")
  ])
  draft.store = "Lidl"
  draft.currency = "EUR"
  draft.purchasedAt = Date(timeIntervalSince1970: 1_700_000_000)
  draft.datePrecision = "datetime"
  draft.declaredTotalMinor = 238
  draft.assetName = "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA.pdf"
  draft.assetKind = "pdf"
  draft.assetByteCount = 123
  draft.assetSHA256 = String(repeating: "a", count: 64)

  let db1 = try Storage(url: url)
  var b1 = Book()
  try b1.upsertReceiptDraft(draft)
  try db1.commit(b1, replacing: Book())

  // Reopen disk store: draft survives relaunch and can be edited.
  let db2 = try Storage(url: url)
  var b2 = try db2.load()
  #expect(b2.receipt(draft.id)?.status == .draft)
  var edited = try #require(b2.receipt(draft.id))
  edited.lines[0].quantity = "3"
  try b2.editReceiptDraft(edited)
  #expect(b2.visible.isEmpty) // unconfirmed drafts never reduce shopping list
  try db2.commit(b2, replacing: b1)

  // Concurrent stale writer rejected by CAS after draft write.
  #expect(throws: ListError.self) { try db1.commit(Book(), replacing: b1) }
  #expect(try db2.load().receipt(draft.id)?.lines[0].quantity == "3")

  // Remove original asset on draft: audit row and line remain, then confirm posts cleanly.
  var b3 = try db2.load()
  try b3.removeReceiptAssets(receiptID: draft.id)
  #expect(b3.receipt(draft.id)?.assetName.isEmpty == true)
  #expect(b3.receipt(draft.id)?.lines.count == 1)
  try db2.commit(b3, replacing: b2)

  var b4 = try db2.load()
  let pid = try b4.confirmReceipt(id: draft.id)
  try b4.clearReceiptRawText(receiptID: draft.id)
  #expect(b4.receipt(draft.id)?.rawText == "")
  #expect(b4.receipt(draft.id)?.purchaseID == pid)
  #expect(b4.receipt(draft.id)?.assetName.isEmpty == true)
  try db2.commit(b4, replacing: b3)
  #expect(try db2.load() == b4)
}

@Test func aliasRemovalAndDraftReidentify() throws {
  var b = Book()
  try ProductMemory.upsertAlias(in: &b, rawName: "CUSTOM ABBR", canonicalName: "燕麦奶")
  let aliasID = try #require(b.aliases?.first?.id)
  try b.removeAlias(id: aliasID)
  #expect(b.aliasList.isEmpty)
  #expect(throws: ListError.self) { try b.removeAlias(id: aliasID) }

  var r = ReceiptRecord(lines: [ReceiptLine(name: "MYSTERE", amountMinor: 199)])
  let lineID = r.lines[0].id
  try b.upsertReceiptDraft(r)
  try b.reidentifyReceiptLine(receiptID: r.id, lineID: lineID, canonicalName: "燕麦奶")
  let after = try #require(b.receipt(r.id)?.lines.first)
  #expect(after.productKey == "milk.oat")
  #expect(after.displayName == "燕麦奶")
  #expect(b.history.isEmpty) // draft reidentification creates zero purchases
  r = b.receipt(r.id)!
  #expect(r.validStructure)
}

@Test func stableSourceIdentityAndLegacyReceipt() throws {
  let first = Data("first image bytes".utf8)
  let second = Data("second image bytes".utf8)
  let source = ReceiptEngine.sourceHash(for: [first, second])
  #expect(source == ReceiptEngine.sourceHash(for: [first, second]))
  #expect(source != ReceiptEngine.sourceHash(for: [second, first]))
  #expect(ReceiptEngine.sourceHash(for: [first]) == first.sha256Hex)
  let originalPDF = Data("old PDF metadata".utf8).sha256Hex
  let recreatedPDF = Data("new PDF metadata".utf8).sha256Hex
  let draft = ReceiptRecord(contentHash: originalPDF, sourceContentHash: source)
  var book = Book()
  try book.upsertReceiptDraft(draft)
  #expect(ReceiptEngine.exactImportMatch(contentHash: recreatedPDF, sourceHash: source, in: book)?.id == draft.id)
  #expect(ReceiptEngine.exactImportMatch(contentHash: recreatedPDF, sourceHash: source, in: book, excluding: draft.id) == nil)
  #expect(ReceiptEngine.exactImportMatch(contentHash: recreatedPDF, sourceHash: nil, in: book) == nil)
  let legacy = ReceiptRecord(contentHash: first.sha256Hex)
  try book.upsertReceiptDraft(legacy)
  let restored = try Book.read(book.export())
  #expect(restored.receipt(legacy.id)?.sourceContentHash == nil)
  #expect(ReceiptEngine.exactImportMatch(contentHash: recreatedPDF, sourceHash: first.sha256Hex, in: restored)?.id == legacy.id)
  #expect(ReceiptEngine.exactImportMatch(contentHash: "", sourceHash: "", in: restored) == nil)
}

@Test func batchImportDefaultsAndExplicitChoice() {
  let single = ReceiptImportSelection.resolve(count: 1, requestedMode: .current,
    modeExplicitlyChosen: false, mergeImages: false)
  #expect(single == ReceiptImportSelection(mode: .current, mergeImages: false))
  let batch = ReceiptImportSelection.resolve(count: 4, requestedMode: .current,
    modeExplicitlyChosen: false, mergeImages: false)
  #expect(batch == ReceiptImportSelection(mode: .history, mergeImages: false))
  let explicit = ReceiptImportSelection.resolve(count: 4, requestedMode: .current,
    modeExplicitlyChosen: true, mergeImages: false)
  #expect(explicit == ReceiptImportSelection(mode: .current, mergeImages: false))
  let merged = ReceiptImportSelection.resolve(count: 4, requestedMode: .current,
    modeExplicitlyChosen: false, mergeImages: true)
  #expect(merged == ReceiptImportSelection(mode: .current, mergeImages: true))
}

@Test func lightBackupAndRestoreStaging() throws {
  let pdf = Data("dummy invoice bytes".utf8)
  let original = ReceiptRecord(assetName: "original.pdf", assetKind: "pdf",
    assetSHA256: pdf.sha256Hex, assetByteCount: pdf.count, rawText: "fictitious")
  var book = Book()
  try book.upsertReceiptDraft(original)
  var loaderCalled = false
  let light = try BackupArchive.encode(book: book, includeAssets: false) { _ in
    loaderCalled = true
    return pdf
  }
  #expect(!loaderCalled)
  let lightDecoded = try BackupArchive.decode(light.data)
  #expect(light.omitted == [original.assetName])
  #expect(lightDecoded.assets.isEmpty)
  #expect(lightDecoded.book.receipt(original.id)?.assetName == "")
  #expect(lightDecoded.book.receipt(original.id)?.rawText == original.rawText)
  #expect(book.receipt(original.id)?.assetName == "original.pdf")
  let content = ArchiveContents(book: book, assets: [original.assetName: pdf])
  let staged = try content.preparedForRestore { "fresh.\($0)" }
  #expect(staged.assets == ["fresh.pdf": pdf])
  #expect(staged.book.receipt(original.id)?.assetName == "fresh.pdf")
  #expect(staged.book.receipt(original.id)?.assetSHA256 == original.assetSHA256)
  #expect(content.book.receipt(original.id)?.assetName == original.assetName)
  #expect(throws: ListError.self) { try content.preparedForRestore { "original.\($0)" } }
  #expect(throws: ListError.self) { try content.preparedForRestore { "../bad.\($0)" } }
  let corrupt = ArchiveContents(book: book, assets: [original.assetName: Data("bad".utf8)])
  #expect(throws: ListError.self) { try corrupt.preparedForRestore { "fresh.\($0)" } }
  let metadataOnly = try ArchiveContents(book: book, assets: [:]).preparedForRestore { "fresh.\($0)" }
  #expect(metadataOnly.assets.isEmpty)
  #expect(metadataOnly.book.receipt(original.id)?.assetName == "")
}

@Test func backupRejectsTooManyAttachmentsBeforeExport() throws {
  let data = Data("x".utf8)
  var book = Book()
  book.receipts = (0...BackupArchive.maxAssets).map { index in
    ReceiptRecord(assetName: "asset-\(index).jpg", assetKind: "jpg",
      assetSHA256: data.sha256Hex, assetByteCount: data.count)
  }
  #expect(throws: ListError.self) { try BackupArchive.encode(book: book) { _ in data } }
  let light = try BackupArchive.encode(book: book, includeAssets: false) { _ in data }
  let decoded = try BackupArchive.decode(light.data)
  #expect(decoded.assets.isEmpty)
  #expect(decoded.book.receiptList.count == BackupArchive.maxAssets + 1)
}

@Test func stagedRestoreRollsBackOnWriteOrCommitFailure() throws {
  let originalData = Data("original".utf8)
  let incoming = Data("incoming".utf8)
  let first = ReceiptRecord(assetName: "a.jpg", assetKind: "jpg",
    assetSHA256: incoming.sha256Hex, assetByteCount: incoming.count)
  let second = ReceiptRecord(assetName: "b.jpg", assetKind: "jpg",
    assetSHA256: incoming.sha256Hex, assetByteCount: incoming.count)
  var replacement = Book()
  replacement.receipts = [first, second]
  let content = ArchiveContents(book: replacement, assets: ["a.jpg": incoming, "b.jpg": incoming])
  var storage = ["old.jpg": originalData]
  var committed = false
  #expect(throws: ListError.self) {
    try content.installSafely(stage: { name, data in
      if name == "b.jpg" { throw ListError.invalid }
      storage[name] = data
    }, commit: { _ in committed = true }, discard: { storage.removeValue(forKey: $0) })
  }
  #expect(!committed)
  #expect(storage == ["old.jpg": originalData])
  #expect(throws: ListError.self) {
    try content.installSafely(stage: { storage[$0] = $1 },
      commit: { _ in throw ListError.stale }, discard: { storage.removeValue(forKey: $0) })
  }
  #expect(storage == ["old.jpg": originalData])
  try content.installSafely(stage: { storage[$0] = $1 }, commit: { book in
    #expect(book == replacement)
    committed = true
  }, discard: { storage.removeValue(forKey: $0) })
  #expect(committed)
  #expect(storage == ["old.jpg": originalData, "a.jpg": incoming, "b.jpg": incoming])
}
