import Foundation

struct OCRBox: Codable, Equatable, Sendable {
  var x: Double
  var y: Double // top-left origin, normalized 0...1
  var width: Double
  var height: Double
  var midY: Double { y + height / 2 }
}

struct OCRLineInput: Codable, Equatable, Sendable {
  var text: String
  var confidence: Double = 1
  var box: OCRBox? = nil
  var page: Int = 0
  var index: Int = 0
}

struct OCRPageInput: Codable, Equatable, Sendable {
  var pageIndex: Int = 0
  var lines: [OCRLineInput] = []
  var isTextLayer: Bool = true
}

struct OCRDocumentInput: Codable, Equatable, Sendable {
  var pages: [OCRPageInput] = []
}

enum ReceiptLineKind: String, Codable, CaseIterable, Sendable {
  case product, discount, tax, deposit, shipping, refund
  case subtotal, total, payment, change, loyalty, other
}

enum ReceiptStatus: String, Codable, Sendable {
  case draft, confirmed
}

enum ReceiptImportMode: String, Codable, Sendable {
  case current, history
}

struct ReceiptImportSelection: Equatable, Sendable {
  var mode: ReceiptImportMode
  var mergeImages: Bool

  static func resolve(count: Int, requestedMode: ReceiptImportMode,
    modeExplicitlyChosen: Bool, mergeImages: Bool) -> Self {
    let batch = count > 1
    let chosenMode = batch && !modeExplicitlyChosen && !mergeImages ? .history : requestedMode
    return Self(mode: chosenMode, mergeImages: batch && mergeImages)
  }
}

enum ReceiptSourceKind: String, Codable, Sendable {
  case pdf, scan, photo, image, text, manual
}

struct ReceiptLine: Codable, Identifiable, Equatable, Sendable {
  var id = UUID()
  var page = 0
  var sourceIndex = 0
  var rawText: String = ""
  var kind: ReceiptLineKind = .product
  var name: String = ""
  var canonicalName: String = ""
  var category: String = ""
  var quantity: String = ""
  var unit: String = ""
  var packageAmount: String = ""
  var packageUnit: String = ""
  var unitPriceText: String = ""
  var amountMinor: Int64? = nil
  var confidence: Double = 1
  var include: Bool = true
  var discountLinkedToPrevious: Bool = false
  var taxIncluded: Bool = false
  var couponDetail: Bool = false
  var productKey: String = ""
  var userEdited: Bool = false
  var crossChecked: Bool = true

  var displayName: String { canonicalName.clean.isEmpty ? name : canonicalName }
  var netAmountMinor: Int64? { amountMinor }

  var valid: Bool {
    rawText.count <= 2_000 && name.count <= 256 && canonicalName.count <= 256
      && category.count <= 256 && unit.count <= 64 && packageUnit.count <= 64
      && unitPriceText.count <= 32 && productKey.count <= 128
      && (amountMinor == nil || (amountMinor! >= 0 && amountMinor! <= 1_000_000_000_000))
      && confidence.isFinite && confidence >= 0 && confidence <= 1
      && (quantity.isEmpty || quantity.amount != nil)
      && (packageAmount.isEmpty || packageAmount.amount != nil)
      && (page >= 0 && page < 1_000)
      && ![name, canonicalName, category, unit, packageUnit].contains {
        $0.contains(where: \.isNewline)
      }
  }
}

struct ReceiptRecord: Codable, Identifiable, Equatable, Sendable {
  var id = UUID()
  var status: ReceiptStatus = .draft
  var mode: ReceiptImportMode = .current
  var sourceKind: ReceiptSourceKind = .pdf
  var parserVersion: String = ReceiptParser.version
  var createdAt: Date = Date()
  var store: String = ""
  var reference: String = ""
  var purchasedAt: Date? = nil
  var zone: String = TimeZone.current.identifier
  var datePrecision: String = "unknown"
  var currency: String = ""
  var declaredTotalMinor: Int64? = nil
  var declaredItemCount: Int? = nil
  var assetName: String = ""
  var assetKind: String = ""
  var assetSHA256: String = ""
  var assetByteCount: Int = 0
  var keepAsset: Bool = true
  var rawText: String = ""
  var contentHash: String = ""
  // Original input identity; optional so older saved snapshots continue to decode.
  var sourceContentHash: String? = nil
  var semanticFingerprint: String = ""
  var purchaseID: UUID? = nil
  var lines: [ReceiptLine] = []
  var aiAssisted: Bool = false
  var confirmedAt: Date? = nil

  var normalizedReference: String {
    let alnum = reference.uppercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
    let s = String(String.UnicodeScalarView(alnum))
    let hasLetter = alnum.contains { CharacterSet.letters.contains($0) }
    return hasLetter && s.count >= 6 ? s : ""
  }

  var validStructure: Bool {
    store.count <= 256 && reference.count <= 256 && zone.count <= 64 && parserVersion.count <= 64
      && rawText.count <= 500_000 && currency.count <= 3
      && (currency.isEmpty || Money.validCurrency(currency))
      && (declaredTotalMinor == nil || (declaredTotalMinor! >= 0 && declaredTotalMinor! <= 1_000_000_000_000))
      && (declaredItemCount == nil || (declaredItemCount! >= 0 && declaredItemCount! <= 100_000))
      && assetByteCount >= 0 && assetByteCount <= 100 * 1024 * 1024
      && (assetName.isEmpty || SafeAssetName.valid(assetName))
      && (assetName.isEmpty || assetKind == "pdf" || assetKind == "jpg")
      && (assetSHA256.isEmpty || assetSHA256.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil)
      && (contentHash.isEmpty || contentHash.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil)
      && (sourceContentHash.map { $0.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil } ?? true)
      && (semanticFingerprint.isEmpty
        || semanticFingerprint.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil)
      && (purchasedAt.map { abs($0.timeIntervalSince1970) < 1e11 } ?? true)
      && lines.count <= 10_000 && lines.allSatisfy(\.valid)
      && Set(lines.map(\.id)).count == lines.count
  }
}

enum DuplicateKind: String, Equatable, Sendable {
  case none, exact, reference, semantic
}

struct DuplicateStatus: Equatable, Sendable {
  var kind: DuplicateKind = .none
  var receiptIDs: [UUID] = []
  var purchaseIDs: [UUID] = []
  var isHard: Bool { kind == .exact || kind == .reference }
}

struct Reconciliation: Equatable, Sendable {
  var productCount = 0
  var productGrossMinor: Int64 = 0
  var discountMinor: Int64 = 0
  var chargesMinor: Int64 = 0
  var refundMinor: Int64 = 0
  var expectedTotalMinor: Int64 = 0
  var declaredTotalMinor: Int64? = nil
  var paymentTotalMinor: Int64? = nil
  var subtotalDeclaredMinor: Int64? = nil
  var differenceMinor: Int64? = nil
  var discountByLineID: [UUID: Int64] = [:]
  var netByLineID: [UUID: Int64] = [:]
  var duplicateDiscountIDs: Set<UUID> = []
  var blockers: [String] = []
  var warnings: [String] = []
  var autoPostBlockers: [String] = []

  var canConfirm: Bool { blockers.isEmpty }
  var autoPostEligible: Bool { autoPostBlockers.isEmpty }
}

struct ReceiptReview: Equatable, Sendable {
  var reconciliation: Reconciliation
  var duplicate: DuplicateStatus
  var supplementCandidates: [UUID]
  var allocations: [UUID: Decimal] // shopping item id -> quantity to deduct in item's unit
  var lineToItem: [UUID: UUID] // receipt line id -> shopping item id

  var canConfirm: Bool { reconciliation.canConfirm }
  var autoPostEligible: Bool {
    reconciliation.autoPostEligible && duplicate.kind == .none
  }
}

enum ReceiptPrivacy {
  // Masks payment identifiers, phone numbers, emails and URLs while preserving prices.
  static func redact(_ text: String) -> String {
    var s = text
    s = s.replacingOccurrences(of: #"(?i)https?://\S+|www\.\S+"#, with: "[URL]", options: .regularExpression)
    s = s.replacingOccurrences(
      of: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#, with: "[EMAIL]",
      options: .regularExpression)
    s = s.replacingOccurrences(
      of: #"\b[A-Z]{2}\d{2}[A-Z0-9]{8,30}\b"#, with: "[IBAN]", options: .regularExpression)
    s = s.replacingOccurrences(of: #"X{3,}[0-9A-Z]{2,}"#, with: "[CARD]", options: .regularExpression)
    s = s.replacingOccurrences(of: #"\b[A-F0-9]{16,}\b"#, with: "[HEX]", options: .regularExpression)
    s = s.replacingOccurrences(
      of: #"\b(?:\d[ .-]?){7,}\b"#, with: "[NUMBER]", options: .regularExpression)
    s = s.replacingOccurrences(of: #"(?i)\b(TEL|No AUTO)\b[^\n]{0,30}"#, with: "$1 [REDACTED]", options: .regularExpression)
    return s
  }
}

enum ReceiptEngine {
  static let moneyPerLineCap: Int64 = 1_000_000_000_000

  static func localDay(_ date: Date, zone: String) -> String {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: zone) ?? TimeZone(identifier: "UTC")!
    let c = cal.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
  }

  static func fingerprint(_ r: ReceiptRecord) -> String {
    guard let day = r.purchasedAt.map({ localDay($0, zone: r.zone) }), let total = r.declaredTotalMinor,
      Money.validCurrency(r.currency)
    else { return "" }
    let items = r.lines.filter { $0.include && $0.kind == .product }.map { line -> String in
      let id = line.productKey.isEmpty ? "raw:" + ProductMemory.normalize(line.name) : line.productKey
      return id + "@" + (line.amountMinor.map(String.init) ?? "?")
    }.sorted()
    let body = [
      ProductMemory.storeKey(r.store), day, r.currency, String(total), items.joined(separator: "|"),
    ].joined(separator: "#")
    return body.sha256Hex
  }

  // A fixed-width, ordered list of source digests makes regenerated PDFs independent of PDF metadata.
  static func sourceHash(for inputs: [Data]) -> String {
    guard !inputs.isEmpty else { return "" }
    if inputs.count == 1 { return inputs[0].sha256Hex }
    return ("ShopList.multipage.v1:" + inputs.map(\.sha256Hex).joined(separator: ":")).sha256Hex
  }

  static func exactImportMatch(contentHash: String, sourceHash: String?, in book: Book,
    excluding id: UUID? = nil, confirmedOnly: Bool = false) -> ReceiptRecord? {
    let hashes = Set([contentHash, sourceHash ?? ""].filter { !$0.isEmpty })
    guard !hashes.isEmpty else { return nil }
    let matches = book.receiptList.filter { record in
      record.id != id && (!confirmedOnly || record.status == .confirmed)
        && (!hashes.isDisjoint(with: [record.contentHash, record.sourceContentHash ?? ""]))
    }
    return matches.first(where: { $0.status == .confirmed }) ?? matches.first
  }

  static func duplicates(of r: ReceiptRecord, in book: Book) -> DuplicateStatus {
    let confirmed = (book.receipts ?? []).filter {
      $0.status == .confirmed && $0.id != r.id
    }
    if let match = exactImportMatch(contentHash: r.contentHash, sourceHash: r.sourceContentHash,
      in: book, excluding: r.id, confirmedOnly: true) {
      return DuplicateStatus(
        kind: .exact, receiptIDs: [match.id], purchaseIDs: match.purchaseID.map { [$0] } ?? [])
    }
    let ref = r.normalizedReference
    if !ref.isEmpty {
      let storeKey = ProductMemory.storeKey(r.store)
      if let match = confirmed.first(where: {
        $0.normalizedReference == ref && ProductMemory.storeKey($0.store) == storeKey
      }) {
        return DuplicateStatus(
          kind: .reference, receiptIDs: [match.id], purchaseIDs: match.purchaseID.map { [$0] } ?? [])
      }
    }
    let fp = fingerprint(r)
    if !fp.isEmpty {
      let matches = confirmed.filter { ($0.semanticFingerprint.isEmpty ? fingerprint($0) : $0.semanticFingerprint) == fp }
      if !matches.isEmpty {
        return DuplicateStatus(
          kind: .semantic, receiptIDs: matches.map(\.id),
          purchaseIDs: matches.compactMap(\.purchaseID))
      }
    }
    return DuplicateStatus()
  }

  static func supplementCandidates(for r: ReceiptRecord, in book: Book) -> [UUID] {
    let targetDay = r.purchasedAt.map { localDay($0, zone: r.zone) }
    let storeKey = ProductMemory.storeKey(r.store)
    return book.history.filter { p in
      guard !p.voided, p.source != "order" else { return false }
      if let existingReceipt = p.receiptID, existingReceipt != r.id { return false }
      let pStore = ProductMemory.storeKey(p.store)
      if !storeKey.isEmpty && !pStore.isEmpty && storeKey != pStore { return false }
      if let targetDay {
        return localDay(p.date, zone: p.zone) == targetDay
      }
      return abs(p.date.timeIntervalSince(r.createdAt)) <= 48 * 3600
    }.sorted { $0.date > $1.date }.map(\.id)
  }

  private static func productIdentity(
    _ item: Item, receiptStore: String, aliases: [ProductAlias]
  ) -> String {
    ProductMemory.resolve(
      rawName: item.name, store: item.store.isEmpty ? receiptStore : item.store, aliases: aliases
    ).productKey
  }

  private static func lineIdentityMatches(
    _ line: ReceiptLine, item: Item, resolvedItemKey: String
  ) -> Bool {
    guard !line.productKey.isEmpty else {
      return line.userEdited
        && ProductMemory.normalize(line.displayName) == ProductMemory.normalize(item.name)
    }
    if !resolvedItemKey.isEmpty { return resolvedItemKey == line.productKey }
    return ProductMemory.normalize(item.name) == ProductMemory.normalize(line.name)
  }

  // Converts an explicit line quantity into the list item's unit, if deterministically possible.
  static func quantityInItemUnit(_ line: ReceiptLine, itemUnit: String) -> Decimal? {
    guard let measure = UnitConvert.lineMeasure(
      quantity: line.quantity, unit: line.unit,
      packageAmount: line.packageAmount, packageUnit: line.packageUnit)
    else { return nil }
    let targetUnit = itemUnit
    guard let info = UnitConvert.info(measure.1), UnitConvert.info(targetUnit) != nil else {
      // Both unitless piece quantities.
      return targetUnit.isEmpty && measure.1.isEmpty ? measure.0 : nil
    }
    _ = info
    return UnitConvert.convert(measure.0, from: measure.1, to: targetUnit)
  }

  static func listAllocations(for r: ReceiptRecord, in book: Book) -> (allocations: [UUID: Decimal], lineToItem: [UUID: UUID]) {
    guard r.mode == .current else { return ([:], [:]) }
    let aliases = book.aliases ?? []
    let visibleIDs = Set(book.visible.map(\.id))
    let openItems = book.items.filter { visibleIDs.contains($0.id) }
    var itemKeys: [UUID: String] = [:]
    for item in openItems {
      itemKeys[item.id] = productIdentity(item, receiptStore: r.store, aliases: aliases)
    }
    var allocations: [UUID: Decimal] = [:]
    var lineToItem: [UUID: UUID] = [:]
    let products = r.lines.filter { $0.include && $0.kind == .product }
    for line in products {
      let preferred = openItems.filter { item in
        item.store.isEmpty || r.store.isEmpty || item.store.key == r.store.key
      }
      let pool = preferred.isEmpty ? openItems.filter { item in
        item.store.isEmpty
      } : preferred
      var matched: [(item: Item, amount: Decimal)] = []
      for item in pool {
        guard lineIdentityMatches(line, item: item, resolvedItemKey: itemKeys[item.id] ?? ""),
          let amount = quantityInItemUnit(line, itemUnit: item.unit), amount > 0
        else { continue }
        matched.append((item, amount))
      }
      if matched.isEmpty {
        // Items belonging to another explicit store are never auto-deducted.
        continue
      }
      let distinctIDs = Set(matched.map(\.item.id))
      if distinctIDs.count != 1 { continue }
      guard matched.count == 1, let first = matched.first else { continue }
      allocations[first.item.id, default: 0] += first.amount
      lineToItem[line.id] = first.item.id
    }
    return (allocations, lineToItem)
  }

  static func reconcile(_ r: ReceiptRecord, aliases: [ProductAlias] = []) -> Reconciliation {
    var result = Reconciliation()
    var blockers = Set<String>()
    var warnings = Set<String>()
    var autoExtra = Set<String>()

    if !Money.validCurrency(r.currency) { blockers.insert("currencyMissing") }
    if r.purchasedAt == nil || r.datePrecision == "unknown" { blockers.insert("dateMissing") }
    if r.store.clean.isEmpty { autoExtra.insert("storeMissing") }
    if r.declaredTotalMinor == nil {
      blockers.insert("totalMissing")
    } else {
      result.declaredTotalMinor = r.declaredTotalMinor
    }

    let included = r.lines.filter(\.include)
    let products = included.filter { $0.kind == .product }
    result.productCount = products.count
    if products.isEmpty { blockers.insert("noProducts") }

    var productIndexByID: [UUID: Int] = [:]
    for (i, line) in r.lines.enumerated() { productIndexByID[line.id] = i }

    for p in products {
      if p.displayName.clean.isEmpty { blockers.insert("productNameMissing") }
      guard let amount = p.amountMinor else {
        blockers.insert("unknownAmount")
        continue
      }
      result.productGrossMinor += amount
      result.netByLineID[p.id] = amount
      if p.confidence < 0.6 { autoExtra.insert("lowConfidence") }
      if !p.crossChecked {
        warnings.insert("unverifiedLineAmount")
        autoExtra.insert("unverifiedLineAmount")
      }
    }

    let discountLines = included.filter { $0.kind == .discount }
    for d in discountLines where d.amountMinor == nil {
      blockers.insert("unknownAmount")
    }
    var countedDetailAmounts: [Int64] = []
    var orderDiscount: Int64 = 0
    var totalDiscount = 0 as Int64
    let productLines = r.lines.filter { $0.include && $0.kind == .product }

    // 1. Inline discounts attached to the previous product line.
    for d in discountLines where d.discountLinkedToPrevious && !d.couponDetail {
      guard let amount = d.amountMinor, amount > 0, let globalIndex = productIndexByID[d.id] else {
        continue
      }
      var target: ReceiptLine?
      for prior in productLines.reversed() {
        if let pi = productIndexByID[prior.id], pi < globalIndex { target = prior; break }
      }
      if let target {
        result.discountByLineID[target.id, default: 0] += amount
        totalDiscount += amount
      } else {
        orderDiscount += amount
        warnings.insert("unlinkedDiscount")
      }
    }

    // 2. Detailed coupons under "BONS DE REDUCTION" or similar.
    var detailedCouponIDs = Set<UUID>()
    for d in discountLines where d.couponDetail && !d.discountLinkedToPrevious {
      guard let amount = d.amountMinor, amount > 0 else { continue }
      detailedCouponIDs.insert(d.id)
      let label = d.name.isEmpty ? d.rawText : d.name
      let match = ProductMemory.resolve(rawName: label, store: r.store, aliases: aliases)
      let targetName = ProductMemory.normalize(label)
      let candidates = productLines.filter { p in
        if !match.productKey.isEmpty, !p.productKey.isEmpty, p.productKey == match.productKey {
          return true
        }
        let pn = ProductMemory.normalize(p.name)
        return !targetName.isEmpty && targetName == pn
      }
      if let target = candidates.first {
        result.discountByLineID[target.id, default: 0] += amount
        totalDiscount += amount
        countedDetailAmounts.append(amount)
      } else {
        // Unattached coupon detail still represents a real order discount once.
        orderDiscount += amount
        countedDetailAmounts.append(amount)
      }
    }

    // 3. Summary discounts (Bon immediat etc.) that merely repeat counted coupon details.
    for d in discountLines where !d.discountLinkedToPrevious && !d.couponDetail {
      guard let amount = d.amountMinor, amount > 0 else { continue }
      if let exactIndex = countedDetailAmounts.firstIndex(of: amount) {
        countedDetailAmounts.remove(at: exactIndex)
        result.duplicateDiscountIDs.insert(d.id)
      } else if !countedDetailAmounts.isEmpty
        && countedDetailAmounts.reduce(0, +) == amount {
        countedDetailAmounts.removeAll()
        result.duplicateDiscountIDs.insert(d.id)
      } else {
        orderDiscount += amount
        totalDiscount += amount
      }
    }
    _ = detailedCouponIDs
    result.discountMinor = totalDiscount

    for line in included {
      switch line.kind {
      case .tax where !line.taxIncluded:
        if let amount = line.amountMinor { result.chargesMinor += amount } else { blockers.insert("unknownAmount") }
      case .deposit, .shipping:
        if let amount = line.amountMinor { result.chargesMinor += amount } else { blockers.insert("unknownAmount") }
      case .refund:
        if let amount = line.amountMinor { result.refundMinor += amount } else { blockers.insert("unknownAmount") }
      case .other where line.amountMinor != nil:
        blockers.insert("unclassifiedCharge")
      case .payment:
        result.paymentTotalMinor = (result.paymentTotalMinor ?? 0) + (line.amountMinor ?? 0)
      default:
        break
      }
    }

    for p in products {
      if let amount = result.netByLineID[p.id] {
        result.netByLineID[p.id] = max(0, amount - (result.discountByLineID[p.id] ?? 0))
      }
    }
    let expected = result.productGrossMinor - result.discountMinor + result.chargesMinor
      - result.refundMinor
    result.expectedTotalMinor = max(0, expected)
    if expected < 0 { blockers.insert("negativeTotal") }

    if let declared = result.declaredTotalMinor {
      result.differenceMinor = declared - expected
      if declared != expected { blockers.insert("totalMismatch") }
    }
    if let sub = included.first(where: { $0.kind == .subtotal })?.amountMinor {
      result.subtotalDeclaredMinor = sub
      if sub != result.productGrossMinor {
        warnings.insert("subtotalMismatch")
        autoExtra.insert("subtotalMismatch")
      }
    }
    if let declaredCount = r.declaredItemCount, declaredCount != result.productCount {
      warnings.insert("itemCountMismatch")
      autoExtra.insert("itemCountMismatch")
    }
    if let payment = result.paymentTotalMinor {
      let change = included.filter { $0.kind == .change }.compactMap(\.amountMinor).reduce(0, +)
      let netTender = payment - change
      if let declared = result.declaredTotalMinor, netTender != declared {
        warnings.insert("paymentMismatch")
        autoExtra.insert("paymentMismatch")
      }
    }

    result.blockers = blockers.sorted()
    result.warnings = warnings.sorted()
    var autoBlockers = Set(result.blockers + result.warnings)
    autoBlockers.formUnion(autoExtra)
    result.autoPostBlockers = autoBlockers.sorted()
    return result
  }

  static func review(_ r: ReceiptRecord, in book: Book) -> ReceiptReview {
    let duplicates = duplicates(of: r, in: book)
    let recon = reconcile(r, aliases: book.aliases ?? [])
    let (allocations, lineToItem) = listAllocations(for: r, in: book)
    return ReceiptReview(
      reconciliation: recon, duplicate: duplicates,
      supplementCandidates: supplementCandidates(for: r, in: book),
      allocations: allocations, lineToItem: lineToItem)
  }

  static func spendSummary(
    for book: Book, inMonthOf date: Date, timeZone: TimeZone = .current
  ) -> SpendSummary {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = timeZone
    let target = cal.dateComponents([.year, .month], from: date)
    var buckets: [String: (net: Int64, gross: Int64, refunds: Int64, known: Int, missing: Int)] = [:]
    var noCurrency = 0
    var missingTotal = 0
    for p in book.history where !p.voided {
      let c = cal.dateComponents([.year, .month], from: p.date)
      guard c.year == target.year, c.month == target.month else { continue }
      guard let currency = p.currency, Money.validCurrency(currency) else {
        noCurrency += 1
        continue
      }
      var b = buckets[currency] ?? (0, 0, 0, 0, 0)
      if let total = p.totalMinor {
        b.gross += total
        b.refunds += min(p.refundMinor ?? 0, total)
        b.net += total - min(p.refundMinor ?? 0, total)
        b.known += 1
      } else {
        b.missing += 1
        missingTotal += 1
      }
      buckets[currency] = b
    }
    let currencies = buckets.keys.sorted().map { code -> CurrencySpend in
      let b = buckets[code]!
      return CurrencySpend(
        currency: code, netMinor: b.net, grossMinor: b.gross, refundMinor: b.refunds,
        knownCount: b.known, missingCount: b.missing)
    }
    return SpendSummary(
      currencies: currencies, purchasesWithoutCurrency: noCurrency,
      purchasesWithUnknownTotal: missingTotal)
  }
}

struct CurrencySpend: Equatable, Sendable {
  var currency: String
  var netMinor: Int64
  var grossMinor: Int64
  var refundMinor: Int64
  var knownCount: Int
  var missingCount: Int
}

struct SpendSummary: Equatable, Sendable {
  var currencies: [CurrencySpend]
  var purchasesWithoutCurrency: Int
  var purchasesWithUnknownTotal: Int
}
