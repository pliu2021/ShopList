import Foundation

enum ReceiptParser {
  static let version = "m3-rules-1"

  struct Row {
    let page: Int
    let index: Int
    let text: String
    let confidence: Double
  }

  private static func regex(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression? {
    try? NSRegularExpression(pattern: pattern, options: options)
  }

  private static func firstMatch(
    _ pattern: String, in text: String, options: NSRegularExpression.Options = []
  ) -> (NSTextCheckingResult, String)? {
    guard let re = regex(pattern, options) else { return nil }
    let ns = text as NSString
    guard let m = re.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else {
      return nil
    }
    return (m, text)
  }

  private static func group(_ m: NSTextCheckingResult, _ index: Int, _ text: String) -> String {
    guard index < m.numberOfRanges else { return "" }
    let r = m.range(at: index)
    guard r.location != NSNotFound else { return "" }
    return (text as NSString).substring(with: r)
  }

  private static func hasWord(_ word: String, in norm: String) -> Bool {
    let w = ProductMemory.normalize(word)
    guard !w.isEmpty else { return false }
    if w.contains(" ") { return (" " + norm + " ").contains(" " + w + " ") }
    return norm.split(separator: " ").contains { $0 == w }
  }

  static func reconstructRows(_ document: OCRDocumentInput) -> [Row] {
    var result: [Row] = []
    for page in document.pages.sorted(by: { $0.pageIndex < $1.pageIndex }) {
      let items = page.lines.enumerated().map { offset, line -> OCRLineInput in
        var copy = line
        copy.text = line.text.clean
        copy.index = offset
        return copy
      }.filter { !$0.text.isEmpty }

      struct Group {
        var items: [OCRLineInput]
        var meanY: Double
        var meanH: Double
      }
      var groups: [Group] = []

      if page.isTextLayer {
        // PDF text order is authoritative; only merge adjacent fragments sharing a baseline.
        for item in items {
          if let box = item.box, var last = groups.last, let anchor = last.items.first?.box,
            abs(anchor.midY - box.midY) <= max(0.0025, min(anchor.height, box.height) * 0.4),
            last.items.last!.index + 1 == item.index {
            last.items.append(item)
            last.items.sort { ($0.box?.x ?? 0) < ($1.box?.x ?? 0) }
            groups[groups.count - 1] = last
          } else {
            groups.append(Group(items: [item], meanY: item.box?.midY ?? 0, meanH: item.box?.height ?? 0.01))
          }
        }
      } else {
        let sorted = items.sorted {
          let ly = $0.box?.midY ?? 0, ry = $1.box?.midY ?? 0
          return abs(ly - ry) > 0.0001 ? ly < ry : ($0.box?.x ?? 0) < ($1.box?.x ?? 0)
        }
        for item in sorted {
          if groups.isEmpty {
            groups.append(Group(
              items: [item], meanY: item.box?.midY ?? 0, meanH: item.box?.height ?? 0.01))
            continue
          }
          let lastIndex = groups.count - 1
          let y = item.box?.midY ?? 0
          let h = item.box?.height ?? groups[lastIndex].meanH
          let tolerance = max(0.0035, min(h, groups[lastIndex].meanH) * 0.45)
          if groups[lastIndex].items.first?.box != nil, abs(y - groups[lastIndex].meanY) <= tolerance {
            groups[lastIndex].items.append(item)
            groups[lastIndex].items.sort { ($0.box?.x ?? 0) < ($1.box?.x ?? 0) }
            let n = Double(groups[lastIndex].items.count)
            groups[lastIndex].meanY = groups[lastIndex].meanY * ((n - 1) / n) + y / n
            groups[lastIndex].meanH = max(groups[lastIndex].meanH, h)
          } else {
            groups.append(Group(items: [item], meanY: y, meanH: h))
          }
        }
        groups.sort { ($0.items.first?.box?.y ?? 0) < ($1.items.first?.box?.y ?? 0) }
      }

      for g in groups {
        let text = g.items.map(\.text).joined(separator: " ").clean
        guard !text.isEmpty else { continue }
        let conf = g.items.map(\.confidence).min() ?? 1
        result.append(
          Row(page: page.pageIndex, index: g.items.first?.index ?? 0, text: text, confidence: conf))
      }
    }
    return result
  }

  static func parse(
    document: OCRDocumentInput, mode: ReceiptImportMode, sourceKind: ReceiptSourceKind,
    contentHash: String, assetName: String = "", assetKind: String = "", assetByteCount: Int = 0,
    keepAsset: Bool = true, book: Book, zone: String = TimeZone.current.identifier,
    labelForConcept: (ProductConcept) -> String = { $0.key }
  ) -> ReceiptRecord {
    let rows = reconstructRows(document)
    let rawText = String(
      rows.map { ReceiptPrivacy.redact($0.text) }.joined(separator: "\n").prefix(100_000))

    var r = ReceiptRecord()
    r.mode = mode
    r.sourceKind = sourceKind
    r.zone = zone
    r.contentHash = contentHash
    r.assetName = assetName
    r.assetKind = assetKind
    r.assetSHA256 = contentHash
    r.assetByteCount = assetByteCount
    r.keepAsset = keepAsset
    r.rawText = rawText

    let currency = detectCurrency(rows)
    r.currency = currency
    r.store = detectStore(rows)
    r.reference = detectReference(rows)
    if let (date, precision) = detectDate(rows, zone: zone) {
      r.purchasedAt = date
      r.datePrecision = precision
    }

    let scaleCurrency = currency.isEmpty ? "EUR" : currency
    let aliases = book.aliases ?? []
    var lines: [ReceiptLine] = []
    var inCoupons = false
    var footerStarted = false
    var terminal = false
    var seenProductArea = false
    var declaredTotal: Int64?

    for row in rows {
      let text = row.text.clean
      guard !text.isEmpty else { continue }
      let norm = ProductMemory.normalize(text)

      if !terminal {
        let repeatedStoreHeader = footerStarted && !r.store.isEmpty
          && ProductMemory.storeKey(text) == ProductMemory.storeKey(r.store)
        if isTerminalStart(text: text, norm: norm, footerStarted: footerStarted)
          || repeatedStoreHeader {
          terminal = true
          continue
        }
      }
      if terminal { continue }

      let compact = text.replacingOccurrences(of: " ", with: "")
      if !compact.isEmpty, compact.count >= 4,
        compact.allSatisfy({ $0 == "-" || $0 == "_" || $0 == "=" || $0 == "*" }) {
        if inCoupons { inCoupons = false }
        continue
      }

      if text.hasPrefix(">>") || text.first == "»" || text.first == "›" {
        seenProductArea = true
        inCoupons = false
        continue
      }

      if inCoupons
        && (norm.contains("carte") || norm.contains("cumul") || norm.contains("vous venez")
          || norm.contains("avantages") || norm.contains("http") || norm.contains("merci")) {
        inCoupons = false
      }

      if norm.contains("bons de reduction") || norm == "coupons" || text.contains("优惠券明细") {
        inCoupons = true
        continue
      }

      let inline = inlineQuantityPrice(text: text, currency: scaleCurrency)
      let money: (amount: Int64, label: String, negative: Bool)?
      var quantity = ""
      var unitPriceText = ""

      if let inline {
        money = (inline.amount, inline.labelBefore, inline.negative)
        quantity = inline.quantity
        unitPriceText = inline.unitPrice
      } else if let m = trailingMoney(text: text, currency: scaleCurrency) {
        money = (m.amount, m.label, m.negative)
      } else {
        money = nil
      }

      // Continuation row of the form "2 x 1.19" with no line total on that row.
      if money == nil, lines.last?.kind == .product, lines.last?.amountMinor == nil,
        let (cm, _) = firstMatch(#"^\s*(\d{1,4})\s*(?:x|X|×|\*)\s*(\d{1,6}[.,]\d{1,3})\s*$"#, in: text) {
        var prev = lines[lines.count - 1]
        prev.quantity = normalizeDecimalString(group(cm, 1, text))
        prev.unitPriceText = group(cm, 2, text).replacingOccurrences(of: ",", with: ".")
        prev.rawText = (prev.rawText + " / " + text).clean
        prev.userEdited = false
        lines[lines.count - 1] = prev
        continue
      }

      // Continuation row such as "2 x 1.19 2.38" after a product name line.
      if let m = money, m.label.clean.isEmpty, lines.last?.kind == .product,
        lines.last?.amountMinor == nil, seenProductArea, !footerStarted {
        var prev = lines[lines.count - 1]
        prev.amountMinor = m.amount
        if prev.quantity.isEmpty { prev.quantity = quantity }
        if !unitPriceText.isEmpty { prev.unitPriceText = unitPriceText }
        prev.rawText = (prev.rawText + " / " + text).clean
        lines[lines.count - 1] = prev
        continue
      }

      // Labels (kinds) by precedence.
      if let m = money {
        let labelNorm = ProductMemory.normalize(m.label)
        let absAmount = abs(m.amount)

        // Loyalty, payment and totals close coupon-detail scope even when dashed rules were missed by OCR.
        if inCoupons
          && (isLoyalty(norm: norm) || isPayment(labelNorm) || isSubtotal(norm: labelNorm)
            || isPayableTotal(norm: labelNorm, fullNorm: norm)) {
          inCoupons = false
        }

        if inCoupons {
          lines.append(
            makeNonProductLine(
              row: row, kind: .discount, name: m.label, amount: absAmount,
              couponDetail: true))
          continue
        }

        if isSubtotal(norm: labelNorm) {
          var l = makeNonProductLine(row: row, kind: .subtotal, name: m.label, amount: absAmount)
          l.quantity = ""
          lines.append(l)
          if r.declaredItemCount == nil { r.declaredItemCount = parseArticleCount(norm) }
          footerStarted = true
          continue
        }

        if isPayableTotal(norm: labelNorm, fullNorm: norm) || norm == "total" {
          var l = makeNonProductLine(row: row, kind: .total, name: m.label, amount: absAmount)
          l.quantity = ""
          lines.append(l)
          if declaredTotal == nil { declaredTotal = absAmount }
          footerStarted = true
          continue
        }

        if isLoyalty(norm: norm) {
          lines.append(makeNonProductLine(row: row, kind: .loyalty, name: m.label, amount: absAmount))
          continue
        }

        if isRefund(labelNorm) {
          lines.append(makeNonProductLine(row: row, kind: .refund, name: m.label, amount: absAmount))
          continue
        }

        if isChange(labelNorm) {
          lines.append(makeNonProductLine(row: row, kind: .change, name: m.label, amount: absAmount))
          continue
        }

        if isDiscount(labelNorm) || m.negative {
          var l = makeNonProductLine(row: row, kind: .discount, name: m.label, amount: absAmount)
          if isInlineDiscount(labelNorm) {
            l.discountLinkedToPrevious = true
            let stripped = stripDiscountPrefix(m.label)
            l.name = stripped
          }
          lines.append(l)
          continue
        }

        if isTax(labelNorm) {
          var l = makeNonProductLine(row: row, kind: .tax, name: m.label, amount: absAmount)
          l.taxIncluded = true
          lines.append(l)
          continue
        }

        if hasWord("consigne", in: labelNorm) || hasWord("deposit", in: labelNorm)
          || labelNorm.contains("押金") {
          lines.append(makeNonProductLine(row: row, kind: .deposit, name: m.label, amount: absAmount))
          continue
        }

        if isShipping(labelNorm) {
          lines.append(makeNonProductLine(row: row, kind: .shipping, name: m.label, amount: absAmount))
          continue
        }

        if isPayment(labelNorm) {
          lines.append(makeNonProductLine(row: row, kind: .payment, name: m.label, amount: absAmount))
          continue
        }

        if hasWord("frais", in: labelNorm) || hasWord("fee", in: labelNorm)
          || hasWord("charge", in: labelNorm) {
          lines.append(makeNonProductLine(row: row, kind: .other, name: m.label, amount: absAmount))
          continue
        }

        // Fallback product line, only before the totals footer.
        if !footerStarted, looksLikeProductLabel(m.label) {
          let cleanProductLabel: String
          if let qm = prefixQuantity(m.label) {
            if quantity.isEmpty { quantity = normalizeDecimalString(group(qm, 1, m.label)) }
            cleanProductLabel = ProductMemory.cleanLabel(group(qm, 2, m.label))
          } else {
            cleanProductLabel = ProductMemory.cleanLabel(m.label)
          }
          var l = ReceiptLine(
            page: row.page, sourceIndex: row.index, rawText: text, kind: .product,
            name: cleanProductLabel, amountMinor: absAmount, confidence: row.confidence)
          l.quantity = quantity
          l.unitPriceText = unitPriceText
          if let spec = packageSpec(cleanProductLabel) {
            l.packageAmount = spec.amount
            l.packageUnit = spec.unit
          }
          let match = ProductMemory.resolve(
            rawName: cleanProductLabel, store: r.store, aliases: aliases,
            labelForConcept: labelForConcept)
          l.productKey = match.productKey
          l.canonicalName = match.productKey.isEmpty ? cleanProductLabel : match.canonicalName
          l.category = match.category
          lines.append(l)
          seenProductArea = true
        }
        continue
      }

      // Amount-less lines: only plausible product rows inside the product zone survive as
      // unknown-amount lines so review can highlight them instead of silently dropping.
      if seenProductArea, !footerStarted, looksLikeProductLabel(text) {
        var l = ReceiptLine(
          page: row.page, sourceIndex: row.index, rawText: text, kind: .product,
          name: ProductMemory.cleanLabel(text), amountMinor: nil, confidence: row.confidence)
        if let spec = packageSpec(l.name) {
          l.packageAmount = spec.amount
          l.packageUnit = spec.unit
        }
        let match = ProductMemory.resolve(
          rawName: l.name, store: r.store, aliases: aliases, labelForConcept: labelForConcept)
        l.productKey = match.productKey
        l.canonicalName = match.productKey.isEmpty ? l.name : match.canonicalName
        l.category = match.category
        lines.append(l)
      }
    }

    r.lines = lines
    r.declaredTotalMinor = declaredTotal
    return r
  }

  private static func normalizeDecimalString(_ raw: String) -> String {
    let cleaned = raw.replacingOccurrences(of: ",", with: ".").clean
    if cleaned.hasPrefix("0"), cleaned.count > 1, !cleaned.hasPrefix("0.") {
      let trimmed = String(cleaned.drop(while: { $0 == "0" }))
      return trimmed.isEmpty ? "0" : trimmed
    }
    return cleaned
  }

  private static func trailingMoney(
    text: String, currency: String
  ) -> (amount: Int64, label: String, negative: Bool)? {
    let pattern = #"([+-]?\d{1,9}[.,]\d{1,3})\s*(?:€|EUR|eur|USD|CNY|RMB|GBP|CHF|¥|￥|\$|£|元|euros?)?\s*$"#
    guard let (m, _) = firstMatch(pattern, in: text) else { return nil }
    let rawAmount = group(m, 1, text)
    guard let minor = Money.minor(rawAmount, currency: currency) else { return nil }
    let range = m.range
    let label = (text as NSString).substring(to: range.location)
    return (abs(minor), ProductMemory.cleanLabel(label), rawAmount.hasPrefix("-"))
  }

  private static func inlineQuantityPrice(
    text: String, currency: String
  ) -> (quantity: String, unitPrice: String, amount: Int64, labelBefore: String, negative: Bool)? {
    let pattern = #"(\d{1,4})\s*(?:x|X|×|\*)\s*(\d{1,6}[.,]\d{1,3})\s+([+-]?\d{1,9}[.,]\d{1,2})\s*(?:€|EUR|eur)?\s*$"#
    guard let (m, _) = firstMatch(pattern, in: text) else { return nil }
    let amountStr = group(m, 3, text)
    guard let amount = Money.minor(amountStr, currency: currency) else { return nil }
    let before = (text as NSString).substring(to: m.range.location)
    return (
      normalizeDecimalString(group(m, 1, text)),
      group(m, 2, text).replacingOccurrences(of: ",", with: "."),
      abs(amount), ProductMemory.cleanLabel(before), amountStr.hasPrefix("-"))
  }

  private static func prefixQuantity(_ label: String) -> NSTextCheckingResult? {
    firstMatch(#"^(\d{1,4})\s*(?:x|X|×|\*)\s+(.+)$"#, in: label)?.0
  }

  private static func packageSpec(_ label: String) -> (amount: String, unit: String)? {
    let pattern = #"(?<![A-Za-z0-9])(\d{1,4}(?:[.,]\d{1,3})?)\s*(kg|mg|ml|cl|dl|g|l)\b"#
    guard let (m, _) = firstMatch(pattern, in: label, options: [.caseInsensitive]) else { return nil }
    let amount = normalizeDecimalString(group(m, 1, label))
    let rawUnit = group(m, 2, label).lowercased()
    guard let canonical = UnitConvert.info(rawUnit)?.canonical else { return nil }
    return (amount, canonical)
  }

  private static func makeNonProductLine(
    row: Row, kind: ReceiptLineKind, name: String, amount: Int64, couponDetail: Bool = false
  ) -> ReceiptLine {
    ReceiptLine(
      page: row.page, sourceIndex: row.index, rawText: row.text, kind: kind,
      name: name.isEmpty ? ProductMemory.cleanLabel(row.text) : name, amountMinor: amount,
      confidence: row.confidence, couponDetail: couponDetail)
  }

  private static func isTerminalStart(text: String, norm: String, footerStarted: Bool) -> Bool {
    if hasWord("carte", in: norm) && hasWord("bancaire", in: norm) { return true }
    if norm == "sans contact" || norm.hasPrefix("sans contact ") { return true }
    if footerStarted
      && (norm.hasPrefix("montant =") || norm.hasPrefix("no auto") || norm.hasPrefix("merci")
        || norm.contains("ticket a conserver") || norm.contains("pour echange")) { return true }
    return false
  }

  private static func isSubtotal(norm: String) -> Bool {
    if norm.hasPrefix("sous total") || norm.hasPrefix("subtotal") || norm == "total ht" { return true }
    if hasWord("total", in: norm) && (hasWord("articles", in: norm) || hasWord("article", in: norm)) {
      return true
    }
    return norm == "合计" || norm == "商品合计"
  }

  private static func parseArticleCount(_ norm: String) -> Int? {
    guard let (m, _) = firstMatch(#"(\d+)\s+articles?\b"#, in: norm) else { return nil }
    return Int(group(m, 1, norm))
  }

  private static func isPayableTotal(norm: String, fullNorm: String) -> Bool {
    let phrases = [
      "reste a payer", "total a payer", "net a payer", "montant a payer", "total a regler",
      "amount due", "total due", "balance due", "net payable",
    ]
    for p in phrases where fullNorm.contains(p) || hasWord(p, in: norm) { return true }
    return norm == "total ttc" || norm == "实付" || norm == "应付" || norm.contains("实付金额")
  }

  private static func isLoyalty(norm: String) -> Bool {
    if hasWord("cumul", in: norm) || hasWord("avantages", in: norm) { return true }
    if norm.contains("vous venez d obtenir") || norm.contains("detail des avantages") { return true }
    if (hasWord("points", in: norm) || hasWord("point", in: norm)) && norm.count < 80 { return true }
    return norm.contains("会员积分") || norm.contains("积分余额") || norm.contains("会员余额")
  }

  private static func isRefund(_ norm: String) -> Bool {
    hasWord("remboursement", in: norm) || hasWord("remb", in: norm)
      || hasWord("refund", in: norm) || hasWord("retour", in: norm) || hasWord("return", in: norm)
      || norm.contains("退款") || norm.contains("退货")
  }

  private static func isChange(_ norm: String) -> Bool {
    hasWord("rendu", in: norm) || hasWord("monnaie", in: norm) || norm == "change"
  }

  private static func isDiscount(_ norm: String) -> Bool {
    if isInlineDiscount(norm) { return true }
    let exact: Set<String> = [
      "bon immediat", "bons immediats", "remise", "remise totale", "total remise", "total des remises",
      "remises", "rabais", "reduction", "total reduction", "coupon", "coupons", "promo", "优惠",
      "折扣", "立减", "满减",
    ]
    if exact.contains(norm) { return true }
    for prefix in ["bon immediat ", "bons immediats ", "rabais ", "reduction ", "coupon "] {
      if norm.hasPrefix(prefix) { return true }
    }
    return false
  }

  private static func isInlineDiscount(_ norm: String) -> Bool {
    if norm.hasPrefix("remise ") {
      let rest = String(norm.dropFirst("remise ".count))
      let generic: Set<String> = ["totale", "total", "globale", "immediat", "immediate", "client"]
      return !generic.contains(rest)
    }
    return false
  }

  private static func stripDiscountPrefix(_ label: String) -> String {
    guard let range = label.range(
      of: #"^(?:REMISE|Remise|remise)\s+"#, options: .regularExpression)
    else { return label }
    return String(label[range.upperBound...]).clean
  }

  private static func isTax(_ norm: String) -> Bool {
    hasWord("tva", in: norm) || hasWord("vat", in: norm) || hasWord("tax", in: norm)
      || norm.contains("增值税") || norm.contains("销售税")
  }

  private static func isShipping(_ norm: String) -> Bool {
    hasWord("livraison", in: norm) || (" " + norm + " ").contains(" frais de port ")
      || hasWord("shipping", in: norm) || norm.contains("delivery fee")
      || norm.contains("运费") || norm.contains("配送费") || norm.contains("快递费")
  }

  private static func isPayment(_ norm: String) -> Bool {
    if norm == "cb" || norm.hasPrefix("cb ") || norm.hasPrefix("cb.") { return true }
    let words = [
      "visa", "mastercard", "amex", "especes", "cash", "cheque", "cheques", "payment", "paiement",
      "apple pay", "google pay", "paypal", "alipay", "wechat",
    ]
    for w in words where hasWord(w, in: norm) { return true }
    return norm.contains("支付宝") || norm.contains("微信支付") || norm.contains("银联") || norm.contains("银行卡支付")
  }

  private static func looksLikeProductLabel(_ label: String) -> Bool {
    let s = label.clean
    guard s.count >= 2, s.count <= 80 else { return false }
    let letters = s.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
    guard letters >= 2 else { return false }
    let norm = ProductMemory.normalize(s)
    if norm.contains("http") || norm.contains("www ") || s.contains("@") { return false }
    if s.range(of: #"\d{2}\.\d{2}\.\d{2}"#, options: .regularExpression) != nil { return false }
    if norm.range(of: #"\b\d{10,}\b"#, options: .regularExpression) != nil { return false }
    if s.range(of: #"\b[A-Z0-9]{14,}\b"#, options: .regularExpression) != nil
      && s.range(of: #"\d{8,}"#, options: .regularExpression) != nil { return false }

    let bannedWords = [
      "tel", "ouvert", "caisse", "ticket", "merci", "visite", "garantie", "echange",
      "abonnement", "abonnements", "modalites", "conditions", "magasins", "prochains",
      "presenter", "exclusivite", "presse", "genere", "debit", "credito", "client",
      "conserver", "revenir", "reglement", "horaires", "adresse", "code postal", "facture",
      "commande", "client", "livreur",
    ]
    for w in bannedWords where hasWord(w, in: norm) { return false }
    if norm.contains("valable jusqu") || norm.contains("carte") && hasWord("fidelite", in: norm) {
      return false
    }
    return true
  }

  static func currencyCode(from raw: String?) -> String {
    guard let raw = raw?.clean.uppercased(), !raw.isEmpty else { return "" }
    let mapped: [String: String] = [
      "欧元": "EUR", "EUR€": "EUR", "人民币": "CNY", "RMB": "CNY", "元": "CNY",
      "美元": "USD", "美金": "USD", "英镑": "GBP",
    ]
    if let m = mapped[raw] { return m }
    if Money.validCurrency(raw) { return raw }
    if raw.contains("EUR") || raw.contains("€") { return "EUR" }
    if raw.contains("CNY") || raw.contains("RMB") || raw.contains("¥") { return "CNY" }
    if raw.contains("USD") { return "USD" }
    if raw.contains("GBP") || raw.contains("£") { return "GBP" }
    return ""
  }

  static func dateFromStrings(dateText: String, timeText: String, zone: String) -> (Date, String)? {
    let combined = (dateText + " " + timeText).clean
    let rows = [Row(page: 0, index: 0, text: combined, confidence: 1)]
    return detectDate(rows, zone: zone)
  }

  private static func detectCurrency(_ rows: [Row]) -> String {
    let sample = rows.prefix(140).map(\.text).joined(separator: "\n")
    let codes: [(String, String)] = [
      ("EUR", #"€|\bEUR\b|euros?\b"#), ("CNY", #"\bCNY\b|\bRMB\b|￥|¥|元"#),
      ("USD", #"\bUSD\b|US\$|\$"#), ("GBP", #"\bGBP\b|£"#), ("CHF", #"\bCHF\b"#),
    ]
    var scores: [(String, Int)] = []
    for (code, pattern) in codes {
      if let re = regex(pattern, [.caseInsensitive]) {
        let ns = sample as NSString
        let count = re.numberOfMatches(in: sample, range: NSRange(location: 0, length: ns.length))
        if count > 0 { scores.append((code, count)) }
      }
    }
    guard let best = scores.map(\.1).max(), let top = scores.first(where: { $0.1 == best }) else {
      return ""
    }
    let leaders = scores.filter { $0.1 == best }.map(\.0)
    // Same currency matched by both code and symbol can duplicate score only within one pattern,
    // distinct codes tying means ambiguous currency.
    return leaders.count == 1 ? top.0 : (leaders.contains("EUR") ? "EUR" : "")
  }

  private static func detectStore(_ rows: [Row]) -> String {
    let chains: [(String, String)] = [
      ("leclerc", "E.Leclerc"), ("lidl", "Lidl"), ("carrefour", "Carrefour"),
      ("auchan", "Auchan"), ("monoprix", "Monoprix"), ("aldi", "Aldi"), ("super u", "Super U"),
      ("intermarche", "Intermarché"), ("cora", "Cora"), ("franprix", "Franprix"),
      ("picard", "Picard"), ("rewe", "Rewe"), ("tesco", "Tesco"),
      ("walmart", "Walmart"), ("costco", "Costco"),
    ]
    for row in rows.prefix(25) {
      let norm = ProductMemory.normalize(row.text)
      for (token, canonical) in chains where !canonical.isEmpty {
        if hasWord(token, in: norm) { return canonical }
      }
      if row.text.contains("盒马") { return "盒马" }
      if row.text.contains("山姆") { return "山姆" }
      if row.text.contains("永辉") { return "永辉" }
    }
    for row in rows.prefix(8) {
      let s = row.text.clean
      guard looksLikeStoreCandidate(s) else { continue }
      return s
    }
    return ""
  }

  private static func looksLikeStoreCandidate(_ s: String) -> Bool {
    guard s.count >= 3, s.count <= 40 else { return false }
    let norm = ProductMemory.normalize(s)
    for bad in ["tel", "ouvert", "caisse", "ticket", "merci"] where hasWord(bad, in: norm) {
      return false
    }
    if s.range(of: #"\d"#, options: .regularExpression) != nil {
      let digits = s.filter(\.isNumber).count
      if digits > 2 { return false }
    }
    if trailingMoney(text: s, currency: "EUR") != nil { return false }
    let letters = s.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
    return letters >= 3
  }

  private static func detectReference(_ rows: [Row]) -> String {
    let pattern = #"^\s*(?:ticket|receipt)\s*(?:n°|no|#|:)?\s*(.+)$"#
    for row in rows.prefix(60) {
      guard let (m, _) = firstMatch(pattern, in: row.text, options: [.caseInsensitive]) else {
        continue
      }
      var value = group(m, 1, row.text).clean
      if value.lowercased().contains("conserver") { continue }
      if let (rm, _) = firstMatch(#"\s*\(\d+\)\s*$"#, in: value) {
        value = String(value.prefix(rm.range.location)).clean
      }
      let norm = ProductMemory.normalize(value)
      if norm.split(separator: " ").contains(where: { $0.count >= 2 }) || norm.count >= 5 {
        return value
      }
    }
    return ""
  }

  private static func detectDate(_ rows: [Row], zone: String) -> (Date, String)? {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: zone) ?? TimeZone(identifier: "UTC")!

    func makeDate(year: Int, month: Int, day: Int, hour: Int?, minute: Int?, second: Int?) -> Date? {
      guard (1...12).contains(month), (1...31).contains(day), year >= 1990, year <= 2100 else { return nil }
      if let h = hour, !(0...23).contains(h) { return nil }
      if let m = minute, !(0...59).contains(m) { return nil }
      var comps = DateComponents()
      comps.year = year; comps.month = month; comps.day = day
      comps.hour = hour ?? 12; comps.minute = minute ?? 0; comps.second = second ?? 0
      guard let date = cal.date(from: comps) else { return nil }
      let back = cal.dateComponents([.year, .month, .day], from: date)
      guard back.year == year, back.month == month, back.day == day else { return nil }
      return date
    }

    func timeIn(_ text: String) -> (Int, Int, Int)? {
      guard let (m, _) = firstMatch(#"\b([01]?\d|2[0-3]):([0-5]\d)(?::([0-5]\d))?\b"#, in: text) else {
        return nil
      }
      let h = Int(group(m, 1, text)) ?? 0
      let min = Int(group(m, 2, text)) ?? 0
      let sec = Int(group(m, 3, text)) ?? 0
      return (h, min, sec)
    }

    for row in rows.prefix(45) {
      let text = row.text
      let normRow = ProductMemory.normalize(text)
      // Never read phone numbers or multi-group codes as calendar dates.
      if hasWord("tel", in: normRow)
        || text.range(of: #"\b\d{2}\.\d{2}\.\d{2}\.\d{2}\b"#, options: .regularExpression) != nil
        || text.range(of: #"\b\d{2}\s\d{2}\s\d{2}\s\d{2}\b"#, options: .regularExpression) != nil {
        continue
      }
      let time = timeIn(text)
      // French month names.
      if let (m, _) = firstMatch(
        #"(\d{1,2})\s*(janvier|janv|février|fevrier|févr|fevr|mars|avril|avr|mai|juin|juillet|juil|août|aout|septembre|sept|octobre|oct|novembre|nov|décembre|decembre|déc|dec)\b\.?\s*(\d{4})"#,
        in: text, options: [.caseInsensitive]) {
        let monthName = ProductMemory.normalize(group(m, 2, text))
        let months: [String: Int] = [
          "janvier": 1, "janv": 1, "fevrier": 2, "fevr": 2, "mars": 3, "avril": 4, "avr": 4,
          "mai": 5, "juin": 6, "juillet": 7, "juil": 7, "aout": 8, "septembre": 9, "sept": 9,
          "octobre": 10, "oct": 10, "novembre": 11, "nov": 11, "decembre": 12, "dec": 12,
        ]
        if let month = months[monthName], let day = Int(group(m, 1, text)),
          let year = Int(group(m, 3, text)),
          let date = makeDate(year: year, month: month, day: day, hour: time?.0, minute: time?.1, second: time?.2) {
          return (date, time != nil ? "datetime" : "date")
        }
      }

      // dd/mm/yyyy or dd.mm.yy or dd-mm-yy (swap only when unambiguous, e.g. 12/25/2026).
      if let (m, _) = firstMatch(#"(?<![0-9/.\-])(\d{1,2})[/.](\d{1,2})[/.](\d{2,4})(?![0-9/.\-])"#, in: text),
        let first = Int(group(m, 1, text)), let second = Int(group(m, 2, text)),
        var year = Int(group(m, 3, text)) {
        if group(m, 3, text).count == 2 { year += 2000 }
        if let date = makeDate(year: year, month: second, day: first, hour: time?.0, minute: time?.1, second: time?.2) {
          return (date, time != nil ? "datetime" : "date")
        }
        if second > 12,
          let date = makeDate(year: year, month: first, day: second, hour: time?.0, minute: time?.1, second: time?.2) {
          return (date, time != nil ? "datetime" : "date")
        }
      }

      // ISO yyyy-mm-dd.
      if let (m, _) = firstMatch(#"\b(\d{4})-(\d{1,2})-(\d{1,2})\b"#, in: text),
        let year = Int(group(m, 1, text)), let month = Int(group(m, 2, text)),
        let day = Int(group(m, 3, text)),
        let date = makeDate(year: year, month: month, day: day, hour: time?.0, minute: time?.1, second: time?.2) {
        return (date, time != nil ? "datetime" : "date")
      }

      // Chinese yyyy年M月d日.
      if let (m, _) = firstMatch(#"(\d{4})\s*年\s*(\d{1,2})\s*月\s*(\d{1,2})\s*日"#, in: text),
        let year = Int(group(m, 1, text)), let month = Int(group(m, 2, text)),
        let day = Int(group(m, 3, text)),
        let date = makeDate(year: year, month: month, day: day, hour: time?.0, minute: time?.1, second: time?.2) {
        return (date, time != nil ? "datetime" : "date")
      }
    }
    return nil
  }
}
