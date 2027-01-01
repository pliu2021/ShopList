import Foundation

extension Book {
  var receiptList: [ReceiptRecord] { receipts ?? [] }
  var aliasList: [ProductAlias] { aliases ?? [] }
  var orderList: [OnlineOrder] { orders ?? [] }

  func receipt(_ id: UUID) -> ReceiptRecord? { receiptList.first { $0.id == id } }

  func linkedReceipts(for purchase: Purchase) -> [ReceiptRecord] {
    let ids = Set((purchase.receiptID.map { [$0] } ?? []) + (purchase.evidenceIDs ?? []))
    return receiptList.filter { ids.contains($0.id) }
  }

  func validateExtensions() throws {
    let receiptIDs = receiptList.map(\.id)
    guard receiptList.count <= 50_000, Set(receiptIDs).count == receiptIDs.count else {
      throw ListError.corrupt
    }
    let historyIDs = Set(history.map(\.id))
    let purchasesByID = Dictionary(history.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    for r in receiptList {
      guard r.validStructure else { throw ListError.corrupt }
      switch r.status {
      case .confirmed:
        guard let pid = r.purchaseID, let p = purchasesByID[pid],
          r.confirmedAt != nil,
          p.receiptID == r.id || (p.evidenceIDs ?? []).contains(r.id)
        else { throw ListError.corrupt }
      case .draft:
        guard r.purchaseID == nil else { throw ListError.corrupt }
      }
    }

    let aliases = aliasList
    guard aliases.count <= 50_000, Set(aliases.map(\.id)).count == aliases.count,
      aliases.allSatisfy(\.valid)
    else { throw ListError.corrupt }

    let orders = orderList
    let orderIDs = orders.map(\.id)
    guard orders.count <= 50_000, Set(orderIDs).count == orderIDs.count else {
      throw ListError.corrupt
    }
    var orderKeys = Set<String>()
    for order in orders {
      guard order.valid else { throw ListError.corrupt }
      if !order.orderNumber.clean.isEmpty {
        let key = ProductMemory.normalize(order.platform) + "#" + order.orderNumber.clean.key
        guard orderKeys.insert(key).inserted else { throw ListError.corrupt }
      }
      if let pid = order.purchaseID, !historyIDs.contains(pid) { throw ListError.corrupt }
      guard order.evidenceReceiptIDs.allSatisfy({ receiptIDs.contains($0) }) else {
        throw ListError.corrupt
      }
    }
  }

  @discardableResult
  mutating func upsertReceiptDraft(_ draft: ReceiptRecord) throws -> UUID {
    guard draft.validStructure, draft.status == .draft, draft.purchaseID == nil,
      draft.lines.count <= 2_000
    else { throw ListError.invalid }
    var next = self
    var list = next.receiptList
    if let i = list.firstIndex(where: { $0.id == draft.id }) {
      guard list[i].status == .draft else { throw ListError.stale }
      list[i] = draft
    } else {
      guard list.count < 50_000 else { throw ListError.invalid }
      list.append(draft)
    }
    next.receipts = list
    try next.validate()
    self = next
    return draft.id
  }

  mutating func removeAlias(id: UUID) throws {
    var next = self
    guard (next.aliases ?? []).contains(where: { $0.id == id }) else { throw ListError.stale }
    next.aliases = (next.aliases ?? []).filter { $0.id != id }
    if next.aliases?.isEmpty == true { next.aliases = nil }
    try next.validate()
    self = next
  }

  mutating func deleteReceiptDraft(id: UUID) throws {
    var next = self
    guard let i = next.receiptList.firstIndex(where: { $0.id == id }) else { throw ListError.stale }
    guard next.receiptList[i].status == .draft else { throw ListError.reviewRequired }
    next.receipts?.remove(at: i)
    try next.validate()
    self = next
  }

  mutating func editReceiptDraft(_ draft: ReceiptRecord) throws {
    guard draft.status == .draft, draft.validStructure else { throw ListError.invalid }
    var next = self
    guard let i = next.receiptList.firstIndex(where: { $0.id == draft.id }),
      next.receiptList[i].status == .draft
    else { throw ListError.stale }
    next.receipts?[i] = draft
    try next.validate()
    self = next
  }

  mutating func clearReceiptRawText(receiptID: UUID) throws {
    var next = self
    guard let i = next.receiptList.firstIndex(where: { $0.id == receiptID }) else {
      throw ListError.stale
    }
    next.receipts?[i].rawText = ""
    try next.validate()
    self = next
  }

  mutating func removeReceiptAssets(receiptID: UUID, clearRawText: Bool = false) throws {
    var next = self
    guard let i = next.receiptList.firstIndex(where: { $0.id == receiptID }) else {
      throw ListError.stale
    }
    next.receipts?[i].assetName = ""
    next.receipts?[i].assetByteCount = 0
    next.receipts?[i].assetKind = ""
    if clearRawText { next.receipts?[i].rawText = "" }
    try next.validate()
    self = next
  }

  @discardableResult
  mutating func splitReceiptLine(
    receiptID: UUID, lineID: UUID, firstAmountMinor: Int64? = nil
  ) throws -> UUID {
    var next = self
    guard let ri = next.receiptList.firstIndex(where: {
      $0.id == receiptID && $0.status == .draft
    }), let li = next.receiptList[ri].lines.firstIndex(where: { $0.id == lineID })
    else { throw ListError.stale }

    var first = next.receiptList[ri].lines[li]
    var second = first
    second.id = UUID()
    second.userEdited = true
    first.userEdited = true
    if let firstAmountMinor {
      guard let total = first.amountMinor, firstAmountMinor >= 0, firstAmountMinor <= total
      else { throw ListError.invalid }
      first.amountMinor = firstAmountMinor
      second.amountMinor = total - firstAmountMinor
    } else {
      first.amountMinor = nil
      second.amountMinor = nil
    }
    next.receipts?[ri].lines[li] = first
    next.receipts?[ri].lines.insert(second, at: li + 1)
    try next.validate()
    self = next
    return second.id
  }

  mutating func mergeReceiptLineWithNext(receiptID: UUID, lineID: UUID) throws {
    var next = self
    guard let ri = next.receiptList.firstIndex(where: {
      $0.id == receiptID && $0.status == .draft
    }), let li = next.receiptList[ri].lines.firstIndex(where: { $0.id == lineID }),
      li + 1 < next.receiptList[ri].lines.count
    else { throw ListError.stale }

    var lines = next.receiptList[ri].lines
    var a = lines[li]
    let b = lines[li + 1]
    a.rawText = (a.rawText + " " + b.rawText).clean
    a.include = a.include || b.include
    a.userEdited = true
    if a.kind != b.kind { a.kind = .product }
    if let x = a.amountMinor, let y = b.amountMinor {
      a.amountMinor = x + y
    } else {
      a.amountMinor = a.amountMinor ?? b.amountMinor
    }
    if a.quantity.isEmpty { a.quantity = b.quantity }
    if a.unit.isEmpty { a.unit = b.unit }
    if a.packageAmount.isEmpty { a.packageAmount = b.packageAmount }
    if a.packageUnit.isEmpty { a.packageUnit = b.packageUnit }
    if a.name.isEmpty || b.amountMinor != nil && a.amountMinor == b.amountMinor {
      a.name = b.name.isEmpty ? a.name : b.name
    }
    if a.canonicalName.isEmpty { a.canonicalName = b.canonicalName }
    if a.productKey.isEmpty { a.productKey = b.productKey }
    a.confidence = min(a.confidence, b.confidence)
    lines[li] = a
    lines.remove(at: li + 1)
    next.receipts?[ri].lines = lines
    try next.validate()
    self = next
  }

  @discardableResult
  mutating func confirmReceipt(
    id: UUID, allowSemanticDuplicate: Bool = false, supplementPurchaseID: UUID? = nil,
    saveAliases: Bool = true, categoryName: (String) -> String = { $0 }
  ) throws -> UUID {
    var draft = self
    guard let ri = draft.receiptList.firstIndex(where: { $0.id == id }) else {
      throw ListError.stale
    }
    if draft.receiptList[ri].status == .confirmed, let existingPID = draft.receiptList[ri].purchaseID {
      return existingPID
    }

    let receiptBefore = draft.receiptList[ri]
    let review = ReceiptEngine.review(receiptBefore, in: draft)
    guard review.canConfirm else { throw ListError.reviewRequired }

    var receipt = receiptBefore

    // Exact file and trusted receipt-number duplicates are idempotent links to the original.
    if supplementPurchaseID == nil, review.duplicate.isHard {
      guard let existingPID = review.duplicate.purchaseIDs.first,
        draft.history.contains(where: { $0.id == existingPID })
      else { throw ListError.corrupt }
      receipt.status = .confirmed
      receipt.purchaseID = existingPID
      receipt.confirmedAt = Date()
      receipt.semanticFingerprint = ReceiptEngine.fingerprint(receipt)
      draft.receipts?[ri] = receipt
      if let pIdx = draft.history.firstIndex(where: { $0.id == existingPID }) {
        if draft.history[pIdx].receiptID != receipt.id {
          var ids = draft.history[pIdx].evidenceIDs ?? []
          if !ids.contains(receipt.id) { ids.append(receipt.id) }
          draft.history[pIdx].evidenceIDs = ids
        }
      }
      try draft.validate()
      self = draft
      return existingPID
    }

    if supplementPurchaseID == nil, review.duplicate.kind == .semantic,
      !allowSemanticDuplicate {
      throw ListError.duplicate
    }

    let recon = review.reconciliation
    var usedChecks = Set(draft.items.compactMap(\.check))
    for p in draft.history {
      for line in p.lines { if let c = line.check { usedChecks.insert(c) } }
    }
    func freshCheck() -> UUID {
      while true {
        let id = UUID()
        if usedChecks.insert(id).inserted { return id }
      }
    }
    var usedLineIDs = Set(draft.items.map(\.id))
    for p in draft.history { for line in p.lines { usedLineIDs.insert(line.id) } }
    var usedRevisions = Set(draft.items.map(\.revision))
    for p in draft.history { for line in p.lines { usedRevisions.insert(line.revision) } }

    func freshID() -> UUID {
      while true {
        let id = UUID()
        if usedLineIDs.insert(id).inserted { return id }
      }
    }

    func decimalText(_ value: Decimal) -> String {
      value.description.replacingOccurrences(of: ",", with: ".")
    }

    let products = receipt.lines.filter { $0.include && $0.kind == .product }

    if saveAliases {
      for line in products where line.userEdited && !line.displayName.clean.isEmpty {
        try ProductMemory.upsertAlias(
          in: &draft, rawName: line.name, canonicalName: line.displayName,
          productKey: line.productKey, category: line.category,
          storeScope: receipt.store)
      }
    }

    var resultPID: UUID

    if let supplementID = supplementPurchaseID {
      guard let pi = draft.history.firstIndex(where: { $0.id == supplementID && !$0.voided })
      else { throw ListError.stale }
      let original = draft.history[pi]
      let s1 = ProductMemory.storeKey(original.store), s2 = ProductMemory.storeKey(receipt.store)
      if !s1.isEmpty && !s2.isEmpty && s1 != s2 { throw ListError.reviewRequired }

      var lines = original.lines
      for l in lines { usedLineIDs.insert(l.id); usedRevisions.insert(l.revision) }
      var matchedExisting = Set<Int>()
      var handledReceiptLines = Set<UUID>()

      // Update matching original lines in place: keep IDs, revisions, and apply only the delta.
      for line in products {
        let candidates: [(Int, Int)] = lines.indices.compactMap { j in
          guard !matchedExisting.contains(j) else { return nil }
          let item = lines[j]
          let resolved = ProductMemory.resolve(
            rawName: item.name, store: original.store, aliases: draft.aliases ?? []).productKey
          guard lineIdentityMatchesForSupplement(line, item: item, resolvedKey: resolved) else {
            return nil
          }
          let exact = ProductMemory.normalize(item.name) == ProductMemory.normalize(line.name) ? 2 : 1
          return (j, exact)
        }
        let bestScore = candidates.map(\.1).max()
        let best = candidates.filter { $0.1 == bestScore }.map(\.0)
        guard best.count == 1, let j = best.first else { continue }

        if let amount = ReceiptEngine.quantityInItemUnit(line, itemUnit: lines[j].unit), amount > 0 {
          lines[j].quantity = decimalText(amount)
        } else if !line.quantity.isEmpty {
          // Same identity but incompatible unit: record separately below without mixing units.
          continue
        }
        matchedExisting.insert(j)
        handledReceiptLines.insert(line.id)
      }

      // Remaining receipt lines may allocate to still-open shopping items that were not
      // part of the original purchase (later manual edits under new revisions stay untouched).
      var remainderReceipt = receipt
      remainderReceipt.lines = receipt.lines.filter { !handledReceiptLines.contains($0.id) }
      let linkedItemIDs = Set(original.lines.map(\.id))
      let (rawAllocations, rawLineToItem) = ReceiptEngine.listAllocations(
        for: remainderReceipt, in: draft)
      let allocations = rawAllocations.filter { !linkedItemIDs.contains($0.key) }
      let lineToItem = rawLineToItem.filter { allocations[$0.value] != nil }
      var appendedLines: [Item] = []

      for itemID in allocations.keys.sorted(by: { $0.uuidString < $1.uuidString }) {
        guard let amount = allocations[itemID],
          let item = draft.items.first(where: { $0.id == itemID }) else { continue }
        var lineItem = item
        lineItem.quantity = decimalText(amount)
        lineItem.check = item.check ?? freshCheck()
        lines.append(lineItem)
        if let openIdx = draft.items.firstIndex(where: { $0.id == itemID }) {
          draft.items[openIdx].check = nil
        }
      }

      for line in products where !handledReceiptLines.contains(line.id)
        && lineToItem[line.id] == nil {
        let chosenID = usedLineIDs.contains(line.id) ? freshID() : line.id
        usedLineIDs.insert(chosenID)
        var item = Item(
          id: chosenID, name: line.displayName.clean,
          quantity: line.quantity.replacingOccurrences(of: ",", with: "."),
          unit: line.unit.clean, category: categoryName(line.category),
          brand: "", store: receipt.store, note: "")
        var rev = UUID()
        while usedRevisions.contains(rev) { rev = UUID() }
        usedRevisions.insert(rev)
        item.revision = rev
        item.check = freshCheck()
        appendedLines.append(item)
      }
      lines.append(contentsOf: appendedLines)
      guard !lines.isEmpty else { throw ListError.invalid }

      var updated = original
      updated.lines = lines
      if updated.store.isEmpty { updated.store = receipt.store }
      updated.currency = receipt.currency
      updated.totalMinor = recon.expectedTotalMinor
      updated.refundMinor = nil
      if updated.receiptID == nil || updated.receiptID == receipt.id {
        updated.receiptID = receipt.id
      } else {
        var ids = updated.evidenceIDs ?? []
        if !ids.contains(receipt.id) { ids.append(receipt.id) }
        updated.evidenceIDs = ids
      }
      if updated.source == nil { updated.source = "receipt" }
      draft.history[pi] = updated
      resultPID = original.id
    } else {
      let (allocations, lineToItem) = ReceiptEngine.listAllocations(for: receipt, in: draft)
      var built: [Item] = []
      var emittedItems = Set<UUID>()
      for line in receipt.lines where line.include {
        guard line.kind == .product else { continue }
        if let itemID = lineToItem[line.id], let amount = allocations[itemID] {
          guard !emittedItems.contains(itemID) else { continue }
          emittedItems.insert(itemID)
          guard let openIdx = draft.items.firstIndex(where: { $0.id == itemID }) else { continue }
          var item = draft.items[openIdx]
          item.quantity = decimalText(amount)
          item.check = item.check ?? freshCheck()
          built.append(item)
          draft.items[openIdx].check = nil
        } else {
          let chosenID = usedLineIDs.contains(line.id) ? freshID() : line.id
          usedLineIDs.insert(chosenID)
          var item = Item(
            id: chosenID, name: line.displayName.clean,
            quantity: line.quantity.replacingOccurrences(of: ",", with: "."),
            unit: line.unit.clean, category: categoryName(line.category))
          var rev = UUID()
          while usedRevisions.contains(rev) { rev = UUID() }
          usedRevisions.insert(rev)
          item.revision = rev
          item.check = freshCheck()
          built.append(item)
        }
      }
      guard !built.isEmpty else { throw ListError.invalid }
      let purchase = Purchase(
        date: receipt.purchasedAt!, zone: receipt.zone, store: receipt.store, lines: built,
        currency: receipt.currency, totalMinor: recon.expectedTotalMinor, receiptID: receipt.id,
        source: receipt.mode == .history ? "receiptHistory" : "receipt")
      draft.history.append(purchase)
      resultPID = purchase.id
    }

    receipt.status = .confirmed
    receipt.purchaseID = resultPID
    receipt.confirmedAt = Date()
    receipt.semanticFingerprint = ReceiptEngine.fingerprint(receipt)
    draft.receipts?[ri] = receipt
    try draft.validate()
    self = draft
    return resultPID
  }

  private func lineIdentityMatchesForSupplement(
    _ line: ReceiptLine, item: Item, resolvedKey: String
  ) -> Bool {
    if !line.productKey.isEmpty {
      if !resolvedKey.isEmpty { return line.productKey == resolvedKey }
      return ProductMemory.normalize(line.name) == ProductMemory.normalize(item.name)
    }
    return line.userEdited
      && ProductMemory.normalize(line.displayName) == ProductMemory.normalize(item.name)
  }

  // Re-links an unknown line to a product concept without changing spend or creating purchases.
  mutating func reidentifyReceiptLine(
    receiptID: UUID, lineID: UUID, canonicalName: String, productKey: String = "",
    saveAlias: Bool = true
  ) throws {
    let name = canonicalName.clean
    guard !name.isEmpty, name.count <= 256 else { throw ListError.invalid }
    var next = self
    guard let ri = next.receiptList.firstIndex(where: { $0.id == receiptID }),
      let li = next.receiptList[ri].lines.firstIndex(where: { $0.id == lineID }),
      next.receiptList[ri].lines[li].kind == .product
    else { throw ListError.stale }

    let key = ProductMemory.userProductKey(for: name, explicitKey: productKey)
    next.receipts?[ri].lines[li].canonicalName = name
    next.receipts?[ri].lines[li].productKey = key
    next.receipts?[ri].lines[li].userEdited = true

    if next.receiptList[ri].status == .confirmed, let pid = next.receiptList[ri].purchaseID,
      let pi = next.history.firstIndex(where: { $0.id == pid }) {
      // Non-allocated receipt lines use their own line.id in the Purchase.
      if let pl = next.history[pi].lines.firstIndex(where: { $0.id == lineID }) {
        next.history[pi].lines[pl].name = name
      }
      if saveAlias {
        try ProductMemory.upsertAlias(
          in: &next, rawName: next.receiptList[ri].lines[li].name, canonicalName: name,
          productKey: key, category: next.receiptList[ri].lines[li].category,
          storeScope: next.receiptList[ri].store)
      }
    } else if saveAlias {
      try ProductMemory.upsertAlias(
        in: &next, rawName: next.receiptList[ri].lines[li].name, canonicalName: name,
        productKey: key, category: next.receiptList[ri].lines[li].category,
        storeScope: next.receiptList[ri].store)
    }
    let updatedFingerprint = ReceiptEngine.fingerprint(next.receiptList[ri])
    next.receipts?[ri].semanticFingerprint = updatedFingerprint
    try next.validate()
    self = next
  }
}
