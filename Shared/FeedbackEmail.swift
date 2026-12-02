import Foundation

enum FeedbackEmail {
    static let address = "2522855586@qq.com"

    static func url(appName: String, version: String) -> URL? {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = address
        components.queryItems = [URLQueryItem(name: "subject", value: "\(appName) \(version) Feedback")]
        return components.url
    }
}
