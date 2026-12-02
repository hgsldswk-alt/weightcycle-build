import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var selectingFile = false
    @State private var editingGoal = false
    @State private var goalText = ""
    @State private var exporting = false
    @State private var document: RecordDocument?
    @State private var exportType: UTType = .commaSeparatedText
    @State private var preparingCSV = false
    let open: (Screen) -> Void

    var body: some View {
        Page(title: L.t("settings"), subtitle: nil) {
            if !Launch.freePeriod && !model.ownsPremium {
                Button { open(.paywall) } label: {
                    HeroCard {
                        IconRow(icon: "sparkles", tone: .rose) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(L.t("paywall.title")).font(.headline)
                                Text(model.legacyDaysLeft > 0 ? L.f("paywall.remaining", model.legacyDaysLeft) : L.t("paywall.lifetime"))
                                    .font(.subheadline).foregroundStyle(Theme.muted)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right").font(.caption.bold()).accessibilityHidden(true)
                        }
                    }
                }.buttonStyle(DesignButtonStyle()).accessibilityIdentifier("settings.pro")
            }
            preferences
            VStack(alignment: .leading, spacing: 8) {
                SectionHeading(title: L.t("settings.section.records"))
                VStack(spacing: 5) {
                    IconRowButton(title: "history.title", id: "settings.history", icon: "clock.arrow.circlepath", tone: .blue) {
                        open(.history)
                    }
                    Divider().padding(.leading, 49)
                    IconRowButton(title: "notebooks.title", id: "settings.notebooks", icon: "books.vertical.fill", tone: .amber) {
                        open(.notebooks)
                    }
                    Divider().padding(.leading, 49)
                    IconRowButton(title: "health.title", id: "settings.health", icon: "heart.fill", tone: .sage) {
                        open(.health)
                    }
                }.card(12)
            }
            VStack(alignment: .leading, spacing: 8) {
                SectionHeading(title: L.t("settings.section.transfer"))
                VStack(spacing: 5) {
                    IconRowButton(title: "preset.import", id: "settings.preset", icon: "clipboard", tone: .amber) {
                        open(.code)
                    }
                    Divider().padding(.leading, 49)
                    IconRowButton(title: "preset.copy", id: "settings.copy", icon: "doc.on.doc",
                                  tone: .amber, accessory: nil) {
                        copyPreset(model)
                    }
                    Divider().padding(.leading, 49)
                    IconRowButton(title: "csv.import", id: "settings.importCSV", icon: "tray.and.arrow.down", tone: .sage) {
                        selectingFile = true
                    }
                    Divider().padding(.leading, 49)
                    IconRowButton(title: "csv.export", id: "settings.exportCSV", icon: "tray.and.arrow.up", tone: .blue) {
                        model.request(.export, consumeOnConfirm: false) {
                            guard !preparingCSV, !exporting else { return }
                            preparingCSV = true
                            Task { await exportCSV() }
                        }
                    }
                    .disabled(preparingCSV || exporting)
                    Text(L.t("csv.fields"))
                        .font(.footnote).foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 49).padding(.bottom, 4)
                        .accessibilityIdentifier("settings.csvFields")
                    Divider().padding(.leading, 49)
                    IconRowButton(title: "report.export", id: "settings.report", icon: "doc.richtext", tone: .amber) {
                        model.request(.report, consumeOnConfirm: false) {
                            exportType = .pdf
                            document = RecordDocument(data: RecordReport.render(model.records))
                            model.recordUse(.report)
                            if Launch.isTesting { model.inform("notice.reportReady"); document = nil }
                            else { exporting = true }
                        }
                    }.disabled(preparingCSV || exporting)
                }.card(12)
            }
            IconRowButton(title: "reminders.title", id: "settings.reminders", icon: "bell.fill", tone: .amber) {
                open(.reminders)
            }.card(12)
            VStack(spacing: 5) {
                IconRowButton(title: "widget.title", id: "settings.widget", icon: "square.grid.2x2", tone: .blue) {
                    open(.widget)
                }
                if !Launch.freePeriod {
                    Divider().padding(.leading, 49)
                    IconRowButton(title: "paywall.restore", id: "settings.restore", icon: "arrow.clockwise",
                                  tone: .rose, accessory: nil) {
                        Task { await model.restore() }
                    }.disabled(model.purchaseBusy)
                }
            }.card(12)
            feedback
        }
        .fileImporter(isPresented: $selectingFile, allowedContentTypes: [.commaSeparatedText]) { result in
            do {
                let url = try result.get()
                Task { await model.importCSV(url) }
            } catch { model.problem = L.t("error.invalidFile") }
        }
        .fileExporter(isPresented: $exporting, document: document,
                      contentType: exportType, defaultFilename: "WeightCycle") { result in
            document = nil
            switch result {
            case .success: model.inform(exportType == .pdf ? "notice.reportExported" : "notice.exported")
            case .failure: model.problem = L.t("error.storage")
            }
        }
    }

    private func exportCSV() async {
        defer { preparingCSV = false }
        do {
            let data = try await model.exportCSV()
            exportType = .commaSeparatedText
            document = RecordDocument(data: data)
            model.recordUse(.export)
            exporting = true
        } catch { model.problem = error.localizedDescription }
    }

    @ViewBuilder private var feedback: some View {
        let appName = Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? "Weight & Cycle"
        if let url = FeedbackEmail.url(appName: appName, version: model.version) {
            VStack(alignment: .leading, spacing: 3) {
                Link(destination: url) {
                    IconRow(icon: "envelope", tone: .blue) {
                        Text(L.t("settings.feedback")).font(.subheadline.weight(.semibold))
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.muted).accessibilityHidden(true)
                    }.contentShape(Rectangle())
                }
                .buttonStyle(DesignButtonStyle())
                .accessibilityIdentifier("settings.feedback")
                Text(FeedbackEmail.address).font(.caption).foregroundStyle(Theme.muted)
                    .padding(.leading, 49)
                    .accessibilityIdentifier("settings.feedbackEmail")
            }.card(12)
        }
    }

    private var preferences: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeading(title: L.t("settings.section.preferences"))
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    let unit = model.records.preferences.unit
                    goalText = model.records.preferences.goalKg.map { L.number(unit.display($0)) } ?? ""
                    editingGoal = true
                } label: {
                    IconRow(icon: "flag.checkered", tone: .rose) {
                        HStack {
                            Text(L.t("goal.title")).font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(model.records.preferences.goalKg.map { model.records.preferences.unit.text($0) } ?? L.t("goal.none"))
                                .font(.subheadline).foregroundStyle(Theme.muted)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("settings.goal")
                .alert(L.t("goal.title"), isPresented: $editingGoal) {
                    TextField(model.records.preferences.unit.label, text: $goalText).keyboardType(.decimalPad)
                        .accessibilityIdentifier("goal.field")
                    Button(L.t("goal.save")) {
                        let text = goalText.replacingOccurrences(of: ",", with: ".")
                        let unit = model.records.preferences.unit
                        Task { await model.setGoal(Double(text).map { unit.kilograms($0) }) }
                    }
                    if model.records.preferences.goalKg != nil {
                        Button(L.t("goal.clear"), role: .destructive) { Task { await model.setGoal(nil) } }
                    }
                    Button(L.t("goal.cancel"), role: .cancel) {}
                } message: {
                    Text(L.t("goal.hint"))
                }
                Divider().padding(.leading, 49)
                IconRow(icon: "scalemass.fill", tone: .sage) {
                    Text(L.t("settings.unit")).font(.subheadline.weight(.semibold))
                }
                Picker(L.t("settings.unit"), selection: Binding(get: { model.records.preferences.unit }, set: { unit in
                    var next = model.records.preferences
                    next.unit = unit
                    apply(next)
                })) {
                    ForEach(WeightUnit.allCases, id: \.self) { Text($0.label).tag($0) }
                }.pickerStyle(.segmented).accessibilityIdentifier("settings.unit")
                Divider().padding(.leading, 49)
                Picker(selection: Binding(get: { model.records.preferences.appearance }, set: { appearance in
                    var next = model.records.preferences
                    guard appearance != next.appearance else { return }
                    next.appearance = appearance
                    if appearance == .system { apply(next) }
                    else { model.request(.appearance) { apply(next) } }
                })) {
                    ForEach(Appearance.allCases, id: \.self) { Text($0.label).tag($0) }
                } label: {
                    IconRow(icon: "circle.lefthalf.filled", tone: .amber) { Text(L.t("settings.appearance")) }
                }
                .accessibilityIdentifier("settings.appearance")
                Divider().padding(.leading, 49)
                Menu {
                    ForEach(Palette.allCases, id: \.self) { palette in
                        Button(palette.label) {
                            guard palette != model.palette else { return }
                            if palette == .rose { model.setPalette(palette) }
                            else { model.request(.palette) { model.setPalette(palette) } }
                        }.accessibilityIdentifier("palette." + palette.rawValue)
                    }
                } label: {
                    IconRow(icon: "paintpalette.fill", tone: .rose) {
                        Text(L.t("palette.title"))
                        Spacer()
                        StatusPill(title: model.palette.label, tone: .rose)
                    }
                }.accessibilityIdentifier("settings.palette")
            }.card(12).disabled(model.busy)
        }
    }

    private func apply(_ next: Preferences) {
        Task {
            do { try await model.preferences(next) }
            catch { model.problem = error.localizedDescription }
        }
    }
}

private struct RecordDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.commaSeparatedText, .pdf]
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw RecordError.invalidFile }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct HistoryView: View {
    @EnvironmentObject private var model: AppModel
    @State private var day = Date()
    @State private var fullPreview = false
    @State private var showArchive = false
    @State private var removeWeight: WeightEntry?
    @State private var removePeriod: Period?
    let open: (Day) -> Void

    var body: some View {
        Page(title: L.t("history.title"), subtitle: L.t("history.subtitle")) {
            let all = Set(model.records.weights.map(\.day) + model.records.periods.map(\.start) + model.records.flow.filter(\.hasFlow).map(\.start))
            let full = model.hasPro || fullPreview
            let recent = all.filter { full || $0 >= model.recentStart }
            let archive = model.notebook.id == Notebook.original.id
                ? all.intersection(model.archivedDays).filter { $0 < model.recentStart } : []
            let daily = model.daily
            VStack(spacing: 10) {
                if recent.isEmpty {
                    VStack(spacing: 7) {
                        EmptyIllustration(icon: "clock.arrow.circlepath", tone: .blue)
                        Text(L.t("history.empty")).font(.subheadline).foregroundStyle(Theme.muted)
                    }
                    .frame(maxWidth: .infinity)
                    .card()
                }
                let earliest = full ? min(recent.min() ?? model.recentStart, model.recentStart) : model.recentStart
                let bounds = earliest.localDate()...model.today.localDate()
                DatePicker(selection: Binding(get: { min(bounds.upperBound, max(bounds.lowerBound, day)) }, set: { day = $0 }),
                           in: bounds, displayedComponents: .date) {
                    IconRow(icon: "calendar", tone: .blue) { Text(L.t("date")) }
                }.accessibilityIdentifier("history.date").card(12)
                ActionButton("day.open", id: "history.open", kind: .primary, icon: "calendar") {
                    open(Day(min(bounds.upperBound, max(bounds.lowerBound, day))))
                }
                if !model.hasPro {
                    IconRowButton(title: fullPreview ? "history.recent" : "history.full", id: "history.full",
                                  icon: "clock.arrow.circlepath", tone: .blue, accessory: fullPreview ? nil : "lock.fill") {
                        if fullPreview { fullPreview = false }
                        else { model.request(.history) { fullPreview = true } }
                    }.card(9)
                }
            }
            LazyVStack(spacing: 6) {
                ForEach(recent.sorted(by: >)) { date in row(date, weight: daily[date]) }
            }
            if !full && !archive.isEmpty {
                DisclosureGroup(L.t("history.archived"), isExpanded: $showArchive) {
                    LazyVStack(spacing: 6) {
                        ForEach(archive.sorted(by: >)) { date in row(date, weight: daily[date]) }
                    }
                }.card(12)
            }
            if !full {
                capacityActions(excluding: Set(archive))
            }
        }
        .confirmationDialog(L.t("record.deleteConfirm"),
                            isPresented: Binding(get: { removeWeight != nil || removePeriod != nil },
                                                 set: { if !$0 { removeWeight = nil; removePeriod = nil } }),
                            titleVisibility: .visible, presenting: (removeWeight, removePeriod)) { records in
            Button(L.t("record.delete"), role: .destructive) {
                Task {
                    do {
                        if let weight = records.0 { try await model.deleteWeight(weight) }
                        if let period = records.1 { try await model.deletePeriod(period) }
                    } catch { model.report(error) }
                }
            }
        }
    }

    @ViewBuilder private func capacityActions(excluding archive: Set<Day>) -> some View {
        let weights = model.records.weights
        let periods = model.records.periods
        let oldWeight = weights.filter { $0.source == .manual && $0.day < model.recentStart && !archive.contains($0.day) }
            .min { $0.date < $1.date }
        let oldPeriod = periods.filter { !$0.isCorrection && $0.end != nil && $0.start < model.recentStart && !archive.contains($0.start) }
            .min { $0.start < $1.start }
        if oldWeight != nil || oldPeriod != nil {
            DisclosureGroup(L.t("history.manageSpace")) {
                VStack(spacing: 8) {
                    if let oldWeight {
                        IconRowButton(title: "history.removeOldWeight", id: "history.removeOldWeight", icon: "trash", tone: .amber) {
                            removeWeight = oldWeight
                        }
                    }
                    if let oldPeriod {
                        IconRowButton(title: "history.removeOldPeriod", id: "history.removeOldPeriod", icon: "trash", tone: .amber) {
                            removePeriod = oldPeriod
                        }
                    }
                }
            }.card(12)
        }
    }

    private func row(_ date: Day, weight: WeightEntry?) -> some View {
        Button { open(date) } label: {
            IconRow(icon: weight == nil ? "drop.fill" : "scalemass.fill", tone: weight == nil ? .rose : .sage) {
                Text(date.full).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if let weight {
                    StatusPill(title: model.records.preferences.unit.text(weight.kg), tone: .sage)
                }
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.muted).accessibilityHidden(true)
            }.card(9)
        }
        .buttonStyle(DesignButtonStyle())
        .accessibilityIdentifier("history.day." + date.iso)
    }
}

@MainActor
func copyPreset(_ model: AppModel) {
    do {
        UIPasteboard.general.string = try PresetCode.encode(model.records.preferences)
        model.inform("notice.copied")
    } catch { model.problem = L.t("error.invalidCode") }
}

struct PresetView: View {
    @EnvironmentObject private var model: AppModel
    @State private var issue: String?

    var body: some View {
        Page(title: L.t("preset.import"), subtitle: nil) {
            HeroCard {
                IconRow(icon: "clipboard", tone: .amber) {
                    Text(L.t("preset.help")).font(.subheadline).foregroundStyle(Theme.muted)
                }
            }
            if let issue { Text(issue).foregroundStyle(Theme.link).accessibilityIdentifier("preset.error") }
            ActionButton("preset.paste", id: "preset.apply", kind: .primary, icon: "clipboard") {
                Task {
                    do {
                        let code = Launch.isTesting ? ProcessInfo.processInfo.environment["WC_TEST_CODE"] : UIPasteboard.general.string
                        let next = try PresetCode.decode(code ?? "")
                        try await model.preferences(next, imported: true)
                        issue = nil
                    } catch { issue = error.localizedDescription }
                }
            }.disabled(model.busy)
        }
    }
}
