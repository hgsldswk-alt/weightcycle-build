import Foundation
import SwiftUI
import StoreKit
import WidgetKit

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var records = Records()
    @Published private(set) var ready = false
    @Published private(set) var busy = false
    @Published private(set) var healthBusy = false
    @Published private(set) var healthResults: [HealthKind: Int] = [:]
    @Published private(set) var healthFailures: Set<HealthKind> = []
    @Published private(set) var entitlement: Entitlement?
    @Published private(set) var products: [String: Product] = [:]
    @Published private(set) var purchaseBusy = false
    @Published private(set) var today = Day(Date())
    @Published var notice: String? {
        didSet { noticeID = UUID() }
    }
    @Published private(set) var noticeID = UUID()
    @Published var problem: String?
    @Published private var reviewGate = ReviewGate()
    @Published private(set) var clock = Date()
    @Published var firstPaywall = false
    @Published var showPaywall = false
    @Published var premiumRequest: PremiumRequest?
    @Published private(set) var palette: Palette = .rose
    @Published private(set) var notebooks: [Notebook] = [.original]
    @Published private(set) var notebook = Notebook.original
    @Published private(set) var reminders = ReminderPreferences()
    @Published private(set) var reminderBusy = false

    struct PremiumRequest {
        let feature: PremiumFeature
        let consumeOnConfirm: Bool
        let action: () -> Void
    }

    private let disk = RecordDisk()
    private let purchases = PurchaseDisk()
    private let health = HealthReader()
    private struct UndoChange {
        let apply: @Sendable (inout Records) throws -> Void
        let reviewDay: Day?
    }

    private var undoChange: UndoChange?
    private let reviewStorageKey = "review.localUsage"
    private var expiryTask: Task<Void, Never>?
    private var listener: Task<Void, Never>?
    private var productsLoading = false
    private let defaults = Launch.isTesting
        ? UserDefaults(suiteName: "com.hgsldswk.weightcycle.tests")! : .standard
    private var premiumUses: PremiumUses { PremiumUses(storage: defaults) }
    private let reminderScheduler = ReminderScheduler()
    private var reminderRefresh: Task<Void, Never>?
    private var archivedIDs: Set<String> = []

    var hasPro: Bool {
        if Launch.isTesting && Launch.arguments.contains("-pro") { return true }
        return entitlement?.hasPro(at: clock) ?? Launch.freePeriod
    }
    var daily: [Day: WeightEntry] { Trend.daily(records.weights) }
    var recentStart: Day { FreeAccess.firstDay(at: today) }
    private var freeRecordLimit: Int { notebook.id == Notebook.original.id ? FreeAccess.recordLimit : 0 }
    var canAddWeight: Bool { hasPro || records.weightCount < freeRecordLimit }
    var archivedDays: Set<Day> {
        guard notebook.id == Notebook.original.id, !archivedIDs.isEmpty else { return [] }
        let weights = records.weights.filter { entry in
            archivedIDs.contains(entry.id.uuidString) || (entry.original.map { archivedIDs.contains($0.uuidString) } ?? false)
        }
        let periods = records.periods.filter { archivedIDs.contains($0.id.uuidString) }
        let flow = records.flow.filter { $0.hasFlow && archivedIDs.contains($0.id.uuidString) }
        return Set(weights.map(\.day) + periods.map(\.start) + flow.map(\.start))
    }
    var legacyDaysLeft: Int {
        guard let entitlement, !entitlement.purchasedPro, entitlement.hasPro(at: clock, free: false) else { return 0 }
        return entitlement.remainingDays(at: clock)
    }
    var ownsPremium: Bool {
        entitlement?.purchasedPro == true || (Launch.isTesting && hasPro)
    }
    var openPeriod: Period? { records.periods.first { $0.end == nil } }
    var milestone: [Period]? { Periods.milestone(records) }
    var canUndo: Bool { undoChange != nil }
    var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0" }
    var reviewEligible: Bool { reviewGate.canRequest(version: version) }

    func start() async {
        guard !ready, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let isNewInstall: Bool
            do { isNewInstall = try await prepareEntitlement() }
            catch { isNewInstall = false }
            loadLocalPreferences()
            if let data = defaults.data(forKey: reviewStorageKey),
               let storedGate = try? JSONDecoder().decode(ReviewGate.self, from: data) {
                reviewGate = storedGate
            }
            if notebook.id == Notebook.original.id { records = try await disk.open() }
            else { records = try await disk.select(notebook.id) }
            ready = true
            tick()
            if isNewInstall && !hasPro && !Launch.arguments.contains("-skip-first-paywall") {
                defaults.set(true, forKey: "premium.firstPaywallShown")
                defaults.removeObject(forKey: "premium.firstPaywallPending")
                firstPaywall = true
            }
        } catch {
            problem = L.t("error.storage")
            return
        }
        guard !Launch.isTesting, !Launch.freePeriod else { return }
        scheduleExpiry()
        listener = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                guard let self else { return }
                if case let .verified(transaction) = result {
                    do {
                        try await self.accept(transaction)
                        await transaction.finish()
                    } catch {
                        self.problem = L.t("error.storage")
                    }
                }
            }
        }
    }

    private func prepareEntitlement() async throws -> Bool {
        if Launch.isTesting {
            if Launch.arguments.contains("-reset") {
                defaults.removePersistentDomain(forName: "com.hgsldswk.weightcycle.tests")
            }
            if Launch.arguments.contains("-legacy") {
                entitlement = Entitlement(firstOpen: Date().addingTimeInterval(-86_400), trialDays: Entitlement.legacyTrialDays)
                return false
            }
            return Launch.arguments.contains("-show-first-paywall") && !defaults.bool(forKey: "premium.firstPaywallShown")
        }
        guard !Launch.freePeriod else { return false }
        let stored = try await purchases.existing()
        let originalRecordsDate = try await disk.originalRecordsDate()
        let value = stored ?? originalRecordsDate.map { Entitlement(firstOpen: $0, trialDays: Entitlement.legacyTrialDays) } ?? Entitlement()
        if stored == nil && originalRecordsDate == nil {
            defaults.set(true, forKey: "premium.firstPaywallPending")
        }
        if stored == nil { try await purchases.save(value) }
        entitlement = value
        for await result in StoreKit.Transaction.currentEntitlements {
            if case let .verified(transaction) = result, [Launch.proID, Launch.trialID].contains(transaction.productID) {
                defaults.removeObject(forKey: "premium.firstPaywallPending")
                try await accept(transaction)
            }
        }
        if !defaults.bool(forKey: "premium.archiveMigrated") {
            if originalRecordsDate != nil && value.trialDays > 0 {
                let existing = try await disk.open()
                let ids = existing.weights.map(\.id) + existing.periods.map(\.id) + existing.flow.map(\.id)
                defaults.set(ids.map(\.uuidString), forKey: "premium.archivedIDs")
            }
            defaults.set(true, forKey: "premium.archiveMigrated")
        }
        return defaults.bool(forKey: "premium.firstPaywallPending") && !defaults.bool(forKey: "premium.firstPaywallShown")
    }

    func tick() {
        let wasPro = hasPro
        let oldDay = today
        clock = Date()
        today = Day(clock)
        if oldDay != today || wasPro != hasPro {
            refreshWidget()
            refreshReminders()
        }
    }

    func foreground() async {
        tick()
        guard ready, !Launch.isTesting else { return }
        if entitlement == nil && !Launch.freePeriod, (try? await prepareEntitlement()) != nil {
            loadLocalPreferences()
            tick()
            scheduleExpiry()
        }
        if hasPro && !records.enabled.isEmpty { await syncHealth(records.enabled) }
        refreshWidget()
        refreshReminders()
    }

    @discardableResult
    func update(_ block: @escaping @Sendable (inout Records) throws -> Void,
                undo: (@Sendable (inout Records) throws -> Void)? = nil,
                message: String? = nil, countForReview: Bool = false,
                undoReviewDay: Day? = nil) async throws -> Bool {
        guard ready, !busy else { throw RecordError.storage }
        busy = true
        defer { busy = false }
        records = try await disk.update(block)
        var reviewDay: Day?
        if countForReview {
            reviewDay = reviewGate.recordSave(at: reviewSaveTime, version: version)
            persistReviewGate()
        } else if let undoReviewDay {
            reviewGate.undoSave(on: undoReviewDay)
            persistReviewGate()
        }
        if let message {
            undoChange = undo.map { UndoChange(apply: $0, reviewDay: reviewDay) }
            notice = message
        }
        refreshWidget()
        refreshReminders()
        return true
    }

    func undo() async {
        guard let undoChange else { return }
        do {
            try await update(undoChange.apply, message: L.t("notice.undone"), undoReviewDay: undoChange.reviewDay)
        } catch { problem = error.localizedDescription }
    }

    func inform(_ key: String) {
        undoChange = nil
        notice = L.t(key)
    }

    func request(_ feature: PremiumFeature, consumeOnConfirm: Bool = true, action: @escaping () -> Void) {
        if hasPro { action() }
        else if premiumUses.hasUsed(feature) { showPaywall = true }
        else if premiumRequest == nil {
            premiumRequest = PremiumRequest(feature: feature, consumeOnConfirm: consumeOnConfirm, action: action)
        }
    }

    func confirm(_ request: PremiumRequest) {
        if request.consumeOnConfirm { recordUse(request.feature) }
        request.action()
    }

    func canOffer(_ feature: PremiumFeature) -> Bool { hasPro || !premiumUses.hasUsed(feature) }

    func recordUse(_ feature: PremiumFeature) {
        if !hasPro { premiumUses.consume(feature) }
    }

    private func loadLocalPreferences() {
        palette = Palette(rawValue: defaults.string(forKey: "palette") ?? "") ?? .rose
        notebooks = defaults.data(forKey: "notebooks").flatMap { try? JSONDecoder().decode([Notebook].self, from: $0) } ?? [.original]
        if let selected = defaults.string(forKey: "notebook.current"),
           let notebook = notebooks.first(where: { $0.id.uuidString == selected }) { self.notebook = notebook }
        archivedIDs = Set(defaults.stringArray(forKey: "premium.archivedIDs") ?? [])
        reminders = defaults.data(forKey: "reminders").flatMap { try? JSONDecoder().decode(ReminderPreferences.self, from: $0) } ?? ReminderPreferences()
    }

    func setPalette(_ palette: Palette) {
        defaults.set(palette.rawValue, forKey: "palette")
        self.palette = palette
    }

    func createNotebook(named name: String) async {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard hasPro else { showPaywall = true; return }
        guard !name.isEmpty, !busy, !healthBusy else { return }
        let new = Notebook(id: UUID(), name: String(name.prefix(50)))
        await switchNotebook(new, creating: true)
    }

    func switchNotebook(_ book: Notebook, creating: Bool = false) async {
        guard !busy, !healthBusy, notebook != book else { return }
        busy = true
        defer { busy = false }
        do {
            let next = creating ? notebooks + [book] : notebooks
            let index = try JSONEncoder().encode(next)
            records = try await disk.select(book.id)
            notebook = book
            notebooks = next
            defaults.set(index, forKey: "notebooks")
            defaults.set(book.id.uuidString, forKey: "notebook.current")
            healthResults = [:]
            healthFailures = []
            undoChange = nil
            notice = nil
            refreshWidget()
            refreshReminders()
        } catch { problem = L.t("error.storage") }
    }

    func report(_ error: Error) {
        if (error as? RecordError) == .premiumLimit { showPaywall = true }
        else { problem = error.localizedDescription }
    }

    func saveWeight(value: Double, unit: WeightUnit, day: Day, zone: TimeZone, editing: WeightEntry?) async throws {
        let kg = unit.kilograms(value)
        guard WeightEntry.valid(kg) else { throw RecordError.invalidWeight }
        let now = Date()
        guard day <= Day(now, zone: zone) else { throw RecordError.invalidDates }
        let old = editing?.source == .health
            ? records.weights.first { $0.original == editing?.id } : editing
        let timestamp = editing?.day == day ? editing!.date : (day == Day(now, zone: zone) ? now : day.localDate(zone: zone))
        let zoneID = editing?.day == day ? editing!.zoneID : zone.identifier
        let source: RecordSource = editing?.source == .health || editing?.source == .correction ? .correction : .manual
        let previousDesignations = source == .correction
            ? records.weights.filter { $0.day == day && $0.source == .correction } : []
        let superseded = Set(previousDesignations.map(\.id) + [old?.id].compactMap { $0 })
        let entry = WeightEntry(id: old?.id ?? UUID(), day: day, date: timestamp, zoneID: zoneID,
                                kg: kg, source: source, sourceID: editing?.sourceID,
                                original: editing?.source == .health ? editing?.id : editing?.original)
        let isNew = editing == nil
        let pro = hasPro
        let limit = freeRecordLimit
        try await update({ records in
            guard !isNew || pro || records.weightCount < limit else { throw RecordError.premiumLimit }
            records.weights.removeAll { superseded.contains($0.id) }
            records.weights.append(entry)
        }, undo: { records in
            records.weights.removeAll { $0.id == entry.id }
            records.weights.append(contentsOf: previousDesignations)
            if let old, !previousDesignations.contains(where: { $0.id == old.id }) { records.weights.append(old) }
        }, message: L.t("notice.saved"), countForReview: isNew)
        if isNew, source == .manual, records.preferences.writeHealth == true, !Launch.isTesting {
            try? await health.write(kg: kg, date: timestamp, zoneID: zoneID)
        }
    }

    func setHealthWrite(_ enabled: Bool) async {
        do {
            if enabled, !Launch.isTesting { try await health.authorizeWrite() }
            var next = records.preferences
            next.writeHealth = enabled ? true : nil
            try await preferences(next)
        } catch { problem = L.t("error.unavailable") }
    }

    func setGoal(_ kg: Double?) async {
        var next = records.preferences
        next.goalKg = kg.flatMap { WeightEntry.valid($0) ? $0 : nil }
        do { try await preferences(next) } catch { problem = error.localizedDescription }
    }

    func removeWeightCorrection(_ correction: WeightEntry) async throws {
        guard correction.source == .correction else { return }
        try await update({ $0.weights.removeAll { $0.id == correction.id } },
                         undo: { $0.weights.append(correction) }, message: L.t("notice.saved"))
    }

    func deleteWeight(_ weight: WeightEntry) async throws {
        guard weight.source == .manual else { return }
        try await update({ $0.weights.removeAll { $0.id == weight.id } },
                         undo: { $0.weights.append(weight) }, message: L.t("notice.deleted"))
    }

    func savePeriod(_ period: Period) async throws {
        let old = records.periods.first { $0.id == period.id }
        let today = self.today
        let pro = hasPro
        let limit = freeRecordLimit
        try await update({ records in
            guard old != nil || period.isCorrection || pro || records.periodCount < limit else {
                throw RecordError.premiumLimit
            }
            try Periods.save(period, in: &records, today: today)
        }, undo: { records in
            records.periods.removeAll { $0.id == period.id }
            if let old { records.periods.append(old) }
        }, message: L.t("notice.saved"))
    }

    func mark(_ day: Day, end: Bool) async throws {
        let old = records.periods
        let today = self.today
        let pro = hasPro
        let limit = freeRecordLimit
        try await update({ records in
            let count = records.periodCount
            try Periods.mark(day, end: end, in: &records, today: today)
            guard pro || FreeAccess.permitsGrowth(from: count, to: records.periodCount, limit: limit) else {
                throw RecordError.premiumLimit
            }
        },
                         undo: { $0.periods = old }, message: L.t("notice.saved"))
    }

    func removeCorrection(_ period: Period) async throws {
        try await update({ $0.periods.removeAll { $0.id == period.id } },
                         undo: { $0.periods.append(period) }, message: L.t("notice.saved"))
    }

    func deletePeriod(_ period: Period) async throws {
        guard !period.isCorrection else { return }
        try await update({ $0.periods.removeAll { $0.id == period.id } },
                         undo: { try Periods.save(period, in: &$0, today: Day(Date())) },
                         message: L.t("notice.deleted"))
    }

    func preferences(_ preferences: Preferences, imported: Bool = false) async throws {
        let previous = records.preferences
        var next = preferences
        if imported && !hasPro {
            next.appearance = previous.appearance
            if next.range == .all { next.range = .month }
        }
        let selected = next
        try await update({ $0.preferences = selected }, undo: { $0.preferences = previous },
                         message: imported ? L.t("notice.preset") : nil)
    }

    func acknowledgeMilestone(_ ids: [UUID]) async {
        do { try await update { $0.notifiedMilestone = ids } }
        catch { problem = error.localizedDescription }
    }

    func requestReviewIfEligible(_ request: () -> Void) {
        guard reviewEligible else { return }
        request()
        reviewGate.didRequest(version: version)
        persistReviewGate()
    }

    private var reviewSaveTime: Date {
        if Launch.isTesting, let value = ProcessInfo.processInfo.environment["WC_TEST_REVIEW_USE_DAY"],
           let day = Day(iso: value) { return day.localDate() }
        return Date()
    }

    private func persistReviewGate() {
        if let data = try? JSONEncoder().encode(reviewGate) {
            defaults.set(data, forKey: reviewStorageKey)
        }
    }

    func importCSV(_ url: URL) async {
        guard ready, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            records = try await disk.importCSV(url, today: today, pro: hasPro, limit: freeRecordLimit)
            undoChange = nil
            notice = L.t("notice.imported")
            refreshWidget()
            refreshReminders()
        } catch RecordError.premiumLimit { showPaywall = true }
        catch { problem = error is RecordError ? error.localizedDescription : L.t("error.invalidFile") }
    }

    func exportCSV() async throws -> Data {
        return try await disk.exportCSV()
    }

    func authorize(_ kinds: Set<HealthKind>) async {
        guard notebook.id == Notebook.original.id, !healthBusy, !kinds.isEmpty else { return }
        guard hasPro else {
            request(.healthImport, consumeOnConfirm: false) { Task { await self.previewHealth(kinds) } }
            return
        }
        healthBusy = true
        defer { healthBusy = false }
        do {
            if !Launch.isTesting { try await health.authorize(kinds) }
            try await update { $0.enabled.formUnion(kinds) }
            await readHealth(kinds)
        } catch { problem = L.t("error.unavailable") }
    }

    func syncHealth(_ kinds: Set<HealthKind>) async {
        guard hasPro else { await authorize(kinds); return }
        guard notebook.id == Notebook.original.id else { return }
        guard !healthBusy, !kinds.isEmpty else { return }
        healthBusy = true
        defer { healthBusy = false }
        await readHealth(kinds)
    }

    private func previewHealth(_ kinds: Set<HealthKind>) async {
        guard !healthBusy, canOffer(.healthImport), notebook.id == Notebook.original.id else { return }
        healthBusy = true
        defer { healthBusy = false }
        do {
            var staged: [HealthKind: HealthChange] = [:]
            if !Launch.isTesting { try await health.authorize(kinds) }
            for kind in kinds {
                if Launch.isTesting { staged[kind] = HealthChange(anchor: Data()) }
                else { staged[kind] = try await health.changes(kind, since: records.anchors[kind]) }
            }
            let changes = staged
            try await update { records in
                var next = records
                for (kind, change) in changes { next.apply(change, kind: kind) }
                guard FreeAccess.permitsGrowth(from: records.weightCount, to: next.weightCount),
                      FreeAccess.permitsGrowth(from: records.periodCount, to: next.periodCount) else {
                    throw RecordError.premiumLimit
                }
                records = next
            }
            recordUse(.healthImport)
            for kind in kinds {
                healthResults[kind] = kind == .weight
                    ? records.weights.filter { $0.source == .health }.count : records.flow.filter(\.hasFlow).count
                healthFailures.remove(kind)
            }
        } catch { report(error) }
    }

    private func readHealth(_ kinds: Set<HealthKind>) async {
        for kind in HealthKind.allCases where kinds.contains(kind) {
            do {
                if Launch.isTesting {
                    healthResults[kind] = kind == .weight && Launch.arguments.contains("-demo") ? 12 : 0
                } else {
                    let change = try await health.changes(kind, since: records.anchors[kind])
                    guard records.enabled.contains(kind) else { continue }
                    try await update { $0.apply(change, kind: kind) }
                    healthResults[kind] = kind == .weight
                        ? records.weights.filter { $0.source == .health }.count : records.flow.filter(\.hasFlow).count
                }
                healthFailures.remove(kind)
            } catch { healthFailures.insert(kind) }
        }
    }

    func manageHealth(_ kind: HealthKind, clear: Bool) async throws {
        guard !healthBusy else { return }
        try await update { records in
            records.enabled.remove(kind)
            if clear {
                records.anchors[kind] = nil
                if kind == .weight { records.weights.removeAll { $0.source == .health } }
                else { records.flow.removeAll() }
            }
        }
        healthFailures.remove(kind)
        if clear { healthResults[kind] = 0 }
    }

    func loadProducts() async {
        guard !Launch.isTesting, !Launch.freePeriod, !productsLoading else { return }
        productsLoading = true
        defer { productsLoading = false }
        do {
            let available = try await Product.products(for: [Launch.proID])
            products = Dictionary(uniqueKeysWithValues: available.map { ($0.id, $0) })
        } catch {
            if products.isEmpty { products = [:] }
        }
    }

    private func accept(_ transaction: StoreKit.Transaction) async throws {
        guard transaction.productID == Launch.proID || transaction.productID == Launch.trialID else { return }
        entitlement = try await purchases.apply(product: transaction.productID,
                                                 original: transaction.originalPurchaseDate,
                                                 revoked: transaction.revocationDate != nil)
        clock = Date()
        if hasPro { firstPaywall = false }
        scheduleExpiry()
        refreshReminders()
    }

    func purchasePremium() async {
        guard !purchaseBusy else { return }
        purchaseBusy = true
        defer { purchaseBusy = false }
        do {
            if products[Launch.proID] == nil { await loadProducts() }
            guard let product = products[Launch.proID] else { throw RecordError.product }
            switch try await product.purchase() {
            case .success(let result):
                guard case let .verified(transaction) = result else { throw RecordError.verification }
                try await accept(transaction)
                await transaction.finish()
                inform("notice.purchase")
            case .pending: throw RecordError.pending
            case .userCancelled: break
            @unknown default: throw RecordError.product
            }
        } catch { problem = (error as? RecordError)?.localizedDescription ?? L.t("error.product") }
    }

    func restore() async {
        guard !purchaseBusy, !Launch.isTesting else { return }
        purchaseBusy = true
        defer { purchaseBusy = false }
        do {
            try await AppStore.sync()
            var found = false
            for await result in StoreKit.Transaction.currentEntitlements {
                if case let .verified(transaction) = result,
                   [Launch.proID, Launch.trialID].contains(transaction.productID) {
                    try await accept(transaction)
                    found = true
                }
            }
            inform(found ? "notice.restored" : "notice.noPurchase")
        } catch { problem = L.t("error.product") }
    }

    private func scheduleExpiry() {
        expiryTask?.cancel()
        refreshWidget()
        guard let entitlement, !entitlement.purchasedPro, hasPro else { return }
        let seconds = max(0, entitlement.trialEnd.timeIntervalSinceNow)
        expiryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.tick()
        }
    }

    private func refreshWidget() {
        guard !Launch.isTesting else { return }
        let entitlementEnd = hasPro ? premiumEnd : nil
        let homePreview = defaults.object(forKey: "widget.preview.home") as? Date
        let lockPreview = defaults.object(forKey: "widget.preview.lock") as? Date
        let calendar = Day.calendar(.current)
        let nextDay = calendar.dateInterval(of: .day, for: clock)?.end ?? clock.addingTimeInterval(6 * 3600)
        let expiry = entitlementEnd ?? max(homePreview ?? clock, lockPreview ?? clock)
        let day = today
        Task {
            do {
                try await disk.widget(pro: entitlementEnd != nil, expiry: expiry, dataExpiry: min(expiry, nextDay), day: day,
                                      homePreview: homePreview, lockPreview: lockPreview)
                WidgetCenter.shared.reloadAllTimelines()
            } catch {
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
    }

    func activateWidgetPreview(_ feature: PremiumFeature) {
        defaults.set(Date().addingTimeInterval(3600), forKey: feature == .lockWidget ? "widget.preview.lock" : "widget.preview.home")
        refreshWidget()
    }

    private var premiumEnd: Date {
        ownsPremium || Launch.freePeriod ? .distantFuture : entitlement?.trialEnd ?? clock
    }

    func setReminders(_ next: ReminderPreferences) async {
        guard !reminderBusy else { return }
        reminderBusy = true
        defer { reminderBusy = false }
        do {
            reminderRefresh?.cancel()
            await reminderRefresh?.value
            if !Launch.isTesting && next.enabled { try await reminderScheduler.authorize() }
            if !Launch.isTesting {
                try await reminderScheduler.sync(next, extraUntil: hasPro ? premiumEnd : nil,
                                                 expectedPeriod: expectedPeriod, now: Date())
            }
            defaults.set(try JSONEncoder().encode(next), forKey: "reminders")
            reminders = next
        } catch { problem = error.localizedDescription }
    }

    func previewReminder(_ feature: PremiumFeature) async {
        if feature == .earlyReminder && (expectedPeriod.map { $0 <= today.add(1) } ?? true) {
            inform("reminders.needHistory")
            return
        }
        guard !reminderBusy else { return }
        reminderBusy = true
        defer { reminderBusy = false }
        do {
            if !Launch.isTesting {
                try await reminderScheduler.authorize()
                try await reminderScheduler.preview(feature, settings: reminders, expectedPeriod: expectedPeriod, now: Date())
            }
            recordUse(feature)
            inform("reminders.scheduled")
        } catch { problem = error.localizedDescription }
    }

    private var expectedPeriod: Day? {
        if case let .upcoming(days, _) = CycleEstimate(starts: records.periods.map(\.start), today: today) {
            return today.add(days)
        }
        return nil
    }

    private func refreshReminders() {
        guard ready, !Launch.isTesting, reminders.enabled, !reminderBusy else { return }
        let settings = reminders
        let extraUntil = hasPro ? premiumEnd : nil
        let expectedPeriod = expectedPeriod
        reminderRefresh?.cancel()
        let previous = reminderRefresh
        reminderRefresh = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            try? await reminderScheduler.sync(settings, extraUntil: extraUntil, expectedPeriod: expectedPeriod, now: Date())
        }
    }
}
