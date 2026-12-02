import UIKit

enum RecordReport {
    @MainActor
    static func render(_ records: Records) -> Data {
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        let daily = Trend.daily(records.weights)
        let days = daily.keys.sorted()
        let values = daily.values.map(\.kg)
        let unit = records.preferences.unit
        var rows = [L.f("report.measurements", days.count), L.f("report.periods", records.periods.count)]
        if let first = days.first, let last = days.last, let low = values.min(), let high = values.max() {
            rows += [
                L.f("chart.range", first.full, last.full),
                L.f("report.average", unit.text(values.reduce(0, +) / Double(values.count))),
                L.f("report.span", unit.text(low), unit.text(high))
            ]
        }
        return UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            context.beginPage()
            let brush = context.cgContext
            brush.setFillColor(UIColor(red: 0.60, green: 0.31, blue: 0.38, alpha: 1).cgColor)
            brush.fill(CGRect(x: 42, y: 47, width: 511, height: 6))
            draw(L.t("report.title"), on: CGRect(x: 42, y: 75, width: 511, height: 60),
                 font: .boldSystemFont(ofSize: 28))
            for (index, row) in rows.enumerated() {
                draw(row, on: CGRect(x: 42, y: 156 + 50 * CGFloat(index), width: 511, height: 44),
                     font: .systemFont(ofSize: 15))
            }
        }
    }

    @MainActor
    private static func draw(_ text: String, on rect: CGRect, font: UIFont) {
        (text as NSString).draw(with: rect, options: .usesLineFragmentOrigin,
                               attributes: [.font: font, .foregroundColor: UIColor(white: 0.16, alpha: 1)], context: nil)
    }
}
