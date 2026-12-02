import SwiftUI
import UserNotifications

struct ReminderPreferences: Codable, Equatable {
    var enabled = false
    var hour = 8
    var minute = 0
    var extra = false
    var early = false

    var time: Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
    }
}

actor ReminderScheduler {
    private let center = UNUserNotificationCenter.current()
    private let daily = "weightcycle.daily"
    private let extra = "weightcycle.extra"
    private let early = "weightcycle.early"

    func authorize() async throws {
        guard try await center.requestAuthorization(options: [.alert, .sound]) else { throw RecordError.unavailable }
    }

    func sync(_ prefs: ReminderPreferences, extraUntil: Date?, expectedPeriod: Day?, now: Date) async throws {
        guard prefs.enabled else {
            center.removePendingNotificationRequests(withIdentifiers: [daily, extra, early, "preview." + extra, "preview." + early])
            return
        }
        try await schedule(daily, components: DateComponents(hour: prefs.hour, minute: prefs.minute), repeats: true)
        if let extraUntil, prefs.extra {
            try await scheduleExtra(extra, prefs: prefs, until: extraUntil, now: now)
        } else { center.removePendingNotificationRequests(withIdentifiers: [extra]) }
        if let extraUntil, prefs.early, let date = earlyDate(expectedPeriod, prefs: prefs), date > now, date < extraUntil {
            try await schedule(early, components: calendarParts(date), repeats: false)
        } else { center.removePendingNotificationRequests(withIdentifiers: [early]) }
    }

    func preview(_ feature: PremiumFeature, settings: ReminderPreferences, expectedPeriod: Day?, now: Date) async throws {
        if feature == .earlyReminder {
            guard let date = earlyDate(expectedPeriod, prefs: settings), date > now else { throw RecordError.invalidDates }
            try await schedule("preview." + early, components: calendarParts(date), repeats: false)
        } else {
            try await scheduleExtra("preview." + extra, prefs: settings, until: .distantFuture, now: now, once: true)
        }
    }

    private func scheduleExtra(_ id: String, prefs: ReminderPreferences, until: Date, now: Date, once: Bool = false) async throws {
        let time = DateComponents(hour: (prefs.hour + 8) % 24, minute: prefs.minute)
        if !once && until == .distantFuture {
            try await schedule(id, components: time, repeats: true)
        } else if let next = Calendar.current.nextDate(after: now, matching: time, matchingPolicy: .nextTime), next < until {
            try await schedule(id, components: calendarParts(next), repeats: false)
        } else { center.removePendingNotificationRequests(withIdentifiers: [id]) }
    }

    private func earlyDate(_ expected: Day?, prefs: ReminderPreferences) -> Date? {
        expected.flatMap {
            Calendar.current.date(bySettingHour: prefs.hour, minute: prefs.minute, second: 0, of: $0.add(-1).localDate())
        }
    }

    private func calendarParts(_ date: Date) -> DateComponents {
        Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
    }

    private func schedule(_ id: String, components: DateComponents, repeats: Bool) async throws {
        let content = UNMutableNotificationContent()
        content.title = L.t("app.title")
        content.body = L.t("reminders.notification")
        content.sound = .default
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: repeats)
        try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}

struct RemindersView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Page(title: L.t("reminders.title"), subtitle: nil) {
            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: Binding(get: { model.reminders.enabled }, set: { value in
                    save { $0.enabled = value }
                })) {
                    IconRow(icon: "bell.fill", tone: .amber) { Text(L.t("reminders.daily")) }
                }.accessibilityIdentifier("reminders.daily")
                if model.reminders.enabled {
                    DatePicker(selection: Binding(get: { model.reminders.time }, set: { time in
                        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
                        save {
                            $0.hour = parts.hour ?? 8
                            $0.minute = parts.minute ?? 0
                        }
                    }), displayedComponents: .hourAndMinute) { Text(L.t("reminders.time")) }
                }
            }.card()
            VStack(spacing: 8) {
                advanced("reminders.extra", feature: .extraReminder, icon: "bell.badge", keyPath: \.extra)
                Divider().padding(.leading, 49)
                advanced("reminders.early", feature: .earlyReminder, icon: "calendar.badge.clock", keyPath: \.early)
            }.card()
        }
        .disabled(model.reminderBusy)
    }

    private func advanced(_ label: String, feature: PremiumFeature, icon: String,
                          keyPath: WritableKeyPath<ReminderPreferences, Bool>) -> some View {
        IconRowButton(title: label, id: label, icon: icon, tone: .blue,
                      accessory: model.hasPro ? (model.reminders[keyPath: keyPath] ? "checkmark.circle.fill" : "circle") : "lock.fill") {
            if model.hasPro {
                save {
                    $0.enabled = true
                    $0[keyPath: keyPath].toggle()
                }
            } else {
                model.request(feature, consumeOnConfirm: false) { Task { await model.previewReminder(feature) } }
            }
        }
    }

    private func save(_ edit: (inout ReminderPreferences) -> Void) {
        var settings = model.reminders
        edit(&settings)
        let next = settings
        Task { await model.setReminders(next) }
    }
}
