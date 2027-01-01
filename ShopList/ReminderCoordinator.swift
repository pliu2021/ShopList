@preconcurrency import CoreLocation
import SwiftUI
@preconcurrency import UserNotifications
import UIKit

@MainActor @Observable final class ReminderCoordinator {
  static let shared = ReminderCoordinator()
  private let center = UNUserNotificationCenter.current()
  private let location = CLLocationManager()
  private let ledgerKey = "planReminderLedger.v1"
  private(set) var states: [UUID: ReminderState] = [:]
  private(set) var notificationAllowed = false
  private(set) var locationAllowed = false
  private(set) var busy = false
  private var needsAnotherPass = false
  var openedPlan: UUID?
  private(set) var openedRequest: String?

  func requestNotifications() async {
    // Only called from a user-driven button.
    _ = try? await center.requestAuthorization(options: [.alert, .sound])
    await sync()
  }
  func sync() async {
    if busy { needsAnotherPass = true; return }
    busy = true
    repeat {
      needsAnotherPass = false
      await reconcile()
    } while needsAnotherPass
    busy = false
  }
  private func reconcile() async {
    let model = Model.shared
    guard model.ready else { return }
    let book = model.book
    let settings = await center.notificationSettings()
    notificationAllowed = settings.authorizationStatus == .authorized ||
      settings.authorizationStatus == .provisional || settings.authorizationStatus == .ephemeral
    let locationStatus = location.authorizationStatus
    locationAllowed = (locationStatus == .authorizedWhenInUse || locationStatus == .authorizedAlways)
      && location.accuracyAuthorization == .fullAccuracy
    let requests = await center.pendingNotificationRequests()
    let delivered = await center.deliveredNotifications()
    let ledger = Set(UserDefaults.standard.stringArray(forKey: ledgerKey) ?? [])
    let pending = Set(requests.map(\.identifier))
    let deliveredIDs = Set(delivered.map { $0.request.identifier })
    let diff = ReminderPolicy.reconcile(book: book, now: Date(), zone: .current,
      notificationAllowed: notificationAllowed, locationAllowed: locationAllowed,
      pending: pending, delivered: deliveredIDs, submitted: ledger)
    guard model.book == book else { needsAnotherPass = true; return }
    center.removePendingNotificationRequests(withIdentifiers: Array(diff.remove))
    let live = Set(book.planList.filter { !$0.completed && $0.trigger != .none }.map(\.requestID))
    center.removeDeliveredNotifications(withIdentifiers: Array(deliveredIDs.filter {
      $0.hasPrefix(ReminderPolicy.prefix) && !live.contains($0)
    }))
    var submitted = diff.submitted
    states = diff.states
    for spec in diff.add {
      // If the user edited or cancelled the plan while we awaited notification settings,
      // never schedule a stale round.
      guard model.book == book else { needsAnotherPass = true; break }
      let content = UNMutableNotificationContent()
      content.title = L("reminder.notificationTitle")
      content.body = L("reminder.notificationBody")
      content.sound = .default
      content.userInfo = ["planID": spec.planID.uuidString, "requestID": spec.requestID]
      let trigger: UNNotificationTrigger
      switch spec.trigger {
      case .none: continue
      case .time:
        // Store an absolute instant and schedule in UTC, so time-zone changes
        // change its display but do not produce duplicate notifications.
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = ShoppingDay.utc
        var parts = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: spec.date)
        parts.calendar = cal; parts.timeZone = ShoppingDay.utc
        guard spec.date > Date() else { states[spec.planID] = .expired; continue }
        trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
      case .place:
        guard let place = spec.place, CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else {
          states[spec.planID] = .locationDenied
          continue
        }
        let region = CLCircularRegion(center: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude),
          radius: min(place.radius, max(100, location.maximumRegionMonitoringDistance)), identifier: spec.requestID)
        region.notifyOnEntry = true; region.notifyOnExit = false
        trigger = UNLocationNotificationTrigger(region: region, repeats: false)
      }
      do {
        try await center.add(UNNotificationRequest(identifier: spec.requestID, content: content, trigger: trigger))
        submitted.insert(spec.requestID)
        states[spec.planID] = .scheduled
        if model.book != book { needsAnotherPass = true; break }
      } catch {
        states[spec.planID] = .failed
      }
    }
    UserDefaults.standard.set(Array(submitted), forKey: ledgerKey)
  }
  func open(planID: UUID, requestID: String) {
    // A canceled or stale notification must not guide a new purchase.
    if Model.shared.ready,
      !Model.shared.book.planList.contains(where: { $0.id == planID && $0.requestID == requestID && !$0.completed }) {
      return
    }
    openedRequest = requestID
    openedPlan = planID
  }
}

final class ShoppingNotificationDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
  static let shared = ShoppingNotificationDelegate()
  nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
    willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
    let ours = notification.request.identifier.hasPrefix(ReminderPolicy.prefix)
    completionHandler(ours ? [.banner, .sound] : [])
  }
  nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
    let info = response.notification.request.content.userInfo
    if let raw = info["planID"] as? String, let planID = UUID(uuidString: raw),
      let requestID = info["requestID"] as? String {
      Task { @MainActor in ReminderCoordinator.shared.open(planID: planID, requestID: requestID) }
    }
    completionHandler()
  }
}
@MainActor final class ShoppingAppDelegate: NSObject, UIApplicationDelegate {
  func application(_ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
    UNUserNotificationCenter.current().delegate = ShoppingNotificationDelegate.shared
    return true
  }
}

@MainActor @Observable final class PlaceCapture: NSObject, CLLocationManagerDelegate {
  private let manager = CLLocationManager()
  private var requested = false
  var coordinate: ShoppingPlace?
  var status = ""
  var busy = false
  override init() {
    super.init()
    manager.delegate = self
    manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
  }
  func requestPermission() {
    if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
    else { Task { await ReminderCoordinator.shared.sync() } }
  }
  func locate() {
    requested = true
    busy = true
    status = ""
    if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
    else { startIfAllowed() }
  }
  private func startIfAllowed() {
    guard requested else { return }
    let authorization = manager.authorizationStatus
    guard authorization != .notDetermined else { return }
    guard authorization == .authorizedWhenInUse || authorization == .authorizedAlways,
      manager.accuracyAuthorization == .fullAccuracy else {
      requested = false; busy = false; status = L("reminder.locationHelp"); return
    }
    requested = false
    manager.requestLocation()
  }
  nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    Task { @MainActor in
      self.startIfAllowed()
      await ReminderCoordinator.shared.sync()
    }
  }
  nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    let latest = locations.last
    let lat = latest?.coordinate.latitude
    let lon = latest?.coordinate.longitude
    let accurate = latest.map { $0.horizontalAccuracy >= 0 && $0.horizontalAccuracy <= 250 &&
      abs($0.timestamp.timeIntervalSinceNow) < 120 } ?? false
    Task { @MainActor in
      self.busy = false
      if accurate, let lat, let lon {
        self.coordinate = ShoppingPlace(name: "Store", latitude: lat, longitude: lon)
        self.status = L("reminder.locationCaptured")
      } else {
        self.status = L("reminder.locationHelp")
      }
    }
  }
  nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
    Task { @MainActor in self.busy = false; self.status = L("reminder.locationHelp") }
  }
}
