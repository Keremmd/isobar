import WidgetKit
import SwiftUI
import AppIntents

/// Control Center, Lock Screen and Action button: logs a moderate headache now, without
/// opening the app. Free for everyone.
struct LogHeadacheControl: ControlWidget {
    static let kind = "com.isobar.control.logHeadache"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: LogHeadacheIntent()) {
                Label(String(localized: "Log Headache"), systemImage: "plus.circle")
            }
        }
        .displayName("Log Headache")
        .description("Adds a moderate headache at the current time to your Isobar log.")
    }
}
