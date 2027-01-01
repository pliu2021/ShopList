import Foundation

@MainActor extension Model {
  var conceptLabels: [String: String] {
    Dictionary(uniqueKeysWithValues: ProductMemory.concepts.map { ($0.key, L("concept." + $0.key)) })
  }

  var keepReceiptOriginals: Bool {
    UserDefaults.standard.object(forKey: "keepReceiptAssets") as? Bool ?? true
  }

  func saveReceiptDraft(_ record: ReceiptRecord) throws {
    try transact(remember: false) { book in
      try book.upsertReceiptDraft(record)
    }
  }

  @discardableResult
  func commitReceiptDraft(
    id: UUID, allowSemanticDuplicate: Bool = false, supplementPurchaseID: UUID? = nil
  ) throws -> UUID {
    let assetBefore = book.receipt(id)?.assetName ?? ""
    let keepOriginal = keepReceiptOriginals
    var resultPID: UUID?
    try transact { book in
      let pid = try book.confirmReceipt(
        id: id, allowSemanticDuplicate: allowSemanticDuplicate,
        supplementPurchaseID: supplementPurchaseID,
        categoryName: { $0.isEmpty ? "" : L($0) })
      resultPID = pid
      if !keepOriginal { try book.removeReceiptAssets(receiptID: id) }
    }
    if !keepOriginal, !assetBefore.isEmpty, !assetStillReferenced(assetBefore) {
      ReceiptAssetStore.delete(assetBefore)
    }
    return resultPID ?? id
  }

  func deleteDraftReceipt(id: UUID) throws {
    let asset = book.receipt(id)?.assetName ?? ""
    try transact(remember: false) { try $0.deleteReceiptDraft(id: id) }
    if !asset.isEmpty, !assetStillReferenced(asset) { ReceiptAssetStore.delete(asset) }
  }

  func deleteReceiptOriginal(receiptID: UUID) throws {
    let asset = book.receipt(receiptID)?.assetName ?? ""
    try transact { book in
      try book.removeReceiptAssets(receiptID: receiptID)
    }
    if !asset.isEmpty, !assetStillReferenced(asset) { ReceiptAssetStore.delete(asset) }
  }

  func clearReceiptRawText(receiptID: UUID) throws {
    try transact(remember: false) { try $0.clearReceiptRawText(receiptID: receiptID) }
  }

  private func assetStillReferenced(_ name: String) -> Bool {
    book.receiptList.contains { $0.assetName == name }
  }

  func removeProductAlias(id: UUID) throws {
    try transact(remember: false) { try $0.removeAlias(id: id) }
  }

  @discardableResult
  func applyOrder(_ input: OrderImportInput) throws -> UUID {
    var oid: UUID?
    try transact { book in oid = try book.applyOrderImport(input) }
    guard let oid else { throw ListError.invalid }
    return oid
  }

  @discardableResult
  func saveManualOrder(_ order: OnlineOrder) throws -> UUID {
    var oid: UUID?
    try transact { book in oid = try book.upsertOrder(order) }
    return oid ?? order.id
  }

  func removeOrderDraft(id: UUID) throws {
    try transact { try $0.deleteOrderDraft(id: id) }
  }

  func attachEvidenceToOrder(receiptID: UUID, orderID: UUID) throws {
    try transact(remember: false) { try $0.attachReceiptToOrder(receiptID: receiptID, orderID: orderID) }
  }

  // Stage incoming files with fresh IDs, commit the Book, then prune the old attachments.
  // A failed commit leaves the old Book and every old attachment intact.
  func restoreArchive(_ contents: ArchiveContents) throws {
    let prepared = try contents.preparedForRestore { ext in "\(UUID().uuidString).\(ext)" }
    try prepared.installSafely(stage: { name, data in
      guard let url = ReceiptAssetStore.url(for: name),
        !FileManager.default.fileExists(atPath: url.path) else { throw ListError.invalid }
      _ = try ReceiptAssetStore.save(data, name: name)
    }, commit: { replacement in
      try transact(remember: false) { book in book = replacement }
    }, discard: { name in ReceiptAssetStore.delete(name) })
    undo = nil
    UserDefaults.standard.removeObject(forKey: "filter")
    if !ReceiptAssetStore.pruneOrphans(referenced: Set(book.receiptList.map(\.assetName))) {
      failed = true
    }
  }

  func clearShoppingData() throws {
    try transact(remember: false) { $0 = Book() }
    undo = nil
    UserDefaults.standard.removeObject(forKey: "filter")
    if !ReceiptAssetStore.pruneOrphans(referenced: []) { failed = true }
  }

  func reparseAsset(receipt: ReceiptRecord, localOnly: Bool) async throws -> ReceiptParseOutcome {
    guard !receipt.assetName.isEmpty, let data = ReceiptAssetStore.load(receipt.assetName) else {
      throw ReceiptInputError.assetMissing
    }
    let bundle: PreparedReceiptBundle
    if receipt.assetKind == "pdf" {
      bundle = try await ReceiptMedia.preparePDF(data: data)
    } else {
      bundle = try await ReceiptMedia.prepareImages(datas: [data], mergedPages: false)[0]
    }
    return try await ReceiptModelRunner.parse(bundle: bundle, mode: receipt.mode, model: self,
      localOnly: localOnly, existing: receipt)
  }

}
