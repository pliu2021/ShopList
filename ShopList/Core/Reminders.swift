import Foundation

struct ShoppingPlace: Codable, Equatable, Identifiable, Sendable {
  var id = UUID()
  var name: String
  var latitude: Double
  var longitude: Double
  var radius: Double = 250
  var valid: Bool {
    !name.clean.isEmpty && name.count <= 256 && !name.contains(where: \.isNewline)
      && latitude.isFinite && longitude.isFinite && (-90...90).contains(latitude)
      && (-180...180).contains(longitude) && radius.isFinite && (100...1000).contains(radius)
  }
}
enum ShoppingPlanTrigger: String, Codable, CaseIterable, Sendable {
  case none, time, place
}
struct ShoppingPlan: Codable, Equatable, Identifiable, Sendable {
  var id = UUID()
  var revision = UUID()
  var store: String = ""
  var plannedAt: Date
  var trigger: ShoppingPlanTrigger = .none
  var placeID: UUID? = nil
  var completed = false
  var valid: Bool {
    store.count <= 256 && !store.contains(where: \.isNewline)
      && abs(plannedAt.timeIntervalSince1970) < 1e11
      && (trigger != .place || placeID != nil)
  }
  var requestID: String { "shoplist.plan." + id.uuidString + "." + revision.uuidString }
}
extension Book {
  var placeList: [ShoppingPlace] { shoppingPlaces ?? [] }
  var planList: [ShoppingPlan] { shoppingPlans ?? [] }
  mutating func savePlace(_ place: ShoppingPlace) throws {
    guard place.valid else { throw ListError.invalid }
    let old = placeList.first { $0.id == place.id }
    var next = placeList.filter { $0.id != place.id }
    guard next.count < 50 else { throw ListError.invalid }
    next.append(place)
    shoppingPlaces = next
    if old != nil && old != place {
      shoppingPlans = planList.map { plan in
        var p = plan
        if p.placeID == place.id && !p.completed { p.revision = UUID() }
        return p
      }
    }
  }
  mutating func deletePlace(_ id: UUID) {
    shoppingPlaces = placeList.filter { $0.id != id }
    shoppingPlans = planList.map { plan in
      var p = plan
      if p.placeID == id { p.placeID = nil; p.trigger = .none; p.revision = UUID() }
      return p
    }
  }
  mutating func saveShoppingPlan(_ incoming: ShoppingPlan) throws {
    guard incoming.valid,
      incoming.placeID.map({ id in placeList.contains { $0.id == id } }) ?? true else { throw ListError.invalid }
    var next = planList.filter { $0.id != incoming.id }
    guard next.count < 200 else { throw ListError.invalid }
    var plan = incoming
    // A user edit/rearm starts a new round; ordinary app launches never do.
    plan.revision = UUID()
    next.append(plan)
    shoppingPlans = next
  }
  mutating func removeShoppingPlan(_ id: UUID) {
    shoppingPlans = planList.filter { $0.id != id }
  }
}
enum ReminderState: String, Equatable, Sendable {
  case saved, ready, scheduled, alreadySubmitted, notificationDenied, locationDenied, paused, expired, capped, failed, completed, duplicatePlace
}
struct ReminderSpec: Equatable, Sendable {
  let requestID: String
  let planID: UUID
  let trigger: ShoppingPlanTrigger
  let date: Date
  let place: ShoppingPlace?
}
struct ReminderReconciliation: Equatable, Sendable {
  var states: [UUID: ReminderState] = [:]
  var remove: Set<String> = []
  var add: [ReminderSpec] = []
  var submitted: Set<String> = []
}
enum ReminderPolicy {
  static let prefix = "shoplist.plan."
  // Pure, deterministic diff. A one-shot request already submitted and then
  // absent from pending is never automatically duplicated (may have fired).
  static func reconcile(book: Book, now: Date, zone: TimeZone,
    notificationAllowed: Bool, locationAllowed: Bool, pending: Set<String>,
    delivered: Set<String>, submitted: Set<String>, timeCap: Int = 20,
    placeCap: Int = 10) -> ReminderReconciliation {
    var output = ReminderReconciliation()
    let ownPending = pending.filter { $0.hasPrefix(prefix) }
    let ownDelivered = delivered.filter { $0.hasPrefix(prefix) }
    let liveIDs = Set(book.planList.map(\.requestID))
    output.submitted = submitted.union(ownPending).union(ownDelivered).intersection(liveIDs)
    var expected = Set<String>()
    let day = ShoppingDay(now, zone: zone)
    let pauses = ShoppingPrediction.mergedPauses(book.pauseList)
    var timeCount = 0, placeCount = 0
    var regionKeys = Set<String>()
    for plan in book.planList.sorted(by: { $0.plannedAt < $1.plannedAt }) {
      let id = plan.requestID
      let place = plan.placeID.flatMap { placeID in book.placeList.first { $0.id == placeID } }
      let regionKey = place.map { "\(Int(($0.latitude * 10_000).rounded())):\(Int(($0.longitude * 10_000).rounded()))" }
      let state: ReminderState
      if plan.completed { state = .completed }
      else if plan.trigger == .none { state = .saved }
      else if ownDelivered.contains(id) || (output.submitted.contains(id) && !ownPending.contains(id)) {
        state = .alreadySubmitted
      } else if plan.trigger == .time && plan.plannedAt <= now { state = .expired }
      // Region triggers have no reliable system stop date. Conservatively hold
      // any region request if a future travel pause exists, until app resumes after it.
      else if plan.trigger == .place && pauses.contains(where: { $0.upperBound >= day.value }) { state = .paused }
      else if plan.trigger == .time && pauses.contains(where: { $0.contains(ShoppingDay(plan.plannedAt, zone: zone).value) }) { state = .paused }
      else if !notificationAllowed { state = .notificationDenied }
      else if plan.trigger == .place && (!locationAllowed || place == nil) { state = .locationDenied }
      else if plan.trigger == .time && timeCount >= max(0, timeCap) { state = .capped }
      else if plan.trigger == .place && placeCount >= max(0, placeCap) { state = .capped }
      else if plan.trigger == .place && regionKey.map({ regionKeys.contains($0) }) == true { state = .duplicatePlace }
      else {
        if plan.trigger == .time { timeCount += 1 } else {
          placeCount += 1
          if let regionKey { regionKeys.insert(regionKey) }
        }
        expected.insert(id)
        if ownPending.contains(id) { state = .scheduled }
        else {
          state = .ready
          output.add.append(ReminderSpec(requestID: id, planID: plan.id, trigger: plan.trigger,
            date: plan.plannedAt, place: place))
        }
      }
      output.states[plan.id] = state
    }
    output.remove = ownPending.subtracting(expected)
    // Only actual pending cancellations are rearmable without editing.
    // If a request disappeared on its own, preserve the ledger.
    output.submitted.subtract(output.remove)
    return output
  }
}
