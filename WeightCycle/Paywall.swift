import SwiftUI

struct PaywallView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    var close: (() -> Void)? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.sectionSpacing) {
                hero
                features
                comparison
            }
            .frame(maxWidth: 510)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                Spacer()
                Button {
                    if let close { close() } else { dismiss() }
                } label: {
                    Label(L.t(model.ownsPremium ? "dismiss" : "paywall.close"), systemImage: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                }
                .accessibilityIdentifier("paywall.close")
            }
            .frame(maxWidth: 510)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity)
            .background(Theme.paper)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { purchaseActions }
        .foregroundStyle(Theme.ink)
        .background(Theme.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task { await model.loadProducts() }
        .alert(L.t("error.title"), isPresented: Binding(
            get: { model.showPaywall && model.problem != nil },
            set: { if !$0 { model.problem = nil } }
        )) {
            Button(L.t("ok"), role: .cancel) { model.problem = nil }
        } message: { Text(model.problem ?? "") }
    }

    private var hero: some View {
        HeroCard {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 9) {
                    Text(L.t("paywall.title")).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("paywall.title")
                    Text(L.t("paywall.intro")).font(.subheadline).foregroundStyle(Theme.muted)
                    if model.legacyDaysLeft > 0 {
                        StatusPill(title: L.f("paywall.remaining", model.legacyDaysLeft), tone: .sage)
                    }
                }
                Spacer(minLength: 0)
                if !typeSize.isAccessibilitySize {
                    EmptyIllustration(icon: "scalemass.fill", size: 82)
                }
            }
        }
    }

    private var features: some View {
        VStack(alignment: .leading, spacing: 12) {
            feature(L.t("paywall.history"), detail: L.t("paywall.historyDetail"), icon: "clock.arrow.circlepath", tone: .blue)
            feature(L.t("chart.title"), detail: L.t("paywall.chartDetail"), icon: "chart.xyaxis.line", tone: .sage)
            feature(L.t("paywall.transfer"), detail: L.t("paywall.transferDetail"), icon: "tray.and.arrow.up", tone: .amber)
            feature(L.t("health.title"), detail: L.t("paywall.healthDetail"), icon: "heart.fill", tone: .rose)
            feature(L.t("widget.title"), detail: L.t("paywall.widgetDetail"), icon: "square.grid.2x2.fill", tone: .blue)
            feature(L.t("reminders.title"), detail: L.t("paywall.reminderDetail"), icon: "bell.badge.fill", tone: .amber)
            feature(L.t("palette.title"), detail: L.t("paywall.paletteDetail"), icon: "paintpalette.fill", tone: .rose)
            feature(L.t("notebooks.title"), detail: L.t("paywall.notebookDetail"), icon: "books.vertical.fill", tone: .sage)
        }.card(14)
    }

    private func feature(_ title: String, detail: String, icon: String, tone: AccentTone) -> some View {
        IconRow(icon: icon, tone: tone) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.bold())
                Text(detail).font(.footnote).foregroundStyle(Theme.muted)
            }
        }.accessibilityElement(children: .combine)
    }

    private var comparison: some View {
        VStack(alignment: .leading, spacing: 10) {
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 9) {
                GridRow {
                    Text(L.t("paywall.compare"))
                    Text(L.t("paywall.free"))
                    Text(L.t("paywall.premium")).foregroundStyle(Theme.link)
                }.font(.subheadline.bold())
                Divider().gridCellUnsizedAxes(.horizontal)
                comparisonRow(L.t("paywall.records"), L.t("paywall.five"), L.t("paywall.unlimited"))
                comparisonRow(L.t("history.title"), L.t("history.recent"), L.t("history.full"))
                comparisonRow(L.t("widget.title"), L.t("widget.quick"), L.t("paywall.allWidgets"))
                comparisonRow(L.t("reminders.title"), L.t("reminders.daily"), L.t("paywall.moreReminders"))
            }
        }.card(14)
    }

    private func comparisonRow(_ title: String, _ free: String, _ premium: String) -> some View {
        GridRow {
            Text(title).fontWeight(.semibold)
            Text(free).foregroundStyle(Theme.muted)
            Text(premium).foregroundStyle(Theme.link)
        }.font(.footnote)
    }

    private var purchaseActions: some View {
        VStack(spacing: 6) {
            if model.ownsPremium {
                StatusPill(title: L.t("paywall.owned"), tone: .sage)
            } else {
                let price = model.products[Launch.proID]?.displayPrice ?? (Launch.isTesting ? L.t("paywall.testPrice") : nil)
                PrimaryButton(title: price.map { L.f("paywall.buyPrice", $0) } ?? L.t("paywall.priceUnavailable"),
                              id: "paywall.buy", icon: price == nil ? "arrow.clockwise" : "sparkles") {
                    Task {
                        if price == nil { await model.loadProducts() }
                        else { await model.purchasePremium() }
                    }
                }.disabled(model.purchaseBusy)
                Text(L.t("paywall.lifetime")).font(.subheadline.weight(.semibold))
            }
            Text(L.t("paywall.terms")).font(.footnote).foregroundStyle(Theme.muted)
            Button(L.t("paywall.restore")) { Task { await model.restore() } }
                .font(.footnote.weight(.semibold))
                .frame(minHeight: 44)
                .accessibilityIdentifier("paywall.restore")
                .disabled(model.purchaseBusy)
            if model.purchaseBusy { ProgressView() }
        }
        .frame(maxWidth: 510)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 18)
        .padding(.top, 8)
        .frame(maxWidth: .infinity)
        .background(Theme.paper)
    }
}
