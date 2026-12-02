import Foundation

private final class LocalizationBundle: NSObject {}

enum L {
    private static let bundle = Bundle(for: LocalizationBundle.self)
    private static let english = bundle.path(forResource: "en", ofType: "lproj").flatMap(Bundle.init(path:))

    static func t(_ key: String) -> String {
        let value = bundle.localizedString(forKey: key, value: nil, table: nil)
        guard value == key else { return value }
        return english?.localizedString(forKey: key, value: nil, table: nil) ?? key
    }

    static func f(_ key: String, _ args: CVarArg...) -> String {
        String(format: t(key), locale: .current, arguments: args)
    }

    static func number(_ value: Double, digits: Int = 1) -> String {
        value.formatted(.number.precision(.fractionLength(digits)).grouping(.never))
    }
}
