import SwiftUI

struct BasketPlanner: View {
  @Bindable var model: Model
  @Environment(\.dismiss) private var dismiss
  @State private var date = Date()
  @State private var currency = "EUR"
  @State private var selected = Set<UUID>()
  @State private var editing: BasketDemand?
  @State private var results: [BasketOption] = []
  @State private var computed = false
  var demands: [BasketDemand] { model.book.basketDemands }
  var visibleQuotes: [BasketQuote] {
    model.book.quoteList.filter { q in demands.contains { $0.id == q.demandID } }
  }
  var body: some View {
    List {
      Section {
        DatePicker(L("decision.needBy"), selection: $date, displayedComponents: .date)
        Picker(L("decision.currency"), selection: $currency) {
          ForEach(Money.currencies, id: \.self) { Text($0).tag($0) }
        }
      } footer: { Text(L("decision.help")) }
      Section(L("decision.choose")) {
        if demands.isEmpty { Text(L("decision.needQuantity")).foregroundStyle(.secondary) }
        ForEach(demands) { demand in
          HStack {
            Button {
              if selected.contains(demand.id) { selected.remove(demand.id) }
              else if selected.count < 12 { selected.insert(demand.id) }
            } label: {
              Label(demand.name + " " + demand.quantity.description + " " + demand.unit,
                systemImage: selected.contains(demand.id) ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(.primary)
            }.buttonStyle(.borderless)
            Spacer()
            Button { editing = demand } label: {
              Image(systemName: "plus.circle").font(.title3)
            }.buttonStyle(.borderless).accessibilityLabel(L("decision.addQuote") + " " + demand.name)
          }
          ForEach(visibleQuotes.filter { $0.demandID == demand.id && $0.currency == currency }) { q in
            HStack {
              VStack(alignment: .leading) {
                Text(q.seller + " · " + money(q.packageMinor, q.currency))
                Text(q.packageQuantity.description + " " + q.packageUnit + " · " +
                  (q.inStore ? L("decision.inStore") : L("decision.online")))
                  .font(.caption).foregroundStyle(.secondary)
                Text(L("decision.delivery") + ": " + (q.shippingMinor.map { money($0, q.currency) } ?? L("decision.unknown")))
                  .font(.caption).foregroundStyle(.secondary)
                Text(q.recordedAt, style: .date).font(.caption).foregroundStyle(.secondary)
              }
              Spacer()
              Button(role: .destructive) {
                model.update { $0.basketQuotes = $0.quoteList.filter { $0.id != q.id } }
              } label: { Image(systemName: "trash") }
                .buttonStyle(.borderless).accessibilityLabel(L("delete"))
            }
          }
        }
      }
      Section {
        Button(L("decision.compare")) {
          results = BasketComparison.compare(demands: demands.filter { selected.contains($0.id) },
            quotes: visibleQuotes, needBy: ShoppingDay(date, zone: .current), currency: currency)
          computed = true
        }.disabled(selected.isEmpty)
        if computed && results.isEmpty { Text(L("decision.noOptions")).foregroundStyle(.secondary) }
        ForEach(Array(results.prefix(8).enumerated()), id: \.offset) { _, result in
          VStack(alignment: .leading, spacing: 5) {
            if let total = result.totalMinor {
              Text(money(total, result.currency)).font(.title2.monospacedDigit())
            } else {
              Text(money(result.productsMinor, result.currency) + " + " + L("decision.unknownShipping"))
                .font(.headline)
            }
            if !result.arrivalConfirmed { Label(L("decision.unknownArrival"), systemImage: "exclamationmark.triangle").font(.caption) }
            ForEach(result.quotes) { q in
              Text((demands.first { $0.id == q.demandID }?.name ?? "") + " · " + q.seller + " × \(result.packages[q.id] ?? 0)")
                .font(.subheadline)
            }
          }
        }
      } footer: { Text(L("decision.resultsHelp")) }
    }.navigationTitle(L("decision.title"))
      .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("close")) { dismiss() } } }
      .sheet(item: $editing) { demand in
        NavigationStack { QuoteEditor(model: model, demand: demand, currency: currency) }
      }
      .onChange(of: model.book) { _, _ in
        selected = selected.intersection(Set(demands.map(\.id)))
        computed = false; results = []
      }
      .onChange(of: selected) { _, _ in computed = false; results = [] }
      .onChange(of: currency) { _, _ in computed = false; results = [] }
      .onChange(of: date) { _, _ in computed = false; results = [] }
  }
  func money(_ minor: Int64, _ currency: String) -> String {
    let divisor = (0..<Money.exponent(currency)).reduce(Decimal(1)) { value, _ in value * 10 }
    return (Decimal(minor) / divisor).formatted(.currency(code: currency))
  }
}

struct QuoteEditor: View {
  @Bindable var model: Model
  let demand: BasketDemand
  let currency: String
  @Environment(\.dismiss) private var dismiss
  @State private var seller = ""
  @State private var package = "1"
  @State private var unit = ""
  @State private var price = ""
  @State private var inStore = true
  @State private var shippingKnown = false
  @State private var shipping = ""
  @State private var arrivalKnown = false
  @State private var arrival = Date()
  var quote: BasketQuote? {
    guard !seller.clean.isEmpty, let amount = package.amount,
      let priceMinor = Money.minor(price, currency: currency), priceMinor >= 0,
      let (_, dimension) = BasketComparison.normalized(amount, unit: unit),
      BasketComparison.normalized(demand.quantity, unit: demand.unit)?.1 == dimension
    else { return nil }
    let fee = inStore ? Int64(0) : (shippingKnown ? Money.minor(shipping, currency: currency) : nil)
    if !inStore && shippingKnown && fee == nil { return nil }
    let q = BasketQuote(demandID: demand.id, seller: seller.clean, currency: currency,
      packageQuantity: amount, packageUnit: unit.clean, packageMinor: priceMinor,
      shippingMinor: fee, arrivesBy: !inStore && arrivalKnown ? ShoppingDay(arrival, zone: .current) : nil,
      inStore: inStore)
    return q.valid ? q : nil
  }
  var body: some View {
    Form {
      Section {
        TextField(L("decision.seller"), text: $seller)
        TextField(L("decision.packQty"), text: $package).keyboardType(.decimalPad)
        TextField(L("decision.packUnit"), text: $unit)
        TextField(L("decision.price") + " " + currency, text: $price).keyboardType(.decimalPad)
        Toggle(L("decision.inStore"), isOn: $inStore)
        if !inStore {
          Toggle(L("decision.shippingKnown"), isOn: $shippingKnown)
          if shippingKnown { TextField(L("decision.delivery"), text: $shipping).keyboardType(.decimalPad) }
          Toggle(L("decision.arrivalKnown"), isOn: $arrivalKnown)
          if arrivalKnown { DatePicker(L("decision.arrival"), selection: $arrival, displayedComponents: .date) }
        }
      } footer: { Text(L("decision.quoteHelp")) }
    }.navigationTitle(demand.name).onAppear { if unit.isEmpty { unit = demand.unit } }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(L("close")) { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button(L("save")) {
            if let q = quote, model.update({ try $0.saveQuote(q) }) { dismiss() }
          }.disabled(quote == nil)
        }
      }
  }
}
