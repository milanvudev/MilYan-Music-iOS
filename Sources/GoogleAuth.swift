import Foundation

extension Notification.Name {
    /// Đổi trạng thái đăng nhập (Google) — avatar trang chủ và màn cài đặt nghe để vẽ lại.
    static let cloudStateChanged = Notification.Name("MochyiOSCloudStateChanged")
}

/// Cookie phiên đăng nhập Google/YouTube lấy từ màn đăng nhập trong app (GoogleLoginViewController),
/// gắn vào mọi request InnerTube để YouTube coi request là "đã đăng nhập" — hết báo xác minh robot.
enum GoogleAuth {
    private static let cookieAccount = "google.cookies.v1"
    private static let skippedKey = "google.login.skipped"

    struct Cookie: Codable {
        let name: String
        let value: String
        let domain: String
    }

    static var cookies: [Cookie] {
        guard let raw = AppSettings.keychainRead(cookieAccount), !raw.isEmpty,
              let data = raw.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([Cookie].self, from: data)) ?? []
    }

    /// "Đã đăng nhập" = có cookie SAPISID-family trên youtube.com — thứ duy nhất
    /// đủ để ký SAPISIDHASH. Cookie Google trần (.google.com) không tính.
    static var hasCookies: Bool {
        cookies.contains { c in
            c.domain.contains("youtube.com") &&
            ["SAPISID", "__Secure-1PAPISID", "__Secure-3PAPISID"].contains(c.name)
        }
    }

    static var skipped: Bool {
        get { UserDefaults.standard.bool(forKey: skippedKey) }
        set { UserDefaults.standard.set(newValue, forKey: skippedKey) }
    }

    static func save(_ list: [Cookie]) {
        guard let data = try? JSONEncoder().encode(list),
              let raw = String(data: data, encoding: .utf8), !raw.isEmpty else { return }
        AppSettings.keychainWrite(raw, account: cookieAccount)
        NotificationCenter.default.post(name: .cloudStateChanged, object: nil)
    }

    static func clear() {
        AppSettings.keychainWrite("", account: cookieAccount)
        skipped = false
        NotificationCenter.default.post(name: .cloudStateChanged, object: nil)
    }

    /// Giá trị SAPISID để ký SAPISIDHASH — YouTube chỉ coi request là "đã đăng nhập"
    /// khi có header Authorization SAPISIDHASH; chỉ gửi Cookie vẫn bị xem là ẩn danh.
    /// Ưu tiên SAPISID, rồi tới biến thể __Secure-*PAPISID.
    static func sapisid(for url: URL) -> String? {
        guard let host = url.host?.lowercased(), !cookies.isEmpty else { return nil }
        for name in ["SAPISID", "__Secure-1PAPISID", "__Secure-3PAPISID"] {
            for c in cookies where c.name == name {
                let d = c.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                if !d.isEmpty && (host == d || host.hasSuffix("." + d)) { return c.value }
            }
        }
        return nil
    }

    /// Chuỗi header `Cookie` cho request tới `url` — chỉ gồm cookie thuộc domain đó
    /// (cookie ".youtube.com" áp cho youtube.com và mọi subdomain, giống trình duyệt).
    static func cookieHeader(for url: URL) -> String? {
        guard let host = url.host?.lowercased(), !cookies.isEmpty else { return nil }
        let pairs = cookies.compactMap { c -> String? in
            let d = c.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            guard !d.isEmpty, host == d || host.hasSuffix("." + d) else { return nil }
            return "\(c.name)=\(c.value)"
        }
        return pairs.isEmpty ? nil : pairs.joined(separator: "; ")
    }
}
