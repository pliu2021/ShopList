import SwiftUI
import UniformTypeIdentifiers

private struct OrderSheetTarget: Identifiable {
  enum Kind { case createManual, createPasted, detail }
  let id = UUID()
  let kind: Kind
  var draft: OrderImportInput?
  var orderID: UUID?
}

private struct URLPreview: Identifiable {
  let id = UUID()
  let url: URL
}

private func decimalString(_ value: Decimal) -> String {
  value.description.replacingOccurrences(of: ",", with: ".")
}

struct OrdersView: View {
  var model: Model
  @State private var target: OrderSheetTarget?
  @State private var showPaste = false

  var orders: [OnlineOrder] {
    model.book.orderList.sorted { $0.updatedAt > $1.updatedAt }
  }

  var body: some View {
    List {
      Section {
        Button { target = OrderSheetTarget(kind: .createManual) } label: {
          Label(L("order.manualCreate"), systemImage: "square.and.pencil").frame(minHeight: 44)
        }
        Button { showPaste = true } label: {
          Label(L("order.paste"), systemImage: "text.clipboard").frame(minHeight: 44)
        }
      } footer: {
        Text(L("order.footerHelp"))
      }

      Section(L("order.listTitle")) {
        if orders.isEmpty { Text(L("order.empty")).foregroundStyle(.secondary) }
        ForEach(orders) { order in
          Button { target = OrderSheetTarget(kind: .detail, orderID: order.id) } label: {
            VStack(alignment: .leading, spacing: 4) {
              HStack {
                Text(order.platform + (order.orderNumber.isEmpty ? "" : " · " + order.orderNumber))
                  .font(.headline).foregroundStyle(.primary)
                Spacer()
                if let net = order.netPaidMinor {
                  Text(Money.label(minor: net, currency: order.currency)).font(.subheadline)
                    .foregroundStyle(.primary)
                }
              }
              let inTransit = order.allProgress.reduce(Decimal(0)) { $0 + $1.inTransit }
              let buyNow = order.allProgress.reduce(Decimal(0)) { $0 + $1.buyNow }
              Text(
                L("order.inTransitShort") + " \(decimalString(inTransit)) · "
                  + L("order.buyNowShort") + " \(decimalString(buyNow))"
              ).font(.caption).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading).frame(minHeight: 44)
          }
          .swipeActions {
            if order.purchaseID == nil {
              Button(L("delete"), role: .destructive) { try? model.removeOrderDraft(id: order.id) }
            }
          }
        }
      }
    }
    .navigationTitle(L("orders")).navigationBarTitleDisplayMode(.inline)
    .sheet(item: $target) { t in
      switch t.kind {
      case .createManual:
        OrderEditorSheet(model: model, initial: nil) { _ in }
      case .createPasted:
        OrderEditorSheet(model: model, initial: t.draft) { _ in }
      case .detail:
        if let oid = t.orderID { OrderDetailView(model: model, orderID: oid) }
      }
    }
    .sheet(isPresented: $showPaste) {
      PasteOrderTextSheet { parsed in
        target = OrderSheetTarget(kind: .createPasted, draft: parsed)
      }
    }
  }
}

private struct PasteOrderTextSheet: View {
  let onParsed: (OrderImportInput) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var text = ""
  var body: some View {
    NavigationStack {
      TextEditor(text: $text)
        .navigationTitle(L("order.paste")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button(L("cancel")) { dismiss() } }
          ToolbarItem(placement: .confirmationAction) {
            Button(L("receipt.parseText")) {
              let parsed = OrderTextParser.parse(text)
              dismiss()
              DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { onParsed(parsed) }
            }.disabled(text.clean.isEmpty)
          }
        }
    }
  }
}

private struct OrderEditorSheet: View {
  var model: Model
  let initial: OrderImportInput?
  var onSaved: (UUID) -> Void
  @Environment(\.dismiss) private var dismiss

  @State private var platform: String
  @State private var orderNumber: String
  @State private var currency: String
  @State private var totalText: String
  @State private var lines: [OrderLine]
  @State private var errorText: String?

  init(model: Model, initial: OrderImportInput?, onSaved: @escaping (UUID) -> Void) {
    self.model = model
    self.initial = initial
    self.onSaved = onSaved
    _platform = State(initialValue: initial?.platform ?? "")
    _orderNumber = State(initialValue: initial?.orderNumber ?? "")
    _currency = State(initialValue: initial?.currency ?? "EUR")
    _totalText = State(initialValue: initial?.totalMinor.map { Money.string(minor: $0, currency: initial?.currency ?? "EUR") } ?? "")
    let initLines: [OrderLine] = (initial?.lines ?? []).map {
      OrderLine(
        name: $0.name, productKey: $0.productKey, quantity: $0.quantity, unit: $0.unit,
        unitPriceMinor: $0.unitPriceMinor)
    }
    _lines = State(initialValue: initLines.isEmpty ? [OrderLine(quantity: "")] : initLines)
  }

  var valid: Bool {
    !platform.clean.isEmpty && Money.validCurrency(currency.uppercased()) && !lines.isEmpty
      && lines.allSatisfy(\.valid)
      && (totalText.clean.isEmpty || Money.minor(totalText, currency: currency.uppercased()) != nil)
  }

  var body: some View {
    NavigationStack {
      Form {
        if let errorText { Section { Text(errorText).foregroundStyle(.red).font(.caption) } }
        Section(L("order.platform")) {
          TextField(L("order.platform"), text: $platform)
          TextField(L("order.number"), text: $orderNumber)
          TextField(L("receipt.currency"), text: $currency)
            .textInputAutocapitalization(.characters).autocorrectionDisabled()
          TextField(L("order.quoteTotal"), text: $totalText).keyboardType(.decimalPad)
        }
        Section(L("order.lines")) {
          ForEach($lines) { $line in
            VStack(alignment: .leading, spacing: 4) {
              TextField(L("name"), text: $line.name)
              HStack {
                TextField(L("quantity"), text: $line.quantity).keyboardType(.decimalPad)
                TextField(L("unit"), text: $line.unit)
              }
            }
          }
          .onDelete { lines.remove(atOffsets: $0) }
          Button(L("receipt.addLine")) {
            lines.append(OrderLine(quantity: ""))
          }
          Text(L("order.qtyRequiredHint")).font(.caption).foregroundStyle(.secondary)
        }
      }
      .navigationTitle(L("order.newTitle")).navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(L("cancel")) { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button(L("save")) { save() }.disabled(!valid)
        }
      }
    }
  }

  func save() {
    var cleanLines = lines.map {
      var l = $0
      l.name = l.name.clean
      l.unit = l.unit.clean
      l.quantity = l.quantity.replacingOccurrences(of: ",", with: ".")
      l.productKey = l.productKey.isEmpty ? ProductMemory.resolve(rawName: l.name).productKey : l.productKey
      return l
    }
    if cleanLines.isEmpty { cleanLines = [] }
    let order = OnlineOrder(
      platform: platform.clean, orderNumber: orderNumber.clean, currency: currency.uppercased(),
      lines: cleanLines,
      quoteTotalMinor: totalText.clean.isEmpty ? nil : Money.minor(totalText, currency: currency.uppercased()).map { abs($0) })
    do {
      let oid = try model.saveManualOrder(order)
      onSaved(oid)
      dismiss()
    } catch { errorText = describeReceiptError(error) }
  }
}

struct OrderDetailView: View {
  var model: Model
  let orderID: UUID
  @Environment(\.dismiss) private var dismiss

  @State private var eventSheet: EventSheetKind?
  @State private var showInvoicePicker = false
  @State private var previewURL: URLPreview?
  @State private var purchaseToEdit: Purchase?
  @State private var errorText: String?

  enum EventSheetKind: Identifiable {
    case payment, shipment, delivery, cancellation, physicalReturn, refund
    var id: String { String(describing: self) }
  }

  var order: OnlineOrder? { model.book.orderList.first { $0.id == orderID } }

  var body: some View {
    NavigationStack {
      Group {
        if let order {
          List {
            if let errorText {
              Section { Text(errorText).font(.caption).foregroundStyle(.red) }
            }
            summarySection(order)
            progressSection(order)
            eventsSection(order)
            invoicesSection(order)
            if let pid = order.purchaseID,
              let sale = model.book.history.first(where: { $0.id == pid }) {
              purchaseSection(sale, currency: order.currency)
            }
            if order.purchaseID == nil {
              Section {
                Button(L("order.deleteDraft"), role: .destructive) {
                  _ = try? model.removeOrderDraft(id: order.id)
                  dismiss()
                }
              }
            }
          }
        } else {
          ContentUnavailableView(L("unavailable"), systemImage: "shippingbox")
        }
      }
      .navigationTitle(L("order.detailTitle")).navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("close")) { dismiss() } } }
      .sheet(item: $eventSheet) { kind in
        if let order {
          switch kind {
          case .payment:
            OrderPaymentEventSheet(model: model, order: order)
          case .refund:
            OrderRefundSheet(model: model, order: order)
          case .shipment, .delivery, .cancellation, .physicalReturn:
            OrderQuantityEventSheet(model: model, order: order, kind: kind)
          }
        }
      }
      .fileImporter(isPresented: $showInvoicePicker, allowedContentTypes: [.pdf, .image], allowsMultipleSelection: false) { result in
        guard case .success(let urls) = result, let url = urls.first, let order else { return }
        Task { await attachInvoiceFile(url, to: order) }
      }
      .sheet(item: $previewURL) { box in
        NavigationStack {
          QuickLookPreview(url: box.url)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("close")) { previewURL = nil } } }
        }
      }
      .sheet(item: $purchaseToEdit) { p in
        NavigationStack {
          TransactionForm(model: model, sale: p, editing: true)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("close")) { purchaseToEdit = nil } } }
        }
      }
    }
  }

}

private extension OrderDetailView {
  @ViewBuilder private func summarySection(_ order: OnlineOrder) -> some View {
    Section {
      LabeledContent(L("order.platform"), value: order.platform)
      LabeledContent(L("order.number"), value: order.orderNumber.isEmpty ? "—" : order.orderNumber)
      LabeledContent(L("receipt.currency"), value: order.currency)
      let netLabel = order.netPaidMinor.map { Money.label(minor: $0, currency: order.currency) } ?? L("missing")
      LabeledContent(L("order.netPaid"), value: netLabel)
      if order.totalRefundedMinor > 0 {
        LabeledContent(
          L("order.refundedTotal"),
          value: Money.label(minor: order.totalRefundedMinor, currency: order.currency))
      }
      if let q = order.quoteTotalMinor {
        LabeledContent(L("order.quoteTotal"), value: Money.label(minor: q, currency: order.currency))
      }
    }
  }

  @ViewBuilder private func progressSection(_ order: OnlineOrder) -> some View {
    Section(L("order.progress")) {
      ForEach(order.allProgress, id: \.line.id) { p in
        let targetQty = decimalString(p.line.quantity.amount ?? 0)
        let line1 = "\(L("order.targetLabel")) \(targetQty) · \(L("order.paidLabel")) \(decimalString(p.paid)) · \(L("order.receivedLabel")) \(decimalString(p.received))"
        let inTransitText = "\(L("order.inTransitShort")) \(decimalString(p.inTransit))"
        let buyText = "\(L("order.buyNowShort")) \(decimalString(p.buyNow))"
        VStack(alignment: .leading, spacing: 4) {
          Text(p.line.name).font(.headline)
          Text(line1).font(.caption).foregroundStyle(.secondary)
          HStack(spacing: 12) {
            Text(inTransitText).foregroundStyle(p.inTransit > 0 ? Color.teal : Color.secondary)
            Text(buyText)
              .fontWeight(p.buyNow > 0 ? .semibold : .regular)
              .foregroundStyle(p.buyNow > 0 ? Color.orange : Color.secondary)
          }.font(.caption)
          if p.cancelled > 0 || p.returnedPhysical > 0 || p.shipped > 0 {
            let detail = "\(L("order.shippedLabel")) \(decimalString(p.shipped)) · \(L("order.cancelledLabel")) \(decimalString(p.cancelled)) · \(L("order.returnedLabel")) \(decimalString(p.returnedPhysical))"
            Text(detail).font(.caption2).foregroundStyle(.secondary)
          }
        }.padding(.vertical, 2)
      }
    }
  }

  @ViewBuilder private func eventsSection(_ order: OnlineOrder) -> some View {
    Section {
      Button { eventSheet = .payment } label: {
        Label(order.purchaseID == nil ? L("order.recordPayment") : L("order.extraPayment"), systemImage: "creditcard")
      }
      Button { eventSheet = .shipment } label: {
        Label(L("order.shipment"), systemImage: "shippingbox")
      }
      Button { eventSheet = .delivery } label: {
        Label(L("order.delivery"), systemImage: "house")
      }
      Button { eventSheet = .cancellation } label: {
        Label(L("order.cancellation"), systemImage: "xmark.circle")
      }
      Button { eventSheet = .refund } label: {
        Label(L("order.refundMoney"), systemImage: "arrow.uturn.left.circle")
      }
      Button { eventSheet = .physicalReturn } label: {
        Label(L("order.physicalReturn"), systemImage: "arrow.uturn.right.square")
      }
    } header: {
      Text(L("order.events"))
    } footer: {
      Text(L("order.eventsFooter"))
    }
  }

  @ViewBuilder private func invoicesSection(_ order: OnlineOrder) -> some View {
    Section {
      Button { showInvoicePicker = true } label: {
        Label(L("order.attachInvoice"), systemImage: "doc.badge.plus")
      }.disabled(order.purchaseID == nil)
      let linked = model.book.receiptList.filter { order.evidenceReceiptIDs.contains($0.id) }
      ForEach(linked) { r in
        Button {
          if let url = ReceiptAssetStore.url(for: r.assetName, createDirectory: false) {
            previewURL = URLPreview(url: url)
          }
        } label: {
          Label(r.store.isEmpty ? L("receipt.original") : r.store, systemImage: "doc.text")
        }.disabled(r.assetName.isEmpty)
      }
    } header: {
      Text(L("order.invoices"))
    } footer: {
      Text(order.purchaseID == nil ? L("order.invoiceNeedPayment") : L("order.invoiceFooter"))
    }
  }

  @ViewBuilder private func purchaseSection(_ sale: Purchase, currency: String) -> some View {
    Section {
      Button(L("receipt.viewPurchase")) { purchaseToEdit = sale }
      if sale.refundMinor != nil || sale.totalMinor != nil {
        Text(moneyText(sale.netSpendMinor, currency: sale.currency ?? currency))
          .font(.caption).foregroundStyle(.secondary)
      }
    }
  }

  func attachInvoiceFile(_ url: URL, to order: OnlineOrder) async {
    do {
      let raw = try await Task.detached(priority: .userInitiated) {
        try ReceiptMedia.readImportedFile(url)
      }.value
      let pdf = ReceiptMedia.isPDF(raw, url: url)
      let assetData: Data
      let ext: String
      if pdf {
        assetData = raw; ext = "pdf"
      } else {
        guard let cg = ReceiptMedia.downsampledImage(data: raw, maxDimension: 2400) else {
          throw ReceiptInputError.unsupportedFile
        }
        assetData = ReceiptMedia.compressJPEG(cg); ext = "jpg"
      }
      guard let purchaseID = order.purchaseID,
        let purchase = model.book.history.first(where: { $0.id == purchaseID })
      else { throw ListError.stale }

      var r = ReceiptRecord()
      r.store = order.platform
      r.currency = order.currency
      r.purchasedAt = purchase.date
      r.datePrecision = "date"
      r.declaredTotalMinor = purchase.totalMinor
      r.contentHash = assetData.sha256Hex
      r.lines = order.lines.map { line in
        ReceiptLine(
          rawText: line.name, kind: .product, name: line.name, canonicalName: line.name,
          quantity: line.quantity, unit: line.unit, amountMinor: line.unitPriceMinor,
          productKey: line.productKey)
      }
      let assetName = "\(r.id.uuidString).\(ext)"
      _ = try await Task.detached(priority: .userInitiated) {
        try ReceiptAssetStore.save(assetData, name: assetName)
      }.value
      r.assetName = assetName
      r.assetKind = ext
      r.assetSHA256 = assetData.sha256Hex
      r.assetByteCount = assetData.count
      r.keepAsset = true
      do {
        try model.saveReceiptDraft(r)
        try model.attachEvidenceToOrder(receiptID: r.id, orderID: order.id)
      } catch {
        ReceiptAssetStore.delete(assetName)
        throw error
      }
      errorText = nil
    } catch {
      errorText = describeReceiptError(error)
    }
  }
}

private struct OrderPaymentEventSheet: View {
  var model: Model
  let order: OnlineOrder
  @Environment(\.dismiss) private var dismiss

  @State private var totalText: String
  @State private var quantities: [String]
  @State private var errorText: String?

  init(model: Model, order: OnlineOrder) {
    self.model = model
    self.order = order
    _totalText = State(initialValue: order.totalPaidMinor.map { Money.string(minor: $0, currency: order.currency) } ?? "")
    _quantities = State(initialValue: order.lines.map(\.quantity))
  }

  var body: some View {
    NavigationStack {
      Form {
        if let errorText { Section { Text(errorText).foregroundStyle(.red).font(.caption) } }
        Section(L("order.paidAmount")) {
          TextField(L("receipt.amount"), text: $totalText).keyboardType(.decimalPad)
          Text(order.currency).font(.caption).foregroundStyle(.secondary)
        }
        Section(L("order.paidLines")) {
          ForEach(order.lines.indices, id: \.self) { i in
            HStack {
              Text(order.lines[i].name)
              Spacer()
              TextField(L("quantity"), text: $quantities[i]).keyboardType(.decimalPad).frame(width: 90)
              Text(order.lines[i].unit).foregroundStyle(.secondary)
            }
          }
        }
      }
      .navigationTitle(L("order.recordPayment")).navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(L("cancel")) { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button(L("confirm")) { save() }.disabled(!valid)
        }
      }
    }
  }

  var valid: Bool {
    !totalText.clean.isEmpty && Money.minor(totalText, currency: order.currency) != nil
      && quantities.allSatisfy { $0.amount != nil }
  }

  func save() {
    let key = order.payments.isEmpty
      ? "payment:" + ProductMemory.normalize(order.platform) + ":" + order.orderNumber.key
      : "payment-extra:" + UUID().uuidString
    var input = OrderImportInput(
      role: .payment, platform: order.platform, orderNumber: order.orderNumber,
      currency: order.currency, totalMinor: Money.minor(totalText, currency: order.currency).map { abs($0) },
      eventKey: key)
    input.lines = zip(order.lines, quantities).map { line, q in
      OrderImportLine(
        name: line.name, quantity: q, unit: line.unit,
        unitPriceMinor: line.unitPriceMinor, productKey: line.productKey, orderLineID: line.id)
    }
    do {
      _ = try model.applyOrder(input)
      dismiss()
    } catch { errorText = describeReceiptError(error) }
  }
}

private struct OrderQuantityEventSheet: View {
  var model: Model
  let order: OnlineOrder
  let kind: OrderDetailView.EventSheetKind
  @Environment(\.dismiss) private var dismiss

  @State private var eventRef: String
  @State private var quantities: [String]
  @State private var errorText: String?

  init(model: Model, order: OnlineOrder, kind: OrderDetailView.EventSheetKind) {
    self.model = model
    self.order = order
    self.kind = kind
    _eventRef = State(initialValue: "EV-" + UUID().uuidString.prefix(8).uppercased())
    _quantities = State(initialValue: order.lines.map { _ in "" })
  }

  var title: String {
    switch kind {
    case .shipment: return L("order.shipment")
    case .delivery: return L("order.delivery")
    case .cancellation: return L("order.cancellation")
    default: return L("order.physicalReturn")
    }
  }

  var role: OrderImportRole {
    switch kind {
    case .shipment: return .shipment
    case .delivery: return .delivery
    case .cancellation: return .cancellation
    default: return .physicalReturn
    }
  }

  var isPackageRole: Bool { kind == .shipment || kind == .delivery }

  var body: some View {
    NavigationStack {
      Form {
        if let errorText { Section { Text(errorText).foregroundStyle(.red).font(.caption) } }
        Section {
          TextField(isPackageRole ? L("order.packageRef") : L("order.eventRef"), text: $eventRef)
          Text(L("order.eventRefHint")).font(.caption).foregroundStyle(.secondary)
        }
        Section(L("quantity")) {
          ForEach(order.lines.indices, id: \.self) { i in
            HStack {
              Text(order.lines[i].name)
              Spacer()
              TextField("0", text: $quantities[i]).keyboardType(.decimalPad).frame(width: 90)
              Text(order.lines[i].unit).foregroundStyle(.secondary)
            }
          }
        }
      }
      .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(L("cancel")) { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button(L("save")) { save() }.disabled(!valid)
        }
      }
    }
  }

  var valid: Bool {
    !eventRef.clean.isEmpty && quantities.contains { $0.amount != nil }
      && quantities.allSatisfy { $0.isEmpty || $0.amount != nil }
  }

  func save() {
    var input = OrderImportInput(
      role: role, platform: order.platform, orderNumber: order.orderNumber, currency: order.currency,
      eventKey: eventRef.clean, packageID: isPackageRole ? eventRef.clean : "")
    input.lines = zip(order.lines, quantities).compactMap { line, q in
      guard q.amount != nil else { return nil }
      return OrderImportLine(
        name: line.name, quantity: q, unit: line.unit, productKey: line.productKey,
        orderLineID: line.id)
    }
    do {
      _ = try model.applyOrder(input)
      dismiss()
    } catch { errorText = describeReceiptError(error) }
  }
}

private struct OrderRefundSheet: View {
  var model: Model
  let order: OnlineOrder
  @Environment(\.dismiss) private var dismiss
  @State private var amountText = ""
  @State private var refText: String
  @State private var errorText: String?

  init(model: Model, order: OnlineOrder) {
    self.model = model
    self.order = order
    _refText = State(initialValue: "REF-" + UUID().uuidString.prefix(8).uppercased())
  }

  var valid: Bool {
    !refText.clean.isEmpty && Money.minor(amountText, currency: order.currency).map { $0 > 0 } == true
  }

  var body: some View {
    NavigationStack {
      Form {
        if let errorText { Section { Text(errorText).foregroundStyle(.red).font(.caption) } }
        Section {
          TextField(L("receipt.amount"), text: $amountText).keyboardType(.decimalPad)
          TextField(L("order.eventRef"), text: $refText)
        } footer: {
          Text(L("order.refundHint"))
        }
      }
      .navigationTitle(L("order.refundMoney")).navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(L("cancel")) { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button(L("confirm")) {
            var input = OrderImportInput(
              role: .refund, platform: order.platform, orderNumber: order.orderNumber,
              currency: order.currency,
              totalMinor: Money.minor(amountText, currency: order.currency).map { abs($0) },
              eventKey: refText.clean)
            input.lines = []
            do { _ = try model.applyOrder(input); dismiss() }
            catch { errorText = describeReceiptError(error) }
          }.disabled(!valid)
        }
      }
    }
  }
}
