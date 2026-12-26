import Testing
@testable import ShopCore

@Test func longDictation() {
  var t = Transcript()
  #expect(t.update("ECO 番茄", start: 0, end: 1) == "ECO 番茄")
  #expect(t.update("ECO 番茄五公斤", start: 0, end: 2) == "ECO 番茄五公斤")
  #expect(t.update("再加", start: 3, end: 4) == "ECO 番茄五公斤 再加")
  #expect(t.update("再加两瓶依云", start: 3, end: 5) == "ECO 番茄五公斤 再加两瓶依云")
  #expect(t.update("牛奶", start: 5, end: 6).hasSuffix("依云 牛奶"))
  #expect(t.update("牛奶", start: 6, end: 7).hasSuffix("牛奶 牛奶"))
  #expect(t.update("ECO 番茄五公斤，再加两瓶依云", start: 0, end: 5) == "ECO 番茄五公斤，再加两瓶依云 牛奶 牛奶")
}

@Test func dictationCorrections() {
  var t = Transcript()
  _ = t.update("milk", start: 0, end: 1)
  _ = t.update("apples", start: 1, end: 2)
  #expect(t.update("milk", start: 0, end: 1) == "milk apples")
  #expect(t.update("", start: 1, end: 2) == "milk")
  for i in 1...60 {
    _ = t.update(String(i), start: Double(i), end: Double(i + 1))
  }
  #expect(t.value == "milk " + (1...60).map(String.init).joined(separator: " "))
}
