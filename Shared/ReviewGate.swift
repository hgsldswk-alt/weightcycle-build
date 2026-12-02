import Foundation

struct ReviewGate: Codable {
    private var useDays: Set<Day> = []
    private var pendingVersion: String?
    private var requestedVersions: Set<String> = []

    func canRequest(version: String) -> Bool {
        useDays.count >= 2 && pendingVersion == version && !requestedVersions.contains(version)
    }

    @discardableResult
    mutating func recordSave(at time: Date, zone: TimeZone = .current, version: String) -> Day? {
        pendingVersion = version
        let day = Day(time, zone: zone)
        return useDays.insert(day).inserted ? day : nil
    }

    mutating func undoSave(on day: Day) {
        useDays.remove(day)
    }

    mutating func didRequest(version: String) {
        requestedVersions.insert(version)
        pendingVersion = nil
    }
}
