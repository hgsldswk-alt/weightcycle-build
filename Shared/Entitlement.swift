import Foundation

struct Entitlement: Codable, Equatable {
    static let legacyTrialDays = 30

    var firstOpen: Date
    var proStartedAt: Date?
    var trialClaimedAt: Date?
    var purchasedPro: Bool
    var trialDays: Int

    init(firstOpen: Date = Date(), proStartedAt: Date? = nil, trialClaimedAt: Date? = nil,
         purchasedPro: Bool = false, trialDays: Int = 0) {
        self.firstOpen = firstOpen
        self.proStartedAt = proStartedAt
        self.trialClaimedAt = trialClaimedAt
        self.purchasedPro = purchasedPro
        self.trialDays = trialDays
    }

    private enum CodingKeys: String, CodingKey {
        case firstOpen, proStartedAt, trialClaimedAt, purchasedPro, trialDays
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        firstOpen = try fields.decode(Date.self, forKey: .firstOpen)
        proStartedAt = try fields.decodeIfPresent(Date.self, forKey: .proStartedAt)
        trialClaimedAt = try fields.decodeIfPresent(Date.self, forKey: .trialClaimedAt)
        purchasedPro = try fields.decodeIfPresent(Bool.self, forKey: .purchasedPro) ?? false
        trialDays = try fields.decodeIfPresent(Int.self, forKey: .trialDays) ?? Self.legacyTrialDays
    }

    var trialStart: Date {
        let localStart = proStartedAt ?? firstOpen
        return min(localStart, trialClaimedAt ?? localStart)
    }
    var trialEnd: Date { trialStart.addingTimeInterval(Double(trialDays) * 86_400) }

    func remainingDays(at now: Date) -> Int {
        guard trialDays > 0, now < trialEnd else { return 0 }
        return Int(ceil(trialEnd.timeIntervalSince(max(now, trialStart)) / 86_400))
    }

    func hasPro(at now: Date, free: Bool = Launch.freePeriod) -> Bool {
        free || purchasedPro || (trialDays > 0 && now >= trialStart && now < trialEnd)
    }

    mutating func applyLegacyPurchase(original: Date, revoked: Bool) {
        if revoked {
            trialClaimedAt = nil
            trialDays = 0
        } else {
            trialDays = Self.legacyTrialDays
            trialClaimedAt = min(trialClaimedAt ?? original, original)
        }
    }
}
