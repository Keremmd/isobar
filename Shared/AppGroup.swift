import Foundation

enum AppGroup {
    static let id = "group.com.isobar.app"

    /// The App Group container, or Application Support when the group is
    /// unavailable (unsigned simulator builds).
    static var containerURL: URL {
        if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) {
            return url
        }
        let fallback = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: fallback, withIntermediateDirectories: true)
        return fallback
    }
}
