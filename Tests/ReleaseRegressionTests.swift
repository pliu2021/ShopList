import Foundation
import CryptoKit
import Testing
@testable import ShopCore

struct SyntheticReceiptCase: Sendable {
  let language: String
  let name: String
  let key: String
  let total: Int64
}
let releaseProducts: [(String,String,String,String)] = [
  ("牛奶","milk","lait","milk"), ("鸡蛋","eggs","oeufs","eggs"), ("黄油","butter","beurre","butter"),
  ("大米","rice","riz","rice"), ("面包","bread","pain","bread"), ("香蕉","banana","banane","banana"),
  ("苹果","apple","pomme","apple"), ("酸奶","yogurt","yaourt","yogurt"),
  ("猪肉","pork","porc","pork"), ("咖啡","coffee","cafe","coffee")
]
let syntheticReceipts: [SyntheticReceiptCase] = releaseProducts.enumerated().flatMap { index, p in
  [SyntheticReceiptCase(language: "zh", name: p.0, key: p.3, total: Int64(200 + 19 * index)),
   SyntheticReceiptCase(language: "en", name: p.1, key: p.3, total: Int64(200 + 19 * index)),
   SyntheticReceiptCase(language: "fr", name: p.2, key: p.3, total: Int64(200 + 19 * index))]
}
@Test(arguments: syntheticReceipts)
func syntheticTextReceiptRegression(_ fixture: SyntheticReceiptCase) throws {
  let (store, totalLabel, currency): (String,String,String) =
    fixture.language == "zh" ? ("盒马", "实付", "CNY") :
    (fixture.language == "fr" ? ("E. LECLERC", "Reste à payer", "EUR") : ("TESCO", "Amount due", "GBP"))
  let amount = Money.string(minor: fixture.total, currency: currency)
  let text = "\(store)\n2026-12-20 12:00\n>> ITEMS\n\(fixture.name) \(amount) \(currency)\n\(totalLabel) \(amount) \(currency)"
  let r = parseFixture(text, mode: .history)
  #expect(r.currency == currency)
  #expect(r.declaredTotalMinor == fixture.total)
  let products = r.lines.filter { $0.kind == .product }
  #expect(products.count == 1)
  #expect(products.first?.productKey == fixture.key)
  #expect(products.first?.amountMinor == fixture.total)
  #expect(ReceiptEngine.reconcile(r).differenceMinor == 0)
}
@Test @MainActor func legacySnapshotAndNewFeaturesDiskReopen() throws {
  // Shape explicitly constructed with pre-M3 keys; no production user data.
  let legacy = Data(#"{"version":1,"items":[],"history":[],"categories":[]}"#.utf8)
  let encoded = Data(SHA256.hash(data: legacy)) + legacy
  let old = try Book.read(encoded)
  #expect(old.planList.isEmpty && old.preferenceList.isEmpty && old.quoteList.isEmpty)
  let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: folder) }
  let url = folder.appending(path: "migration.store")
  let storage = try Storage(url: url)
  try storage.commit(old, replacing: Book())
  var new = try Storage(url: url).load()
  try new.setPreference(ProductPreference(key: "milk", name: "Milk", manualCycle: 7))
  try new.saveShoppingPlan(ShoppingPlan(store: "Store", plannedAt: Date().addingTimeInterval(3600), trigger: .time))
  try storage.commit(new, replacing: old)
  #expect(try Storage(url: url).load() == new)
  #expect(throws: ListError.self) { try storage.commit(Book(), replacing: old) }
  #expect(try Storage(url: url).load() == new)
}
@Test func syntheticScaleAndBackupRoundTrip() throws {
  var b = Book()
  for i in 0..<1000 {
    try b.save(Item(name: "Item \(i)", quantity: "1", unit: "pc"))
  }
  for day in 0..<1000 {
    let rows = (0..<10).map { offset in Item(name: "Product \((day * 10 + offset) % 1000)",
      quantity: "1", unit: "pc", check: UUID()) }
    b.history.append(Purchase(date: Date(timeIntervalSince1970: 1_798_230_000 - Double(day * 86_400)),
      store: "Synthetic store", lines: rows))
  }
  for i in 0..<100 {
    var receipt = parseFixture(mode: .history, hash: String(format: "%064x", i + 1))
    receipt.keepAsset = false
    b.receipts = (b.receipts ?? []) + [receipt]
  }
  let clock = ContinuousClock()
  let started = clock.now
  let data = try b.export()
  let roundTrip = try Book.read(data)
  let elapsed = started.duration(to: clock.now)
  #expect(roundTrip == b)
  #expect(roundTrip.visible.count == 1000)
  #expect(roundTrip.history.flatMap(\.lines).count == 10_000)
  #expect(roundTrip.receiptList.count == 100)
  print("Synthetic 1000 items/10000 purchase rows/100 receipts round-trip: \(elapsed), \(data.count) bytes")
}
