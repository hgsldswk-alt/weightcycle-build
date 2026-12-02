import SwiftUI
import WidgetKit

private struct WeightTimelineEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

private struct WeightProvider: TimelineProvider {
    func placeholder(in context: Context) -> WeightTimelineEntry {
        WeightTimelineEntry(date: .now, snapshot: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (WeightTimelineEntry) -> Void) {
        let now = Date()
        let snapshot = context.isPreview
            ? WidgetSnapshot(points: WidgetSnapshot.example, expiresAt: .distantFuture, premium: true,
                             homePreview: nil, lockPreview: nil, dataExpiresAt: nil)
            : WidgetSnapshot.load().flatMap { $0.expiresAt > now ? $0 : nil }
        completion(WeightTimelineEntry(date: now, snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WeightTimelineEntry>) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            let now = Date()
            let snapshot = WidgetSnapshot.load().flatMap { $0.expiresAt > now ? $0 : nil }
            var entries = [WeightTimelineEntry(date: now, snapshot: snapshot)]
            if let snapshot {
                let transitions = Set([snapshot.homePreview, snapshot.lockPreview, snapshot.dataExpiresAt].compactMap { $0 })
                    .filter { $0 > now && $0 < snapshot.expiresAt }.sorted()
                entries += transitions.map { WeightTimelineEntry(date: $0, snapshot: snapshot) }
                if snapshot.expiresAt < .distantFuture {
                    entries.append(WeightTimelineEntry(date: snapshot.expiresAt, snapshot: nil))
                }
            }
            completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(6 * 3600))))
        }
    }
}

private struct WeightWidgetContent: View {
    @Environment(\.widgetFamily) private var family
    let entry: WeightTimelineEntry
    private let quickLog = URL(string: "weightcycle://log")!
    private let trend = URL(string: "weightcycle://trend")!
    private var premium: Bool { entry.snapshot?.isPremium == true }
    private var locked: Bool {
        let expiry = family == .accessoryRectangular ? entry.snapshot?.lockPreview : entry.snapshot?.homePreview
        return !premium && !(expiry.map { $0 > entry.date } ?? false)
    }
    private var points: [ShapePoint] {
        if !premium { return WidgetSnapshot.example }
        if let snapshot = entry.snapshot, (snapshot.dataExpiresAt ?? snapshot.expiresAt) > entry.date {
            return snapshot.points
        }
        return []
    }

    var body: some View {
        Group {
            if family == .systemSmall {
                VStack(alignment: .leading) {
                    Text(L.t("widget.quick")).font(.headline)
                    Spacer()
                    Label(L.t("weight.log"), systemImage: "plus.circle.fill").font(.subheadline.weight(.semibold))
                }
                .widgetURL(quickLog)
            } else if family == .accessoryRectangular {
                VStack(alignment: .leading, spacing: 3) {
                    Label(L.t(locked ? "paywall.title" : "widget.trend"),
                          systemImage: locked ? "lock.fill" : "chart.xyaxis.line")
                        .font(.caption.bold())
                        .lineLimit(1)
                    if !locked, !points.isEmpty {
                        Sparkline(points: points, color: .primary).privacySensitive()
                    }
                }
                .widgetURL(URL(string: locked ? "weightcycle://lock-widget" : "weightcycle://trend")!)
            } else if locked {
                VStack(alignment: .leading) {
                    Label(L.t("widget.trend"), systemImage: "lock.fill").font(.headline)
                    Spacer()
                    Text(L.t("paywall.title")).font(.subheadline)
                }
                .widgetURL(URL(string: "weightcycle://widget")!)
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(L.t("widget.trend")).font(.headline)
                        Spacer()
                        if premium {
                            Link(destination: quickLog) {
                                Image(systemName: "plus.circle.fill").font(.title3)
                            }.accessibilityLabel(L.t("weight.log"))
                        }
                    }
                    if !points.isEmpty {
                        Sparkline(points: points).privacySensitive()
                        Text(L.t("widget.recent")).font(.caption).foregroundStyle(Theme.muted)
                        if family == .systemLarge {
                            Spacer(minLength: 4)
                            Label(L.t("widget.private"), systemImage: "lock.shield").font(.caption2)
                        }
                    } else {
                        Spacer()
                        Text(L.t("widget.neutral")).font(.subheadline).foregroundStyle(Theme.muted)
                        Spacer()
                    }
                }
                .widgetURL(trend)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .foregroundStyle(Theme.ink)
        .containerBackground(for: .widget) { Theme.paper }
    }
}

@main
struct WeightCycleWidgets: WidgetBundle {
    var body: some Widget {
        WeightCycleWidget()
        LockWeightCycleWidget()
    }
}

struct WeightCycleWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WeightCycleWidget", provider: WeightProvider()) { entry in
            WeightWidgetContent(entry: entry)
        }
        .configurationDisplayName(L.t("widget.title"))
        .description(L.t("widget.description"))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

private struct LockWeightCycleWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WeightCycleLockWidget", provider: WeightProvider()) { entry in
            WeightWidgetContent(entry: entry)
        }
        .configurationDisplayName(L.t("widget.lockScreen"))
        .description(L.t("widget.description"))
        .supportedFamilies([.accessoryRectangular])
    }
}
