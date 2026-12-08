import Foundation
import UserNotifications
import IsobarCore
import os

protocol NotificationScheduling: Sendable {
    /// Replaces every pending Isobar notification with `alerts`.
    func replaceAll(with alerts: [PlannedAlert]) async
    func requestAuthorization() async -> Bool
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
            let components = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute, .second], from: alert.fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            do {
                try await center.add(UNNotificationRequest(identifier: alert.id, content: content, trigger: trigger))
            } catch {
                Self.log.error("Failed to schedule \(alert.id, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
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
