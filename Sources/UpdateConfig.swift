import Foundation

/// Danh tính gói app và trang mã nguồn, cố định ở đây.
enum UpdateConfig {
    static let appId = "com.milyan.music"
    static let repoPage = "https://github.com/milanvudev/MilYan-Music-iOS"
}

struct UpdateError: Error, LocalizedError {
    let message: String
    let notFound: Bool
    let cancelled: Bool

    init(_ message: String, notFound: Bool = false, cancelled: Bool = false) {
        self.message = message
        self.notFound = notFound
        self.cancelled = cancelled
    }

    var errorDescription: String? { return message }
}
