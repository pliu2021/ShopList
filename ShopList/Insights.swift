import SwiftUI

struct InsightsView: View {
  @Bindable var model: Model
  @Environment(\.scenePhase) private var scenePhase
  @State private var now = Date()
  @State private var selected: PurchasePrediction?
  @State private var pauseStart = Date()
  @State private var pauseEnd = Date()
  @State private var showTravel = false
  @State private var showPrices = false
  @State private var showBasket = false
  @State private var draftPlan: ShoppingPlan?

  var forecasts: [PurchasePrediction] { ShoppingPrediction.predictions(in: model.book, now: now) }
  var body: some View {
    List {
      let predictions = forecasts
      let due = predictions.filter(\.due)
      Section {
        if due.isEmpty {
          Text(L("insights.none")).foregroundStyle(.secondary)
        } else {
          ForEach(due) { prediction in predictionRow(prediction) }
        }
      } header: { Text(L("insights.due")) } footer: { Text(L("insights.disclaimer")) }
      let others = predictions.filter { !$0.due }
      if !others.isEmpty {
        Section(L("insights.other")) {
          ForEach(others) { prediction in predictionRow(prediction) }
        }
      }
      let rhythms = ShoppingPrediction.stores(in: model.book, now: now)
      if !rhythms.isEmpty {
        Section(L("decision.rhythms")) {
          ForEach(rhythms) { rhythm in
            VStack(alignment: .leading, spacing: 4) {
              Text(rhythm.store).font(.headline)
              if let expected = rhythm.nextDay, let cycle = rhythm.cycle {
                Text(L("insights.cycle") + " \(cycle) " + L("insights.days") + " · " +
                  expected.date(in: .current).formatted(date: .abbreviated, time: .omitted))
                .font(.caption).foregroundStyle(.secondary)
              } else { Text(L("insights.reason.insufficient")).font(.caption).foregroundStyle(.secondary) }
              Text("\(rhythm.regularDays.count) " + L("decision.regularVisits")).font(.caption).foregroundStyle(.secondary)
              Button(L("reminder.new")) {
                let target = rhythm.nextDay?.date(in: .current).addingTimeInterval(17 * 3600) ?? Date().addingTimeInterval(3600)
                draftPlan = ShoppingPlan(store: rhythm.store, plannedAt: max(target, Date().addingTimeInterval(3600)))
              }.buttonStyle(.borderless)
            }
          }
        }
      }
      Section(L("insights.management")) {
        Button { showTravel = true } label: {
          Label(L("insights.travel"), systemImage: "airplane")
        }
        Button { showBasket = true } label: { Label(L("decision.title"), systemImage: "cart.badge.questionmark") }
        Button { showPrices = true } label: {
          Label(L("insights.prices"), systemImage: "chart.bar.xaxis")
        }
      }
    }
    .navigationTitle(L("insights.title"))
    .onChange(of: scenePhase) { _, value in if value == .active { now = Date() } }
    .onChange(of: model.book) { _, _ in now = Date() }
    .sheet(item: $selected) { prediction in
      NavigationStack { PredictionPreferences(model: model, prediction: prediction) }
    }
    .sheet(isPresented: $showTravel) {
      NavigationStack { TravelPausesView(model: model, start: pauseStart, end: pauseEnd) }
    }
    .sheet(item: $draftPlan) { plan in NavigationStack { PlanEditor(model: model, plan: plan) } }
    .sheet(isPresented: $showBasket) { NavigationStack { BasketPlanner(model: model) } }
    .sheet(isPresented: $showPrices) {
      NavigationStack { PriceHistoryView(book: model.book) }
    }
  }
  @ViewBuilder func predictionRow(_ prediction: PurchasePrediction) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Button { selected = prediction } label: {
        HStack {
          VStack(alignment: .leading, spacing: 4) {
            Text(prediction.name).font(.headline).foregroundStyle(.primary)
            if let next = prediction.nextDay, let cycle = prediction.cycle {
              Text(L("insights.cycle") + " \(cycle) " + L("insights.days") + " · " +
                next.date(in: .current).formatted(date: .abbreviated, time: .omitted))
                .font(.subheadline).foregroundStyle(.secondary)
            }
            Text(L("insights.reason." + prediction.reason.rawValue))
              .font(.caption).foregroundStyle(.secondary)
            if !prediction.purchaseDays.isEmpty {
              Text("\(prediction.purchaseDays.count) " + L("insights.sampleDays") + " · " +
                L("insights.confidence." + prediction.confidence.rawValue))
                .font(.caption).foregroundStyle(.secondary)
            }
            if let estimate = prediction.quantityEstimate {
              Text(L("decision.observed") + " " + estimate.observedQuantity.description + " " + estimate.unit + " · " +
                estimate.observedDay.date(in: .current).formatted(date: .abbreviated, time: .omitted))
                .font(.caption).foregroundStyle(.secondary)
              Text(L("decision.estimate") + " " + estimate.exhaustion.date(in: .current).formatted(date: .abbreviated, time: .omitted))
                .font(.caption).foregroundStyle(.secondary)
            }
            if !prediction.store.isEmpty { Text(prediction.store).font(.caption).foregroundStyle(.secondary) }
          }
          Spacer()
          Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
        }
      }.buttonStyle(.plain)
      if prediction.due {
        Button {
          model.update { book in
            guard !book.visible.contains(where: {
              ShoppingPrediction.identity($0.name, store: $0.store, aliases: book.aliasList)?.key == prediction.key
            }) else { return }
            try book.save(Item(name: prediction.name, category: prediction.category, store: prediction.store))
          }
        } label: { Label(L("insights.add"), systemImage: "plus.circle") }
          .buttonStyle(.borderless)
      }
    }
    .accessibilityElement(children: .contain)
  }
}

struct PredictionPreferences: View {
  @Bindable var model: Model
  let prediction: PurchasePrediction
  @Environment(\.dismiss) private var dismiss
  @State private var preference: ProductPreference
  @State private var manual: Bool
  @State private var cycle: Int
  @State private var snoozed: Bool
  @State private var snooze: Date
  @State private var stockQuantity = ""
  @State private var stockUnit = ""
  @State private var regularConsumption = false
  init(model: Model, prediction: PurchasePrediction) {
    self.model = model
    self.prediction = prediction
    let pref = model.book.preferenceList.first { $0.key == prediction.key }
      ?? ProductPreference(key: prediction.key, name: prediction.name)
    _preference = State(initialValue: pref)
    _manual = State(initialValue: pref.manualCycle != nil)
    _cycle = State(initialValue: min(3650, max(1, pref.manualCycle ?? prediction.cycle ?? 7)))
    _snoozed = State(initialValue: pref.snoozeUntil != nil)
    _snooze = State(initialValue: pref.snoozeUntil?.date(in: .current) ?? Date().addingTimeInterval(86_400 * 3))
  }
  var body: some View {
    Form {
      Section(L("insights.feedback")) {
        Button(L("insights.empty")) { feedback(empty: true) }
        Button(L("insights.stocked")) { feedback(empty: false) }
        TextField(L("decision.remaining"), text: $stockQuantity).keyboardType(.decimalPad)
        TextField(L("decision.packUnit"), text: $stockUnit)
        Toggle(L("decision.regularConsumption"), isOn: $regularConsumption)
        Button(L("decision.saveStock")) {
          feedback(empty: false, quantity: stockQuantity, unit: stockUnit)
        }.disabled(stockQuantity.amount == nil || stockUnit.clean.isEmpty)
        Text(L("decision.quantityHelp")).font(.caption).foregroundStyle(.secondary)
      }
      Section(L("insights.preferences")) {
        Toggle(L("insights.ignore"), isOn: $preference.ignored)
        Toggle(L("insights.manualCycle"), isOn: $manual)
        if manual { Stepper("\(cycle) " + L("insights.days"), value: $cycle, in: 1...3650) }
        Toggle(L("insights.snooze"), isOn: $snoozed)
        if snoozed { DatePicker(L("insights.until"), selection: $snooze, displayedComponents: .date) }
        TextField(L("insights.preferredStore"), text: $preference.preferredStore)
      }
      if !prediction.purchaseDays.isEmpty {
        Section(L("insights.evidence")) {
          ForEach(prediction.purchaseDays.reversed(), id: \.self) { day in
            Text(day.date(in: .current), style: .date)
          }
        }
      }
    }
    .navigationTitle(prediction.name)
    .toolbar {
      ToolbarItem(placement: .cancellationAction) { Button(L("close")) { dismiss() } }
      ToolbarItem(placement: .confirmationAction) {
        Button(L("save")) {
          preference.manualCycle = manual ? cycle : nil
          preference.snoozeUntil = snoozed ? ShoppingDay(snooze, zone: .current) : nil
          if model.update({ try $0.setPreference(preference) }) { dismiss() }
        }
      }
    }
  }
  func feedback(empty: Bool, quantity: String? = nil, unit: String? = nil) {
    if model.update({ book in
      book.inventory = (book.inventory ?? []) + [
        StockEvent(name: prediction.name, empty: empty, productKey: prediction.key,
          remainingQuantity: quantity, remainingUnit: unit, regularConsumption: quantity == nil ? nil : regularConsumption)]
      var pref = book.preferenceList.first { $0.key == prediction.key } ??
        ProductPreference(key: prediction.key, name: prediction.name)
      pref.consumable = true
      if empty { pref.snoozeUntil = nil }
      try book.setPreference(pref)
    }) { dismiss() }
  }
}

struct TravelPausesView: View {
  @Bindable var model: Model
  @Environment(\.dismiss) private var dismiss
  @State var start: Date
  @State var end: Date
  var body: some View {
    Form {
      Section {
        DatePicker(L("insights.from"), selection: $start, displayedComponents: .date)
        DatePicker(L("insights.until"), selection: $end, displayedComponents: .date)
        Button(L("insights.addPause")) {
          let pause = ShoppingPause(start: ShoppingDay(start, zone: .current),
            end: ShoppingDay(end, zone: .current))
          model.update { try $0.addPause(pause) }
        }.disabled(ShoppingDay(start, zone: .current) > ShoppingDay(end, zone: .current))
      } footer: { Text(L("insights.travelHelp")) }
      Section(L("insights.savedPauses")) {
        ForEach(model.book.pauseList.sorted { $0.start < $1.start }) { pause in
          HStack {
            Text(pause.start.date(in: .current), style: .date)
            Text("–")
            Text(pause.end.date(in: .current), style: .date)
            Spacer()
            Button(role: .destructive) {
              model.update { $0.shoppingPauses = $0.pauseList.filter { $0.id != pause.id } }
            } label: { Image(systemName: "trash") }
              .buttonStyle(.borderless).accessibilityLabel(L("delete"))
          }
        }
      }
    }
    .navigationTitle(L("insights.travel"))
    .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("close")) { dismiss() } } }
  }
}

struct PriceHistoryView: View {
  let book: Book
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    let prices = PriceInsights.history(in: book)
    List {
      Section {
        if prices.isEmpty { Text(L("insights.noPrices")).foregroundStyle(.secondary) }
        ForEach(prices) { price in
          VStack(alignment: .leading, spacing: 4) {
            Text(price.name).font(.headline)
            Text(price.variant).font(.caption).foregroundStyle(.secondary)
            let divisor = (0..<Money.exponent(price.currency)).reduce(Decimal(1)) { value, _ in value * 10 }
            Text((price.medianMinor / divisor).formatted(.currency(code: price.currency)) + " / " + price.unit)
              .font(.title3.monospacedDigit())
            Text(price.store + " · " + (price.promoted ? L("insights.promo") : L("insights.regular")))
            Text("\(price.samples) " + L("insights.priceSamples") + " · " +
              price.latest.date(in: .current).formatted(date: .abbreviated, time: .omitted))
              .font(.caption).foregroundStyle(.secondary)
          }
        }
      } footer: { Text(L("insights.priceHelp")) }
    }.navigationTitle(L("insights.prices"))
      .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("close")) { dismiss() } } }
  }
}
