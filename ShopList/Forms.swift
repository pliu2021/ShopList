import SwiftUI

struct Editor: View {
  var model: Model
  @State var item: Item
  @Environment(\.dismiss) var dismiss
  @State private var remove = false
  var body: some View {
    Form {
      SpokenField(L("name"), text: $item.name)
      HStack {
        SpokenField(L("quantity"), text: $item.quantity).keyboardType(.decimalPad)
        SpokenField(L("unit"), text: $item.unit)
      }
      if !item.quantity.isEmpty && item.quantity.amount == nil { Text(L("invalid")) }
      DisclosureGroup(L("details")) {
        SpokenField(L("brand"), text: $item.brand)
        SpokenField(L("store"), text: $item.store)
        HStack {
          SpokenField(L("category"), text: $item.category)
          if !model.book.categories.isEmpty {
            Menu(L("choose")) {
              ForEach(model.book.categories, id: \.self) { c in Button(c) { item.category = c } }
            }
          }
        }
        SpokenField(L("note"), text: $item.note)
      }
      Button(L("delete"), role: .destructive) { remove = true }
    }.navigationTitle(L("edit")).navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button(L("save")) {
            item.name = item.name.clean
            item.store = item.store.clean
            item.category = item.category.clean
            item.unit = item.unit.clean
            if model.update({ try $0.save(item) }) { dismiss() }
          }.disabled(!item.valid)
        }
      }
      .alert(item.summary, isPresented: $remove) {
        Button(L("delete"), role: .destructive) {
          if model.update({ $0.items.removeAll { $0.id == item.id } }) { dismiss() }
        }
        Button(L("cancel"), role: .cancel) {}
      } message: {
        Text(L("keepHistory"))
      }
  }
}

struct TransactionForm: View {
  var model: Model
  @State var sale: Purchase
  var editing: Bool = false
  @State private var cancel = false
  @State private var currencyText: String
  @State private var totalText: String
  @State private var receiptDetail: UUID?
  @Environment(\.dismiss) var dismiss

  init(model: Model, sale: Purchase, editing: Bool = false) {
    self.model = model
    _sale = State(initialValue: sale)
    self.editing = editing
    _currencyText = State(initialValue: sale.currency ?? "")
    _totalText = State(
      initialValue: sale.totalMinor.map { Money.string(minor: $0, currency: sale.currency ?? "EUR") } ?? "")
  }

  var financialsValid: Bool {
    let c = currencyText.clean.uppercased()
    if !c.isEmpty, !Money.validCurrency(c) { return false }
    if c.isEmpty, !totalText.clean.isEmpty { return false }
    if !totalText.clean.isEmpty {
      guard let m = Money.minor(totalText, currency: c.isEmpty ? "EUR" : c), m >= 0 else { return false }
    }
    return true
  }

  var valid: Bool {
    guard financialsValid else { return false }
    return sale.lines.allSatisfy { line in
      guard line.valid else { return false }
      if !line.quantity.isEmpty { return true }
      if editing {
        return model.book.history.first { $0.id == sale.id }?.lines.first { $0.id == line.id }?
          .quantity.isEmpty == true
      }
      return model.book.items.first { $0.id == line.id }?.quantity.isEmpty == true
    }
  }
  var body: some View {
    Form {
      SpokenField(L("store"), text: $sale.store)
      DatePicker(L("date"), selection: $sale.date, in: ...Date())
      Section(L("receipt.moneyFields")) {
        HStack {
          TextField(L("receipt.currency"), text: $currencyText).textInputAutocapitalization(.characters)
            .onChange(of: currencyText) { _, new in
              currencyText = String(new.uppercased().prefix(3))
            }
          TextField(L("receipt.declaredTotal"), text: $totalText).keyboardType(.decimalPad)
        }
        if !financialsValid { Text(L("receipt.invalidAmount")).font(.caption).foregroundStyle(.red) }
        if let r = sale.refundMinor {
          Text(L("order.refundedTotal") + ": " + Money.string(minor: r, currency: currencyText.isEmpty ? "EUR" : currencyText))
            .font(.caption).foregroundStyle(.secondary)
        }
        if let linked = model.book.linkedReceipts(for: sale).first {
          Button(L("receipt.viewLinkedReceipt")) { receiptDetail = linked.id }
        }
      }
      Section(L("actual")) {
        ForEach($sale.lines) { $line in
          VStack(alignment: .leading) {
            Text([line.name, line.brand].filter { !$0.isEmpty }.joined(separator: " · "))
            HStack {
              SpokenField(L("quantity"), text: $line.quantity).keyboardType(.decimalPad)
                .textFieldStyle(.roundedBorder)
              Text(line.unit)
            }
          }
        }
        if !valid { Text(L("invalid")) }
      }
      Text(L("missing")).foregroundStyle(.secondary)
      Button(L(editing ? "save" : "confirm")) { commit() }.disabled(!valid)
      if editing { Button(L("void"), role: .destructive) { cancel = true } }
    }.navigationTitle(L(editing ? "edit" : "checkout")).navigationBarTitleDisplayMode(.inline)
      .sheet(item: Binding(
        get: { receiptDetail.map { SheetID(id: $0) } }, set: { receiptDetail = $0?.id })
      ) { target in
        ReceiptDetailView(model: model, receiptID: target.id)
      }
      .alert(L("void"), isPresented: $cancel) {
        Button(L("void"), role: .destructive) {
          if var original = model.book.history.first(where: { $0.id == sale.id }) {
            original.voided = true
            if model.update({ try $0.correct(original) }) { dismiss() }
          }
        }
        Button(L("cancel"), role: .cancel) {}
      } message: {
        Text(L("recalc") + "\n" + sale.lines.map(\.name).joined(separator: ", "))
      }
  }
  func commit() {
    var updated = sale
    let c = currencyText.clean.uppercased()
    updated.currency = c.isEmpty ? nil : c
    updated.totalMinor = totalText.clean.isEmpty
      ? nil : Money.minor(totalText, currency: c.isEmpty ? "EUR" : c).map { abs($0) }
    if model.update({ book in
      if editing { try book.correct(updated) } else { try book.checkout(updated) }
    }) {
      dismiss()
    }
  }
}
struct History: View {
  var model: Model
  @State private var query = ""
  @State private var currencyFilter = ""

  var currencies: [String] {
    Array(Set(model.book.history.compactMap(\.currency).filter { !$0.isEmpty })).sorted()
  }

  var monthSummary: SpendSummary {
    ReceiptEngine.spendSummary(for: model.book, inMonthOf: Date())
  }

  var body: some View {
    List {
      Section {
        if monthSummary.currencies.isEmpty && monthSummary.purchasesWithoutCurrency == 0 {
          Text(L("receipt.monthNoSpend")).font(.caption).foregroundStyle(.secondary)
        }
        ForEach(monthSummary.currencies, id: \.currency) { item in
          HStack {
            Text(item.currency).font(.callout.weight(.medium))
            Spacer()
            Text(Money.label(minor: item.netMinor, currency: item.currency)).font(.callout)
          }
          if item.missingCount > 0 {
            Text(L("receipt.missingCount") + " \(item.missingCount)")
              .font(.caption).foregroundStyle(.secondary)
          }
        }
        if monthSummary.purchasesWithoutCurrency > 0 {
          Text(L("receipt.noCurrencyCount") + " \(monthSummary.purchasesWithoutCurrency)")
            .font(.caption).foregroundStyle(.secondary)
        }
      } header: {
        Text(L("receipt.monthNet"))
      } footer: {
        Text(L("receipt.spendFooter"))
      }

      if !currencies.isEmpty {
        Picker(L("receipt.filterCurrency"), selection: $currencyFilter) {
          Text(L("all")).tag("")
          ForEach(currencies, id: \.self) { Text($0).tag($0) }
        }
      }

      ForEach(model.book.history.filter { !$0.voided }.sorted { $0.date > $1.date }) { p in
        let detail = p.lines.map(\.summary).joined(separator: ", ")
        let title = p.date.formatted() + " " + p.store
        let currencyOK = currencyFilter.isEmpty || p.currency == currencyFilter
        if currencyOK && (query.isEmpty || (title + " " + detail).localizedCaseInsensitiveContains(query)) {
          NavigationLink {
            TransactionForm(model: model, sale: p, editing: true)
          } label: {
            VStack(alignment: .leading, spacing: 4) {
              HStack {
                Text(title).font(.headline)
                Spacer()
                if p.receiptID != nil || (p.evidenceIDs?.isEmpty == false) || p.source == "receipt" {
                  Image(systemName: "doc.text").foregroundStyle(.secondary)
                }
              }
              Text(detail)
              HStack {
                if let net = p.netSpendMinor, let c = p.currency {
                  Text(Money.label(minor: net, currency: c)).font(.caption).fontWeight(.medium)
                  if let r = p.refundMinor, r > 0 {
                    Text("(" + L("order.refundedTotal") + " " + Money.string(minor: r, currency: c) + ")")
                      .font(.caption2).foregroundStyle(.secondary)
                  }
                } else {
                  Text(L("missing")).font(.caption).foregroundStyle(.secondary)
                }
                if p.source == "order" {
                  Text("· " + L("order.platform")).font(.caption2).foregroundStyle(.secondary)
                }
              }
            }
          }
        }
      }
    }.navigationTitle(L("history"))
      .safeAreaInset(edge: .top) {
        if !model.book.history.isEmpty {
          SpokenField(L("search"), text: $query).textFieldStyle(.roundedBorder).padding(.horizontal)
        }
      }
      .overlay {
        if !model.book.history.contains(where: { !$0.voided }) {
          ContentUnavailableView(L("noHistory"), systemImage: "clock")
        }
      }
  }
}
struct Sharing: View {
  var rows: [Item]
  @State private var selection: Set<UUID> = []
  var preview: String {
    rows.filter { selection.contains($0.id) }.map(\.summary).joined(separator: "\n")
  }
  var body: some View {
    List {
      ForEach(rows) { item in
        Button {
          if !selection.insert(item.id).inserted { selection.remove(item.id) }
        } label: {
          Label(
            item.summary,
            systemImage: selection.contains(item.id) ? "checkmark.circle.fill" : "circle"
          ).frame(minHeight: 44)
        }
      }
      if !selection.isEmpty {
        Section(L("preview")) {
          Text(preview)
          ShareLink(item: preview) { Label(L("share"), systemImage: "square.and.arrow.up") }
        }
      }
    }.navigationTitle(L("share"))
  }
}
