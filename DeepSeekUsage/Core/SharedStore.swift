import Foundation

/// App Group storage shared between the app and its widget extension.
/// If the App Group is unavailable (e.g. a re-signed free provisioning profile
/// that did not carry the entitlement), the app falls back to standard defaults
/// and the widget simply shows its "open app" placeholder.
enum SharedStore {
    static let appGroupID = "group.com.dlutzhangyi.deepseekusage"
    static let widgetSnapshotKey = "widgetSnapshot.v1"

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }

    static func saveWidgetSnapshot(_ snapshot: WidgetSnapshot) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        if let data = try? encoder.encode(snapshot) {
            defaults.set(data, forKey: widgetSnapshotKey)
        }
    }

    static func loadWidgetSnapshot() -> WidgetSnapshot? {
        guard let data = defaults.data(forKey: widgetSnapshotKey) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(WidgetSnapshot.self, from: data)
    }

    static func clearWidgetSnapshot() {
        defaults.removeObject(forKey: widgetSnapshotKey)
    }
}
