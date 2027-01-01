import SwiftUI
import UIKit

struct PlansView: View {
  @Bindable var model: Model
  @State private var coordinator = ReminderCoordinator.shared
  @State private var locationPermission = PlaceCapture()
  @State private var editor: ShoppingPlan?
  @State private var showPlaces = false
  @Environment(\.openURL) private var openURL
  @Environment(\.scenePhase) private var scenePhase
  var body: some View {
    List {
      Section {
        Button {
          editor = ShoppingPlan(plannedAt: Date().addingTimeInterval(3600))
        } label: { Label(L("reminder.new"), systemImage: "plus.circle") }
        Button { showPlaces = true } label: { Label(L("reminder.places"), systemImage: "mappin.and.ellipse") }
        if !coordinator.locationAllowed {
          Button(L("reminder.allowLocation")) { locationPermission.requestPermission() }
        }
        if !coordinator.notificationAllowed || !coordinator.locationAllowed {
          if !coordinator.notificationAllowed { Button(L("reminder.allowNotifications")) { Task { await coordinator.requestNotifications() } } }
          Button(L("reminder.settings")) {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
          }
        }
      } footer: { Text(L("reminder.help")) }
      Section(L("reminder.plans")) {
        if model.book.planList.isEmpty { Text(L("reminder.empty")).foregroundStyle(.secondary) }
        ForEach(model.book.planList.sorted { $0.plannedAt < $1.plannedAt }) { plan in
          VStack(alignment: .leading, spacing: 8) {
            Button { editor = plan } label: {
              HStack {
                VStack(alignment: .leading, spacing: 4) {
                  Text(plan.store.isEmpty ? L("all") : plan.store).font(.headline).foregroundStyle(.primary)
                  if plan.trigger != .place { Text(plan.plannedAt, format: .dateTime.day().month().hour().minute()).font(.subheadline) }
                  Text(L("reminder.trigger." + plan.trigger.rawValue))
                  Text(L("reminder.state." + (coordinator.states[plan.id] ?? .saved).rawValue))
                    .foregroundStyle(.secondary).font(.caption)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
              }
            }.buttonStyle(.plain)
            HStack {
              if !plan.completed {
                Button(L("reminder.finish")) {
                  var completed = plan; completed.completed = true
                  model.update { try $0.saveShoppingPlan(completed) }
                  Task { await coordinator.sync() }
                }.buttonStyle(.borderless)
              } else {
                Button(L("reminder.rearm")) {
                  var next = plan; next.completed = false
                  editor = next
                }.buttonStyle(.borderless)
              }
              Spacer()
              Button(role: .destructive) {
                model.update { $0.removeShoppingPlan(plan.id) }
                Task { await coordinator.sync() }
              } label: { Image(systemName: "trash") }
                .buttonStyle(.borderless).accessibilityLabel(L("delete"))
            }
          }
        }
      }
    }.navigationTitle(L("reminder.plans"))
      .task { await coordinator.sync() }
      .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await coordinator.sync() } } }
      .sheet(item: $editor) { plan in NavigationStack { PlanEditor(model: model, plan: plan) } }
      .sheet(isPresented: $showPlaces) { NavigationStack { PlacesView(model: model) } }
  }
}

struct PlanEditor: View {
  @Bindable var model: Model
  @State var plan: ShoppingPlan
  @State private var showPlaces = false
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    Form {
      Section {
        TextField(L("reminder.store"), text: $plan.store)
        Picker(L("reminder.trigger"), selection: $plan.trigger) {
          ForEach(ShoppingPlanTrigger.allCases, id: \.self) { mode in
            Text(L("reminder.trigger." + mode.rawValue)).tag(mode)
          }
        }
        if plan.trigger == .place {
          Picker(L("reminder.place"), selection: $plan.placeID) {
            Text(L("reminder.selectPlace")).tag(nil as UUID?)
            ForEach(model.book.placeList) { place in Text(place.name).tag(Optional(place.id)) }
          }
          Button(L("reminder.places")) { showPlaces = true }
          Text(L("reminder.regionHelp")).font(.caption).foregroundStyle(.secondary)
        } else {
          DatePicker(L("reminder.time"), selection: $plan.plannedAt)
          Text(L("reminder.timeHelp")).font(.caption).foregroundStyle(.secondary)
        }
      } footer: { Text(L("reminder.privacy")) }
    }.navigationTitle(L("reminder.edit"))
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(L("close")) { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button(L("save")) {
            var next = plan
            if next.trigger == .place {
              if next.store.clean.isEmpty, let id = next.placeID,
                let location = model.book.placeList.first(where: { $0.id == id }) { next.store = location.name }
            } else { next.placeID = nil }
            if model.update({ try $0.saveShoppingPlan(next) }) {
              dismiss()
              Task { await ReminderCoordinator.shared.sync() }
            }
          }.disabled(!plan.valid || (plan.trigger == .time && plan.plannedAt <= Date()))
        }
      }
      .sheet(isPresented: $showPlaces) { NavigationStack { PlacesView(model: model) } }
  }
}

struct PlacesView: View {
  @Bindable var model: Model
  @State private var editing: ShoppingPlace?
  @State private var adding = false
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    List {
      Section {
        Button { adding = true } label: { Label(L("reminder.newPlace"), systemImage: "plus.circle") }
      } footer: { Text(L("reminder.placeHelp")) }
      ForEach(model.book.placeList) { place in
        HStack {
          Button { editing = place } label: {
            VStack(alignment: .leading) {
              Text(place.name)
              Text("\(Int(place.radius)) m").font(.caption).foregroundStyle(.secondary)
            }
          }.buttonStyle(.plain)
          Spacer()
          Button(role: .destructive) {
            model.update { $0.deletePlace(place.id) }
            Task { await ReminderCoordinator.shared.sync() }
          } label: { Image(systemName: "trash") }.buttonStyle(.borderless).accessibilityLabel(L("delete"))
        }
      }
    }.navigationTitle(L("reminder.places"))
      .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("close")) { dismiss() } } }
      .sheet(isPresented: $adding) { NavigationStack { PlaceEditor(model: model, place: nil) } }
      .sheet(item: $editing) { place in NavigationStack { PlaceEditor(model: model, place: place) } }
  }
}

struct PlaceEditor: View {
  @Bindable var model: Model
  let place: ShoppingPlace?
  @State private var capture = PlaceCapture()
  @State private var name: String
  @State private var latitude: String
  @State private var longitude: String
  @State private var radius: Double
  @Environment(\.dismiss) private var dismiss
  init(model: Model, place: ShoppingPlace?) {
    self.model = model; self.place = place
    _name = State(initialValue: place?.name ?? "")
    _latitude = State(initialValue: place.map { String($0.latitude) } ?? "")
    _longitude = State(initialValue: place.map { String($0.longitude) } ?? "")
    _radius = State(initialValue: place?.radius ?? 250)
  }
  var candidate: ShoppingPlace? {
    guard let lat = Double(latitude.clean.replacingOccurrences(of: ",", with: ".")),
      let lon = Double(longitude.clean.replacingOccurrences(of: ",", with: ".")) else { return nil }
    let next = ShoppingPlace(id: place?.id ?? UUID(), name: name.clean, latitude: lat, longitude: lon, radius: radius)
    return next.valid ? next : nil
  }
  var body: some View {
    Form {
      Section {
        TextField(L("reminder.store"), text: $name)
        Button { capture.locate() } label: { Label(L("reminder.currentLocation"), systemImage: "location") }
          .disabled(capture.busy)
        if capture.busy { ProgressView() }
        if !capture.status.isEmpty { Text(capture.status).font(.caption).foregroundStyle(.secondary) }
        TextField(L("reminder.latitude"), text: $latitude).keyboardType(.numbersAndPunctuation)
        TextField(L("reminder.longitude"), text: $longitude).keyboardType(.numbersAndPunctuation)
        Stepper(L("reminder.radius") + " \(Int(radius)) m", value: $radius, in: 100...1000, step: 50)
      } footer: { Text(L("reminder.placeHelp")) }
    }.navigationTitle(L("reminder.place"))
      .onChange(of: capture.coordinate) { _, location in
        if let location { latitude = String(location.latitude); longitude = String(location.longitude) }
      }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(L("close")) { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button(L("save")) {
            if let candidate, model.update({ try $0.savePlace(candidate) }) {
              dismiss()
              Task { await ReminderCoordinator.shared.sync() }
            }
          }.disabled(candidate == nil)
        }
      }
  }
}
