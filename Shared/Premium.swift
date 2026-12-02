import Foundation

enum FreeAccess {
    static let recordLimit = 5
    static let historyDays = 30

    static func firstDay(at today: Day) -> Day { today.add(1 - historyDays) }

    static func permitsGrowth(from count: Int, to next: Int, limit: Int = recordLimit) -> Bool {
        next <= max(count, limit)
    }
}

enum PremiumFeature: String, CaseIterable {
    case chart, history, export, report, healthImport, shareStyle, shareRange, widgetStyles, lockWidget
    case palette, appearance, extraReminder, earlyReminder
}

struct PremiumUses {
    let storage: UserDefaults
    private var key: String { "premium.usedFeatures" }

    func hasUsed(_ feature: PremiumFeature) -> Bool {
        storage.stringArray(forKey: key)?.contains(feature.rawValue) == true
    }

    func consume(_ feature: PremiumFeature) {
        var used = Set(storage.stringArray(forKey: key) ?? [])
        used.insert(feature.rawValue)
        storage.set(used.sorted(), forKey: key)
    }
}

struct Notebook: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var name: String?

    static let original = Notebook(id: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)))
    var title: String { name ?? L.t("notebooks.default") }
}
