import Foundation
import UserNotifications
import IsobarCore
import os

/// Whether iOS lets Isobar post notifications.
enum AlertAuthorization: Sendable, Equatable {
    case allowed
    /// Never asked: the system prompt is still available.
    case notDetermined
    /// Refused, or turned off in the Settings app: only the Settings app can turn it back on.
    case denied
}

protocol NotificationScheduling: Sendable {
    /// Replaces every pending Isobar notification with `alerts`.
    func replaceAll(with alerts: [PlannedAlert]) async
    func requestAuthorization() async -> Bool
    /// The current system setting, read fresh each time.
    func authorization() async -> AlertAuthorization
}

/// Local notifications through `UNUserNotificationCenter`. Only touches requests whose
/// identifier starts with `isobar.`.
struct UNNotificationScheduler: NotificationScheduling {
    static let prefix = "isobar."
    private static let log = Logger(subsystem: "com.isobar.app", category: "notifications")

    func replaceAll(with alerts: [PlannedAlert]) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { $0.hasPrefix(Self.prefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)

        let now = Date()
        for alert in alerts where alert.fireDate > now {
            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.body = alert.body
            content.sound = .default
            do {
                try await center.add(UNNotificationRequest(identifier: alert.id, content: content,
                                                           trigger: Self.trigger(for: alert.fireDate)))
            } catch {
                Self.log.error("Failed to schedule \(alert.id, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Fires at `fireDate` itself. The components carry their time zone, so a later zone
    /// change does not float the alert to the same wall-clock time elsewhere (the planner
    /// checked quiet hours for this instant, not for that time).
    static func trigger(for fireDate: Date) -> UNCalendarNotificationTrigger {
        let calendar = Calendar.autoupdatingCurrent
        var components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fireDate)
        components.timeZone = calendar.timeZone
        return UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
    }

    func authorization() async -> AlertAuthorization {
        Self.authorization(await UNUserNotificationCenter.current().notificationSettings().authorizationStatus)
    }

    static func authorization(_ status: UNAuthorizationStatus) -> AlertAuthorization {
        switch status {
        case .authorized, .provisional, .ephemeral: .allowed
        case .notDetermined: .notDetermined
        case .denied: .denied
        @unknown default: .denied
        }
    }

    func requestAuthorization() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        } catch {
            Self.log.error("Notification authorization failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }
}
