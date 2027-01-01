import CryptoKit
import Foundation

struct ArchiveContents: Equatable, Sendable {
  var book: Book
  var assets: [String: Data]

  // Stage all incoming files under fresh names before committing the replacement Book.
  // Old Book files can never be overwritten, and legacy metadata-only backups cannot leave broken references.
  func preparedForRestore(makeName: (String) -> String) throws -> ArchiveContents {
    try book.validate()
    var result = book
    var staged: [String: Data] = [:]
    let references = Set(book.receiptList.map(\.assetName).filter { !$0.isEmpty })
    guard Set(assets.keys).isSubset(of: references) else { throw ListError.corrupt }
    let names = references.sorted()
    guard assets.count <= BackupArchive.maxAssets else { throw ListError.corrupt }
    for old in names {
      let matching = result.receiptList.indices.filter { result.receiptList[$0].assetName == old }
      if let data = assets[old] {
        guard !data.isEmpty, data.count <= BackupArchive.perAssetLimit,
          matching.allSatisfy({ index in
            let receipt = result.receiptList[index]
            return (receipt.assetByteCount == 0 || receipt.assetByteCount == data.count)
              && (receipt.assetSHA256.isEmpty || receipt.assetSHA256 == data.sha256Hex)
          }) else { throw ListError.corrupt }
        let ext = old.hasSuffix(".pdf") ? "pdf" : "jpg"
        let fresh = makeName(ext)
        guard SafeAssetName.valid(fresh), fresh.hasSuffix("." + ext),
          !references.contains(fresh), staged[fresh] == nil else { throw ListError.invalid }
        staged[fresh] = data
        for index in matching {
          result.receipts?[index].assetName = fresh
          result.receipts?[index].assetKind = ext
          result.receipts?[index].assetSHA256 = data.sha256Hex
          result.receipts?[index].assetByteCount = data.count
        }
      } else {
        for index in matching {
          result.receipts?[index].assetName = ""
          result.receipts?[index].assetKind = ""
          result.receipts?[index].assetByteCount = 0
        }
      }
    }
    try result.validate()
    return ArchiveContents(book: result, assets: staged)
  }

  // Caller must supply fresh names from preparedForRestore. Stage callbacks must be atomic.
  // Roll back only staged new files if a file write or the database replacement fails.
  func installSafely(stage: (String, Data) throws -> Void, commit: (Book) throws -> Void,
    discard: (String) -> Void) throws {
    var stagedNames: [String] = []
    do {
      for name in assets.keys.sorted() {
        guard let data = assets[name] else { throw ListError.corrupt }
        try stage(name, data)
        stagedNames.append(name)
      }
      try commit(book)
    } catch {
      for name in stagedNames { discard(name) }
      throw error
    }
  }
}

enum BackupArchive {
  static let magic = Data("SLBK2001".utf8) // 8 bytes
  static let maxAssets = 200
  static let perAssetLimit = 40 * 1024 * 1024
  static let maxBytes = 96 * 1024 * 1024

  private struct Entry: Codable {
    var name: String
    var size: Int
    var sha256: String
  }

  private struct Manifest: Codable {
    var format: Int
    var book: Book
    var entries: [Entry]
  }

  // Returns the encoded archive plus the asset names intentionally omitted (missing locally,
  // disabled by policy, or failing integrity checks). References are stripped on archived copies.
  static func encode(book: Book, includeAssets: Bool = true, loadAsset: (String) -> Data?) throws
    -> (data: Data, omitted: [String])
  {
    try book.validate()
    var cleanBook = book
    var blobs: [String: Data] = [:]
    var entries: [Entry] = []
    var omitted: [String] = []
    var totalAssetBytes = 0

    let referencedNames = Array(Set(book.receiptList.map(\.assetName).filter { !$0.isEmpty })).sorted()
    for name in referencedNames {
      guard SafeAssetName.valid(name) else { throw ListError.corrupt }
      let matching = book.receiptList.filter { $0.assetName == name }
      let data = includeAssets && matching.contains(where: \.keepAsset) ? loadAsset(name) : nil
      if let data, !data.isEmpty, data.count <= perAssetLimit {
        let digest = data.sha256Hex
        let sizeOK = matching.allSatisfy { $0.assetByteCount == 0 || $0.assetByteCount == data.count }
        let hashOK = matching.allSatisfy { $0.assetSHA256.isEmpty || $0.assetSHA256 == digest }
        if sizeOK && hashOK {
          totalAssetBytes += data.count
          guard totalAssetBytes <= maxBytes else { throw ListError.invalid }
          blobs[name] = data
          guard entries.count < maxAssets else { throw ListError.invalid }
          entries.append(Entry(name: name, size: data.count, sha256: digest))
          continue
        }
      }
      for i in cleanBook.receiptList.indices where cleanBook.receiptList[i].assetName == name {
        cleanBook.receipts?[i].assetName = ""
        cleanBook.receipts?[i].assetByteCount = 0
        cleanBook.receipts?[i].assetKind = ""
      }
      omitted.append(name)
    }

    try cleanBook.validate()
    let manifest = Manifest(format: 2, book: cleanBook, entries: entries)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let manifestData = try encoder.encode(manifest)
    guard manifestData.count <= Book.limit else { throw ListError.invalid }

    var out = Data()
    out.reserveCapacity(16 + manifestData.count + totalAssetBytes + 32)
    out.append(magic)
    appendUInt32(UInt32(manifestData.count), to: &out)
    appendUInt32(UInt32(entries.count), to: &out)
    out.append(manifestData)
    for entry in entries { out.append(blobs[entry.name]!) }
    guard out.count + 32 <= maxBytes else { throw ListError.invalid }
    out.append(Data(SHA256.hash(data: out)))
    return (out, omitted.sorted())
  }

  static func decode(_ data: Data) throws -> ArchiveContents {
    guard data.count >= 16 + 32 + 2, data.count <= maxBytes else { throw ListError.corrupt }
    guard data.prefix(magic.count) == magic else { throw ListError.corrupt }

    let body = data.dropLast(32)
    guard Data(SHA256.hash(data: body)) == data.suffix(32) else { throw ListError.corrupt }

    let manifestLength = readUInt32(data, at: 8)
    let assetCount = Int(readUInt32(data, at: 12))
    guard manifestLength > 0, Int(manifestLength) <= Book.limit, assetCount <= maxAssets else {
      throw ListError.corrupt
    }
    let manifestStart = 16
    let manifestEnd = manifestStart + Int(manifestLength)
    let payloadEnd = data.count - 32
    guard manifestEnd <= payloadEnd else { throw ListError.corrupt }

    let manifestData = data.subdata(in: manifestStart..<manifestEnd)
    let manifest: Manifest
    do { manifest = try JSONDecoder().decode(Manifest.self, from: manifestData) }
    catch { throw ListError.corrupt }
    guard manifest.format == 2, manifest.entries.count == assetCount else { throw ListError.corrupt }
    try manifest.book.validate()

    let names = manifest.entries.map(\.name)
    guard Set(names).count == names.count, names.allSatisfy(SafeAssetName.valid) else {
      throw ListError.corrupt
    }

    let referenced = manifest.book.receiptList.filter { !$0.assetName.isEmpty }
    guard Set(referenced.map(\.assetName)) == Set(names) else { throw ListError.corrupt }

    var cursor = manifestEnd
    var assets: [String: Data] = [:]
    for entry in manifest.entries {
      guard entry.size > 0, entry.size <= perAssetLimit,
        entry.sha256.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil,
        cursor + entry.size <= payloadEnd
      else { throw ListError.corrupt }
      let slice = data.subdata(in: cursor..<(cursor + entry.size))
      cursor += entry.size
      guard slice.sha256Hex == entry.sha256 else { throw ListError.corrupt }
      if let r = referenced.first(where: { $0.assetName == entry.name }) {
        if r.assetByteCount > 0, r.assetByteCount != slice.count { throw ListError.corrupt }
        if !r.assetSHA256.isEmpty, r.assetSHA256 != entry.sha256 { throw ListError.corrupt }
      }
      assets[entry.name] = slice
    }
    // Exact byte accounting: rejects trailing smuggled data and truncated payloads.
    guard cursor == payloadEnd else { throw ListError.corrupt }
    return ArchiveContents(book: manifest.book, assets: assets)
  }

  static func isArchive(_ data: Data) -> Bool { data.prefix(magic.count) == magic }

  private static func appendUInt32(_ value: UInt32, to data: inout Data) {
    var be = value.bigEndian
    data.append(Data(bytes: &be, count: 4))
  }

  private static func readUInt32(_ data: Data, at offset: Int) -> UInt32 {
    var value: UInt32 = 0
    for i in 0..<4 {
      value = (value << 8) | UInt32(data[offset + i])
    }
    return value
  }
}
