#if DEBUG
import Foundation
import SwiftData
import IsobarCore

/// Launch arguments for simulator screenshots and manual testing. Never compiled into Release.
enum DebugLaunch {
    private static var arguments: [String] { ProcessInfo.processInfo.arguments }

    /// `-seedLocation Austin` stores Austin, TX as a manual location.
    static var seedLocation: StoredLocation? {
        guard let i = arguments.firstIndex(of: "-seedLocation"), i + 1 < arguments.count else { return nil }
        switch arguments[i + 1].lowercased() {
        case "austin": return StoredLocation(cell: LocationCell(latitude: 30.27, longitude: -97.74),
                                             placeName: "Austin, TX", isManual: true)
        default: return nil
        }
    }

    /// `-debugPro` treats the user as subscribed.
    static var forcesPro: Bool { arguments.contains("-debugPro") }

    /// `-seedHeadaches N` replaces the log with N entries spread over the past 20 days.
    static var seedHeadaches: Int? {
        guard let i = arguments.firstIndex(of: "-seedHeadaches"), i + 1 < arguments.count else { return nil }
        return Int(arguments[i + 1])
    }

    /// Entries at the bottoms of the mock series' daily tide (its drop starts two hours before
    /// the current hour, as in the `high` and `calm` scenarios), newest first-ish, varied in
    /// severity, kind and note.
    @MainActor
    static func seedHeadaches(_ count: Int, context: ModelContext, now: Date = Date()) {
        try? context.delete(model: HeadacheEntry.self)
        let hour = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 3600).rounded(.down) * 3600)
        let tide = hour.addingTimeInterval(-2 * 3600 + 0.75 * 86_400 - 1800)
        let kinds: [String?] = ["migraine", nil, "tension", "sinus", nil, "migraine", "other"]
        let notes = ["Behind the eyes", "", "Woke up with it", "", "Light sensitive", "", ""]
        let cell = SnapshotStore.shared.location?.cell
        for i in 0..<max(count, 0) {
            let daysBack = count == 1 ? 1 : 1 + Int((Double(i) * 19 / Double(count - 1)).rounded())
            var date = tide.addingTimeInterval(-Double(daysBack) * 86_400)
            date = Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 3600).rounded() * 3600)
            context.insert(HeadacheEntry(date: date, severity: [2, 3, 1, 2, 3, 2, 1][i % 7], kind: kinds[i % 7],
                                         note: notes[i % 7], cell: cell))
        }
        try? context.save()
    }

    /// `-openSheet log|history|settings|paywall` opens that sheet on Today at launch
    /// (after onboarding).
    static var openSheet: String? {
        guard let i = arguments.firstIndex(of: "-openSheet"), i + 1 < arguments.count else { return nil }
        return arguments[i + 1]
    }

    /// `-resetOnboarding` shows onboarding again; `-skipOnboarding` marks it done (UI tests
    /// and screenshots of Today on a fresh install).
    static func applyOnboardingOverride(_ defaults: UserDefaults = .standard) {
        if arguments.contains("-resetOnboarding") {
            defaults.set(false, forKey: "hasCompletedOnboarding")
        } else if arguments.contains("-skipOnboarding") {
            defaults.set(true, forKey: "hasCompletedOnboarding")
        }
    }

    /// `-disableAnimations` turns UIKit and SwiftUI animations off, so UI tests see settled screens.
    static var disablesAnimations: Bool { arguments.contains("-disableAnimations") }

    /// True when the app should leave StoreKit alone at launch: as the host app for IsobarTests,
    /// or with `-noStoreKit` (the journey UI test's warm-up launch). storekitd fixes a process's
    /// environment on its first request; on a fresh install that request would come before an
    /// SKTestSession has saved Isobar.storekit, so the process would talk to the App Store
    /// sandbox (no products, purchases waiting on an Apple Account sign-in).
    static var skipsStoreKitAtLaunch: Bool {
        arguments.contains("-noStoreKit")
            || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    /// `-widgetGallery free|pro|empty-stale` shows every widget view at its real size instead of
    /// Today, for screenshots: as a free user, as a Pro user, or without a snapshot and stale.
    static var widgetGallery: String? {
        guard let i = arguments.firstIndex(of: "-widgetGallery") else { return nil }
        return i + 1 < arguments.count ? arguments[i + 1] : "pro"
    }

    /// `-mockSensor` shows a fixed barometer reading where there is no sensor (the simulator).
    static var mockSensorHPa: Double? { arguments.contains("-mockSensor") ? 1008.6 : nil }

    /// `-debugNow 2026-12-09T08:00:00+03:00` stops the clock at that instant for the refresh, the
    /// mock weather and Today, so screenshots and UI audits read the same at any time of day.
    /// It also starts from a clean slate (see `clearForPinnedClock`).
    static let now: Date? = pinnedNow(arguments: ProcessInfo.processInfo.arguments)

    static func pinnedNow(arguments: [String]) -> Date? {
        guard let i = arguments.firstIndex(of: "-debugNow"), i + 1 < arguments.count else { return nil }
        return try? Date(arguments[i + 1], strategy: .iso8601)
    }

    /// The forecast cache, pressure history, call budget, planned alerts and headache log belong
    /// to another clock, so a pinned launch drops them; the location and settings stay.
    /// (`-seedHeadaches` then seeds the log around the pinned instant.)
    @MainActor
    static func clearForPinnedClock(store: SnapshotStore, context: ModelContext) {
        store.update {
            $0.snapshot = nil
            $0.scheduledAlerts = [:]
            $0.budget = CallBudget()
        }
        try? context.delete(model: PressureSample.self)
        try? context.delete(model: HeadacheEntry.self)
        try? context.save()
    }
}
#endif
