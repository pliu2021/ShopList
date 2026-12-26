import Foundation
import Testing

@testable import ShopCore

func fixture() throws -> (Book, Purchase) {
  var book = Book()
  try book.save(
    Item(name: "Lait", quantity: "2", unit: "L", category: "Frais", note: "private", check: UUID()))
  return (book, Purchase(lines: book.visible))
}
@Test func quantities() throws {
  let milk = Item(name: "牛奶", quantity: "1", unit: "L")
  #expect(milk.merged(with: Item(name: "牛奶", quantity: "500", unit: "mL"))?.quantity == "1.5")
  #expect(milk.merged(with: Item(name: "牛奶", quantity: "1", unit: "盒")) == nil)
  #expect("1,5".amount == 1.5)
  for s in ["-3", "0", "2 L", "1e9", "nan", "1.0000001"] { #expect(s.amount == nil) }
}
@Test func allocation() throws {
  var (book, p) = try fixture()
  #expect(book.history.isEmpty)
  p.lines[0].quantity = "1"
  try book.checkout(p)
  #expect(book.visible.first?.quantity == "1")
  p.lines[0].quantity = "1.5"
  try book.correct(p)
  try book.correct(p)
  #expect(book.visible.first?.quantity == "0.5")
  p.voided = true
  try book.correct(p)
  #expect(book.visible.first?.quantity == "2")
}
@Test func revision() throws {
  var (book, p) = try fixture()
  p.lines[0].quantity = "1"
  try book.checkout(p)
  var row = book.visible[0]
  row.quantity = "3"
  try book.save(row)
  p.lines[0].quantity = "2"
  try book.correct(p)
  #expect(book.visible.first?.quantity == "3")
  book.items = []
  p.voided = true
  try book.correct(p)
  #expect(book.visible.isEmpty)
}
@Test func restore() throws {
  var (book, p) = try fixture()
  p.lines[0].quantity = "5"
  try book.checkout(p)
  #expect(book.visible.isEmpty)
  var bytes = try book.export()
  #expect(try Book.read(bytes) == book)
  #expect(throws: ListError.self) { try Book.read(bytes.dropLast()) }
  bytes[0] ^= 1
  #expect(throws: ListError.self) { try Book.read(bytes) }
  book.history.append(p)
  #expect(throws: ListError.self) { try book.export() }
}
@Test @MainActor func disk() throws {
  let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: dir) }
  let url = dir.appending(path: "test.store")
  let (initial, p) = try fixture()
  try Storage(url: url).commit(initial, replacing: Book())
  let db = try Storage(url: url)
  var book = try db.load()
  #expect(book == initial)
  try book.checkout(p)
  try db.commit(book, replacing: initial)
  #expect(throws: ListError.self) { try db.commit(Book(), replacing: initial) }
  var reopened = try Storage(url: url).load()
  try reopened.checkout(p)
  var duplicate = p
  duplicate.id = UUID()
  #expect(throws: ListError.self) { try reopened.checkout(duplicate) }
  #expect(reopened.history.count == 1)
  #expect(reopened.visible.isEmpty)
  let backup = try reopened.export()
  try db.commit(Book(), replacing: book)
  try db.commit(Book.read(backup), replacing: Book())
  #expect(try db.load() == book)
}

@Test func atomicFailure() throws {
  var (book, p) = try fixture()
  let before = book
  p.lines.append(Item(name: "Missing", check: UUID()))
  #expect(throws: ListError.self) { try book.checkout(p) }
  #expect(book == before)
}
@Test func shareAndUnknown() throws {
  var book = Book()
  try book.save(
    Item(name: "Œufs", brand: "Private", store: "Private", note: "Private", check: UUID()))
  #expect(book.visible[0].summary == "Œufs")
  let p = Purchase(lines: book.visible)
  try book.checkout(p)
  #expect(book.visible.isEmpty)
}

@Test func cartScope() throws {
  var book = Book()
  try book.save(Item(name: "Milk", store: "A", check: UUID()))
  try book.save(Item(name: "Bread", store: "B", check: UUID()))
  try book.save(Item(name: "Coffee", check: UUID()))
  try book.save(Item(name: "Tea"))
  let sale = Purchase(store: "A", lines: book.cart(at: "A"))
  #expect(sale.lines.map(\.name) == ["Milk", "Coffee"])
  try book.checkout(sale)
  #expect(book.cart(at: "").map(\.name) == ["Bread"])
  #expect(book.visible.map(\.name) == ["Bread", "Tea"])
}

@Test func toolExecution() throws {
  var b = Book()
  try ListPlan(base: b, edits: [.stock("一云", true)]).apply(to: &b)
  #expect(b.visible.isEmpty)
  #expect(b.suggestedNames == ["一云"])
  let changes = ListPlan(
    base: b,
    edits: [
      .add(Item(name: "ECO番茄", quantity: "5", unit: "kg")),
      .add(Item(name: "一云", quantity: "2", unit: "瓶")),
    ])
  try changes.apply(to: &b)
  #expect(b.visible.map(\.summary) == ["ECO番茄 5 kg", "一云 2 瓶"])
  #expect(throws: ListError.self) { try changes.apply(to: &b) }
  try ListPlan(base: b, edits: [.stock("一云", true)]).apply(to: &b, scope: .inventory)
  #expect(b.visible.count == 2)
  #expect(try Book.read(b.export()) == b)
}

@Test func toolValidation() throws {
  var (book, _) = try fixture()
  let before = book
  let id = book.items[0].id
  for unsafe in [
    ListEdit.remove(UUID()), .quantity(id, "-9", "L"), .add(Item(name: "")),
    .add(Item(name: "A", quantity: "1e3")),
  ] {
    let plan = ListPlan(base: before, edits: [.stock("water", true), unsafe])
    #expect(throws: ListError.self) { try plan.apply(to: &book) }
    #expect(book == before)
  }
  let remove = ListPlan(base: book, edits: [.remove(id)])
  #expect(throws: ListError.self) { try remove.apply(to: &book, scope: .add) }
  #expect(throws: ListError.self) { try remove.apply(to: &book, scope: .inventory) }
  try ListPlan(base: book, edits: [.quantity(id, "3", "L")]).apply(to: &book)
  #expect(throws: ListError.self) { try remove.apply(to: &book) }
  #expect(book.visible[0].quantity == "3")
  try ListPlan(base: book, edits: [.check(id, false)]).apply(to: &book)
  #expect(book.visible[0].check == nil)
  try ListPlan(base: book, edits: [.remove(id)]).apply(to: &book)
  #expect(book.visible.isEmpty)
}
