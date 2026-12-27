import Foundation

struct OrderLine: Codable, Identifiable, Equatable, Sendable {
  var id = UUID()
  var name: String = ""
  var productKey: String = ""
  var quantity: String = ""
  var unit: String = ""
  var unitPriceMinor: Int64? = nil

  var valid: Bool {
    !name.clean.isEmpty && name.count <= 256 && productKey.count <= 128
      && quantity.amount != nil && unit.count <= 64
      && (unitPriceMinor == nil || (unitPriceMinor! >= 0 && unitPriceMinor! <= 1_000_000_000_000))
      && !name.contains(where: \.isNewline)
  }
}

struct OrderQuantity: Codable, Equatable, Sendable {
  var lineID: UUID
  var quantity: String
}

struct OrderPayment: Codable, Equatable, Sendable {
  var eventKey: String
  var date: Date = Date()
  var totalMinor: Int64? = nil
  var quantities: [OrderQuantity] = []

  var valid: Bool {
    !eventKey.isEmpty && eventKey.count <= 200 && abs(date.timeIntervalSince1970) < 1e11
      && (totalMinor == nil || (totalMinor! >= 0 && totalMinor! <= 1_000_000_000_000))
      && quantities.allSatisfy { $0.quantity.amount != nil }
  }
}

struct OrderQuantityEvent: Codable, Equatable, Sendable {
  var eventKey: String
  var packageID: String = ""
  var lineID: UUID
  var quantity: String
  var date: Date = Date()

  var valid: Bool {
    !eventKey.isEmpty && eventKey.count <= 240 && packageID.count <= 128
      && quantity.amount != nil && abs(date.timeIntervalSince1970) < 1e11
  }
}

struct OrderRefund: Codable, Equatable, Sendable {
  var eventKey: String
  var amountMinor: Int64
  var date: Date = Date()

  var valid: Bool {
    !eventKey.isEmpty && eventKey.count <= 200 && amountMinor > 0
      && amountMinor <= 1_000_000_000_000 && abs(date.timeIntervalSince1970) < 1e11
  }
}

struct OrderLineProgress: Equatable, Sendable {
  var line: OrderLine
  var paid: Decimal
  var shipped: Decimal
  var received: Decimal
  var cancelled: Decimal
  var returnedPhysical: Decimal
  var inTransit: Decimal
  var buyNow: Decimal
}

struct OnlineOrder: Codable, Identifiable, Equatable, Sendable {
  var id = UUID()
  var platform: String
  var orderNumber: String = ""
  var currency: String = "EUR"
  var createdAt: Date = Date()
  var updatedAt: Date = Date()
  var lines: [OrderLine] = []
  var quoteTotalMinor: Int64? = nil
  var payments: [OrderPayment] = []
  var shipments: [OrderQuantityEvent] = []
  var deliveries: [OrderQuantityEvent] = []
  var cancellations: [OrderQuantityEvent] = []
  var returns: [OrderQuantityEvent] = []
  var refunds: [OrderRefund] = []
  var purchaseID: UUID? = nil
  var evidenceReceiptIDs: [UUID] = []

  var totalRefundedMinor: Int64 { refunds.reduce(0) { $0 + $1.amountMinor } }

  var totalPaidMinor: Int64? {
    let values = payments.compactMap(\.totalMinor)
    return values.isEmpty ? nil : values.reduce(0, +)
  }

  var netPaidMinor: Int64? {
    guard let paid = totalPaidMinor else { return nil }
    return max(0, paid - totalRefundedMinor)
  }

  var valid: Bool {
    let p = platform.clean
    guard !p.isEmpty, p.count <= 64, orderNumber.count <= 128,
      !orderNumber.contains(where: \.isNewline),
      Money.validCurrency(currency), lines.count >= 1, lines.count <= 2_000,
      Set(lines.map(\.id)).count == lines.count, lines.allSatisfy(\.valid),
      abs(createdAt.timeIntervalSince1970) < 1e11, abs(updatedAt.timeIntervalSince1970) < 1e11
    else { return false }
    let lineIDs = Set(lines.map(\.id))
    guard payments.allSatisfy(\.valid), Set(payments.map(\.eventKey)).count == payments.count,
      payments.flatMap(\.quantities).allSatisfy({ lineIDs.contains($0.lineID) })
    else { return false }
    for group in [shipments, deliveries, cancellations, returns] {
      guard group.allSatisfy(\.valid), Set(group.map(\.eventKey)).count == group.count,
        group.allSatisfy({ lineIDs.contains($0.lineID) })
      else { return false }
    }
    guard refunds.allSatisfy(\.valid), Set(refunds.map(\.eventKey)).count == refunds.count
    else { return false }
    if let total = totalPaidMinor, totalRefundedMinor > total { return false }
    guard evidenceReceiptIDs.count <= 500 else { return false }
    return true
  }

  private func sumEvents(_ events: [OrderQuantityEvent], lineID: UUID) -> Decimal {
    events.filter { $0.lineID == lineID }.compactMap { $0.quantity.amount }.reduce(Decimal(0), +)
  }

  private func paidQty(_ lineID: UUID) -> Decimal {
    payments.flatMap(\.quantities).filter { $0.lineID == lineID }
      .compactMap(\.quantity.amount).reduce(Decimal(0), +)
  }

  func progress(for lineID: UUID) -> OrderLineProgress? {
    guard let line = lines.first(where: { $0.id == lineID }), let target = line.quantity.amount else {
      return nil
    }
    let paid = paidQty(lineID)
    let shipped = sumEvents(shipments, lineID: lineID)
    let received = sumEvents(deliveries, lineID: lineID)
    let cancelled = sumEvents(cancellations, lineID: lineID)
    let returnedPhysical = sumEvents(returns, lineID: lineID)
    let inTransit = max(Decimal(0), paid - cancelled - received)
    let buyNow = max(Decimal(0), target - received - inTransit)
    return OrderLineProgress(
      line: line, paid: paid, shipped: shipped, received: received, cancelled: cancelled,
      returnedPhysical: returnedPhysical, inTransit: inTransit, buyNow: buyNow)
  }

  var allProgress: [OrderLineProgress] { lines.compactMap { progress(for: $0.id) } }

  var inTransitLines: [OrderLineProgress] { allProgress.filter { $0.inTransit > 0 } }
}

enum OrderImportRole: String, Codable, CaseIterable, Sendable {
  case quote, payment, shipment, delivery, cancellation, refund, physicalReturn
}

struct OrderImportLine: Codable, Equatable, Sendable {
  var name: String
  var quantity: String = ""
  var unit: String = ""
  var unitPriceMinor: Int64? = nil
  var productKey: String = ""
  var orderLineID: UUID? = nil
}

struct OrderImportInput: Codable, Equatable, Sendable {
  var role: OrderImportRole
  var platform: String
  var orderNumber: String = ""
  var currency: String = "EUR"
  var date: Date = Date()
  var totalMinor: Int64? = nil
  var eventKey: String = ""
  var packageID: String = ""
  var lines: [OrderImportLine] = []
}

enum OrderTextParser {
  static func parse(
    _ text: String, platform: String = "", orderNumber: String = ""
  ) -> OrderImportInput {
    let rawLines = text.components(separatedBy: .newlines).map { $0.clean }.filter { !$0.isEmpty }
    var plat = platform.clean
    if plat.isEmpty {
      let joined = text.lowercased()
      for (needle, name) in [
        ("joybuy", "Joybuy"), ("amazon", "Amazon"), ("temu", "Temu"),
        ("shein", "SHEIN"), ("aliexpress", "AliExpress"),
      ] where joined.contains(needle) {
        plat = name
        break
      }
    }
    var number = orderNumber.clean
    var currency = ""
    var total: Int64?
    var items: [OrderImportLine] = []

    let ns = text as NSString
    if number.isEmpty,
      let re = try? NSRegularExpression(
        pattern: #"(?i)(?:order\s*(?:no|number|id)|订单号|订单编号|commande\s*n°)\s*[:#]?\s*([A-Za-z0-9-]{4,40})"#),
      let m = re.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) {
      number = ns.substring(with: m.range(at: 1))
    }

    if text.contains("€") || text.range(of: #"\bEUR\b"#, options: [.regularExpression, .caseInsensitive]) != nil {
      currency = "EUR"
    } else if text.contains("¥") || text.contains("￥") || text.contains("元") || text.contains("CNY") {
      currency = "CNY"
    } else if text.contains("$") || text.contains("USD") {
      currency = "USD"
    } else {
      currency = "EUR"
    }

    let moneyRe = try? NSRegularExpression(
      pattern: #"(\d{1,8}[.,]\d{1,2})\s*(?:€|EUR|¥|￥|\$|元)?\s*$"#)
    for line in rawLines {
      let norm = ProductMemory.normalize(line)
      if let moneyRe, let m = moneyRe.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) {
        let amountStr = (line as NSString).substring(with: m.range(at: 1))
        let label = ProductMemory.cleanLabel(String(line.prefix(m.range.location)))
        let lnorm = ProductMemory.normalize(label)
        if lnorm.contains("total") || lnorm.contains("合计") || lnorm.contains("amount paid") {
          if total == nil { total = Money.minor(amountStr, currency: currency) }
          continue
        }
        if lnorm.contains("shipping") || lnorm.contains("delivery") || lnorm.contains("tax")
          || lnorm.contains("vat") || lnorm.contains("运费") || lnorm.contains("运费") || lnorm.contains("支付") {
          continue
        }
        if lnorm.hasPrefix("order") || lnorm.contains("订单号") { continue }

        var name = label
        var qty = ""
        if let qre = try? NSRegularExpression(pattern: #"^(\d{1,4})\s*(?:x|X|×)\s+(.+)$"#),
          let qm = qre.firstMatch(in: label, range: NSRange(location: 0, length: (label as NSString).length)) {
          qty = (label as NSString).substring(with: qm.range(at: 1))
          name = (label as NSString).substring(with: qm.range(at: 2))
        } else if let qre = try? NSRegularExpression(pattern: #"(.+?)\s*(?:x|X|×)\s*(\d{1,4})$"#),
          let qm = qre.firstMatch(in: label, range: NSRange(location: 0, length: (label as NSString).length)) {
          name = (label as NSString).substring(with: qm.range(at: 1))
          qty = (label as NSString).substring(with: qm.range(at: 2))
        }
        guard ProductMemory.normalize(name).count >= 2 else { continue }
        let resolved = ProductMemory.resolve(rawName: name)
        items.append(
          OrderImportLine(
            name: ProductMemory.cleanLabel(name), quantity: qty,
            unitPriceMinor: Money.minor(amountStr, currency: currency),
            productKey: resolved.productKey))
      }
      _ = norm
    }
    return OrderImportInput(
      role: .quote, platform: plat, orderNumber: number, currency: currency,
      totalMinor: total, lines: items)
  }
}

extension Book {
  @discardableResult
  mutating func upsertOrder(_ order: OnlineOrder) throws -> UUID {
    guard order.valid else { throw ListError.invalid }
    var next = self
    var list = next.orderList
    if let i = list.firstIndex(where: { $0.id == order.id }) {
      var merged = order
      merged.purchaseID = list[i].purchaseID
      merged.payments = list[i].payments
      merged.refunds = list[i].refunds
      // Quantity history remains intact on manual line edits; only non-referenced lines may be removed.
      var referencedIDs = list[i].payments.flatMap(\.quantities).map(\.lineID)
      referencedIDs += list[i].shipments.map(\.lineID)
      referencedIDs += list[i].deliveries.map(\.lineID)
      referencedIDs += list[i].cancellations.map(\.lineID)
      referencedIDs += list[i].returns.map(\.lineID)
      guard Set(referencedIDs).isSubset(of: Set(merged.lines.map(\.id))) else {
        throw ListError.stale
      }
      merged.updatedAt = Date()
      list[i] = merged
    } else {
      if !order.orderNumber.clean.isEmpty {
        guard !list.contains(where: {
          ProductMemory.normalize($0.platform) == ProductMemory.normalize(order.platform)
            && $0.orderNumber.key == order.orderNumber.key
        }) else { throw ListError.duplicate }
      }
      list.append(order)
    }
    next.orders = list
    try next.validate()
    self = next
    return order.id
  }

  mutating func deleteOrderDraft(id: UUID) throws {
    var next = self
    guard let i = next.orderList.firstIndex(where: { $0.id == id }) else { throw ListError.stale }
    guard next.orderList[i].purchaseID == nil else { throw ListError.reviewRequired }
    next.orders?.remove(at: i)
    try next.validate()
    self = next
  }

  private static func convertOrderQuantity(_ raw: String, fromUnit: String, toUnit: String) -> Decimal? {
    guard let q = raw.amount else { return nil }
    if fromUnit.isEmpty || toUnit.isEmpty || fromUnit.key == toUnit.key { return q }
    return UnitConvert.convert(q, from: fromUnit, to: toUnit)
  }

  @discardableResult
  mutating func applyOrderImport(_ input: OrderImportInput) throws -> UUID {
    let platform = input.platform.clean
    let orderNumber = input.orderNumber.clean
    guard !platform.isEmpty, platform.count <= 64, orderNumber.count <= 128,
      Money.validCurrency(input.currency), abs(input.date.timeIntervalSince1970) < 1e11,
      (input.totalMinor == nil || input.totalMinor! >= 0)
    else { throw ListError.invalid }

    let isEventRole = [.shipment, .delivery, .cancellation, .physicalReturn].contains(input.role)
    if isEventRole && input.eventKey.clean.isEmpty { throw ListError.invalid }
    if input.role == .refund {
      guard input.totalMinor != nil, input.totalMinor! > 0, !input.eventKey.clean.isEmpty else {
        throw ListError.invalid
      }
    }

    var draft = self
    var order: OnlineOrder
    var orderIndex: Int?
    if !orderNumber.isEmpty {
      orderIndex = draft.orderList.firstIndex {
        ProductMemory.normalize($0.platform) == ProductMemory.normalize(platform)
          && $0.orderNumber.key == orderNumber.key
      }
    }
    var originalOrder: OnlineOrder? = nil
    if let orderIndex {
      order = draft.orderList[orderIndex]
      originalOrder = order
    } else {
      guard !input.lines.isEmpty else { throw ListError.reviewRequired }
      order = OnlineOrder(
        platform: platform, orderNumber: orderNumber, currency: input.currency)
      for l in input.lines {
        let unit = l.unit.clean
        let qty = l.quantity.replacingOccurrences(of: ",", with: ".")
        order.lines.append(
          OrderLine(
            name: ProductMemory.cleanLabel(l.name), productKey: l.productKey,
            quantity: qty, unit: unit, unitPriceMinor: l.unitPriceMinor))
      }
      order.lines = order.lines.filter(\.valid)
      guard !order.lines.isEmpty else { throw ListError.invalid }
    }

    order.currency = input.currency

    func matchLine(_ l: OrderImportLine) -> Int? {
      if let explicit = l.orderLineID, let idx = order.lines.firstIndex(where: { $0.id == explicit }) {
        return idx
      }
      let target = ProductMemory.normalize(l.name)
      let candidates = order.lines.indices.filter { i in
        ProductMemory.normalize(order.lines[i].name) == target
          || (!l.productKey.isEmpty && order.lines[i].productKey == l.productKey)
      }
      return candidates.count == 1 ? candidates[0] : nil
    }

    func resolvedOrderLineIndex(for l: OrderImportLine, createIfMissing: Bool) -> Int? {
      if let idx = matchLine(l) { return idx }
      guard createIfMissing, l.quantity.amount != nil else { return nil }
      let name = ProductMemory.cleanLabel(l.name)
      guard !name.isEmpty, name.count <= 256 else { return nil }
      order.lines.append(
        OrderLine(
          name: name, productKey: l.productKey,
          quantity: l.quantity.replacingOccurrences(of: ",", with: "."),
          unit: l.unit.clean, unitPriceMinor: l.unitPriceMinor))
      return order.lines.count - 1
    }

    switch input.role {
    case .quote:
      guard !input.lines.isEmpty else { throw ListError.invalid }
      for l in input.lines {
        guard l.quantity.amount != nil, !l.name.clean.isEmpty else { throw ListError.invalid }
        if let idx = resolvedOrderLineIndex(for: l, createIfMissing: true) {
          let targetUnit = order.lines[idx].unit
          let converted = Self.convertOrderQuantity(
            l.quantity, fromUnit: l.unit, toUnit: targetUnit) ?? l.quantity.amount
          order.lines[idx].quantity = converted!.description
          order.lines[idx].unitPriceMinor = l.unitPriceMinor ?? order.lines[idx].unitPriceMinor
          if order.lines[idx].productKey.isEmpty { order.lines[idx].productKey = l.productKey }
        }
      }
      order.quoteTotalMinor = input.totalMinor

    case .payment:
      guard !input.lines.isEmpty else { throw ListError.invalid }
      var quantities: [OrderQuantity] = []
      for l in input.lines {
        guard let idx = resolvedOrderLineIndex(for: l, createIfMissing: true),
          let converted = Self.convertOrderQuantity(
            l.quantity, fromUnit: l.unit, toUnit: order.lines[idx].unit), converted > 0
        else { throw ListError.invalid }
        quantities.append(
          OrderQuantity(
            lineID: order.lines[idx].id,
            quantity: converted.description.replacingOccurrences(of: ",", with: ".")))
      }
      let key = input.eventKey.clean.isEmpty
        ? "payment:" + ProductMemory.normalize(platform) + ":" + orderNumber.key
        : input.eventKey.clean
      let payment = OrderPayment(
        eventKey: key, date: input.date, totalMinor: input.totalMinor, quantities: quantities)
      if let i = order.payments.firstIndex(where: { $0.eventKey == key }) {
        order.payments[i] = payment
      } else {
        order.payments.append(payment)
      }

    case .shipment, .delivery, .cancellation, .physicalReturn:
      guard !input.lines.isEmpty else { throw ListError.invalid }
      var newEvents: [OrderQuantityEvent] = []
      for l in input.lines {
        guard let idx = resolvedOrderLineIndex(for: l, createIfMissing: false),
          let converted = Self.convertOrderQuantity(
            l.quantity, fromUnit: l.unit, toUnit: order.lines[idx].unit), converted > 0
        else { throw ListError.reviewRequired }
        let lineID = order.lines[idx].id
        let derivedKey = input.eventKey.clean + ":" + lineID.uuidString
        newEvents.append(
          OrderQuantityEvent(
            eventKey: derivedKey, packageID: input.packageID.clean, lineID: lineID,
            quantity: converted.description.replacingOccurrences(of: ",", with: "."),
            date: input.date))
      }
      func applyEvents(_ current: [OrderQuantityEvent]) -> [OrderQuantityEvent] {
        current.filter { existing in
          if !input.packageID.clean.isEmpty && existing.packageID == input.packageID.clean {
            return false
          }
          return !newEvents.contains { $0.eventKey == existing.eventKey }
        } + newEvents
      }
      switch input.role {
      case .shipment: order.shipments = applyEvents(order.shipments)
      case .delivery: order.deliveries = applyEvents(order.deliveries)
      case .cancellation: order.cancellations = applyEvents(order.cancellations)
      case .physicalReturn: order.returns = applyEvents(order.returns)
      default: break
      }

    case .refund:
      let refund = OrderRefund(
        eventKey: input.eventKey.clean, amountMinor: input.totalMinor!, date: input.date)
      if let i = order.refunds.firstIndex(where: { $0.eventKey == refund.eventKey }) {
        order.refunds[i] = refund
      } else {
        order.refunds.append(refund)
      }
    }

    guard order.valid else { throw ListError.invalid }

    // Create or reconcile the single financial Purchase for paid online orders.
    if input.role == .payment || (order.purchaseID != nil && input.role == .refund) {
      if order.purchaseID == nil {
        var usedIDs = Set(draft.items.map(\.id))
        for p in draft.history { for l in p.lines { usedIDs.insert(l.id) } }
        var usedChecks = Set(draft.items.compactMap(\.check))
        for p in draft.history {
          for l in p.lines { if let c = l.check { usedChecks.insert(c) } }
        }
        var usedRevisions = Set(draft.items.map(\.revision))
        for p in draft.history { for l in p.lines { usedRevisions.insert(l.revision) } }

        var paidLines: [Item] = []
        for line in order.lines {
          let totalQty = order.payments.flatMap(\.quantities)
            .filter { $0.lineID == line.id }.compactMap(\.quantity.amount).reduce(Decimal(0), +)
          guard totalQty > 0 else { continue }
          var id = UUID()
          while usedIDs.contains(id) { id = UUID() }
          usedIDs.insert(id)
          var rev = UUID()
          while usedRevisions.contains(rev) { rev = UUID() }
          usedRevisions.insert(rev)
          var check = UUID()
          while usedChecks.contains(check) { check = UUID() }
          usedChecks.insert(check)
          paidLines.append(
            Item(
              id: id, revision: rev, name: line.name,
              quantity: totalQty.description.replacingOccurrences(of: ",", with: "."),
              unit: line.unit, check: check))
        }
        guard !paidLines.isEmpty else { throw ListError.invalid }
        let p = Purchase(
          date: input.date, store: platform, lines: paidLines, currency: order.currency,
          totalMinor: order.totalPaidMinor, source: "order")
        draft.history.append(p)
        order.purchaseID = p.id
      } else if let pid = order.purchaseID,
        let pi = draft.history.firstIndex(where: { $0.id == pid && !$0.voided }) {
        draft.history[pi].refundMinor = order.totalRefundedMinor > 0 ? order.totalRefundedMinor : nil
        if input.role == .payment {
          draft.history[pi].totalMinor = order.totalPaidMinor
          draft.history[pi].currency = order.currency
        }
      }
    }

    if let originalOrder {
      var candidate = order
      candidate.updatedAt = originalOrder.updatedAt
      if candidate != originalOrder { order.updatedAt = input.date } else { order.updatedAt = originalOrder.updatedAt }
    }
    if let orderIndex {
      draft.orders?[orderIndex] = order
    } else {
      draft.orders = (draft.orders ?? []) + [order]
    }
    try draft.validate()
    self = draft
    return order.id
  }

  // Attaches a later invoice or document to an already-paid order without changing spend.
  mutating func attachReceiptToOrder(receiptID: UUID, orderID: UUID) throws {
    var next = self
    guard let oi = next.orderList.firstIndex(where: { $0.id == orderID }),
      let ri = next.receiptList.firstIndex(where: { $0.id == receiptID }),
      let pid = next.orderList[oi].purchaseID,
      let pi = next.history.firstIndex(where: { $0.id == pid && !$0.voided })
    else { throw ListError.stale }

    var r = next.receiptList[ri]
    if let existingPID = r.purchaseID, existingPID != pid { throw ListError.reviewRequired }
    r.status = .confirmed
    r.purchaseID = pid
    r.confirmedAt = r.confirmedAt ?? Date()
    r.semanticFingerprint = ReceiptEngine.fingerprint(r)
    next.receipts?[ri] = r

    if !(next.orderList[oi].evidenceReceiptIDs.contains(receiptID)) {
      next.orders?[oi].evidenceReceiptIDs.append(receiptID)
    }
    if next.history[pi].receiptID != receiptID {
      var ids = next.history[pi].evidenceIDs ?? []
      if !ids.contains(receiptID) { ids.append(receiptID) }
      next.history[pi].evidenceIDs = ids
    }
    try next.validate()
    self = next
  }
}
