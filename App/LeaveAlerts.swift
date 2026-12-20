import Foundation
import Observation
import UserNotifications

/// "Time to leave" alerts. They are scheduled on this iPhone, so they arrive with the app closed,
/// but the time in them is from the last time the route was checked.
@MainActor
@Observable
final class LeaveAlerts: NSObject {
    static let shared = LeaveAlerts()

    /// How long before leaving the early alert comes.
    nonisolated static let early: TimeInterval = 15 * 60
    nonisolated private static let tripKey = "trip"

    /// A trip whose alert was tapped, until it's opened.
    var opened: UUID?
    /// Notifications are turned off for TidyRoute in the Settings app.
    private(set) var blocked = false

    func start() { UNUserNotificationCenter.current().delegate = self }

    func refresh() async {
        blocked = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    /// Asks the first time. False when alerts can't be shown.
    func allow() async -> Bool {
        let allowed = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
        await refresh()
        return allowed
    }

    private static func ids(_ trip: UUID) -> [String] { ["early-" + trip.uuidString, "now-" + trip.uuidString] }

    static func cancel(_ trip: UUID) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ids(trip))
        center.removeDeliveredNotifications(withIdentifiers: ids(trip))
    }

    static func cancelAll() {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }

    /// Replaces any alerts this trip already has.
    static func schedule(_ saved: SavedTrip, at leaves: Date, final: String, arrives: Date) {
        cancel(saved.id)
        let names = ids(saved.id)
        add(names[0], saved, at: leaves.addingTimeInterval(-early), title: "Leave in 15 minutes",
            body: "\(saved.title), \(Format.stops(saved.stops.count)). Tap to check traffic again before you go.")
        add(names[1], saved, at: leaves, title: "Time to leave",
            body: (saved.title == final ? "" : saved.title + ". ") + "Leave now to arrive at \(final) at \(Format.time(arrives)).")
    }

    private static func add(_ id: String, _ saved: SavedTrip, at date: Date, title: String, body: String) {
        guard date > Date() else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.threadIdentifier = saved.id.uuidString
        content.userInfo = [tripKey: saved.id.uuidString]
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
    }
}

extension LeaveAlerts: UNUserNotificationCenterDelegate {
    // Completion handlers, not async: iOS requires the answer on the main thread and crashes otherwise.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let id = (response.notification.request.content.userInfo[Self.tripKey] as? String).flatMap(UUID.init(uuidString:))
        DispatchQueue.main.async {
            MainActor.assumeIsolated { LeaveAlerts.shared.opened = id }
            completionHandler()
        }
    }
}
