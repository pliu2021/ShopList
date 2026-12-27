#if SHOPLIST_SIMULATOR_TESTS && targetEnvironment(simulator)
import Foundation

// Only compiled for the synthetic CI simulator. No real data or model access.
@MainActor enum SimulatorSmoke {
  static func run() {
    let raw = ProcessInfo.processInfo.environment["SHOPLIST_SMOKE_ID"]
      ?? UserDefaults.standard.string(forKey: "ShopListSmokeID")
    guard let raw, let id = UUID(uuidString: raw) else { return }
    let marker = URL.cachesDirectory.appending(path: "smoke-" + id.uuidString + ".txt")
    let folder = FileManager.default.temporaryDirectory.appending(path: id.uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    try? FileManager.default.createDirectory(at: URL.cachesDirectory, withIntermediateDirectories: true)
    try? "START".write(to: marker, atomically: true, encoding: .utf8)
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let url = folder.appending(path: "smoke.store")
      let storage = try Storage(url: url)
      var book = try storage.load()
      let old = book
      let plan = try OfflineEntry.add("2 L milk; 6 eggs; 1 kg de riz", book: book)
      try plan.apply(to: &book, scope: .add)
      try storage.commit(book, replacing: old)
      let reopened = try Storage(url: url).load()
      guard reopened == book, reopened.visible.count == 3,
        try Book.read(book.export()) == book else { throw ListError.corrupt }
      try "PASS offline entry storage reopen backup".write(to: marker, atomically: true, encoding: .utf8)
    } catch {
      try? "FAIL smoke integration".write(to: marker, atomically: true, encoding: .utf8)
    }
  }
}
#endif
