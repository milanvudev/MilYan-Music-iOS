import UIKit

/// Các dịch vụ nhạc từng dùng để đồng bộ playlist (giờ chỉ còn làm màu ảnh bìa
/// cho playlist cũ trong thư viện).
enum MusicService: String, CaseIterable {
    case spotify, appleMusic, deezer, soundCloud, youtubeMusic

    var title: String {
        switch self {
        case .spotify: return "Spotify"
        case .appleMusic: return "Apple Music"
        case .deezer: return "Deezer"
        case .soundCloud: return "SoundCloud"
        case .youtubeMusic: return "YouTube Music"
        }
    }

    var brand: UIColor {
        switch self {
        case .spotify: return UIColor(red: 0.114, green: 0.725, blue: 0.329, alpha: 1)
        case .appleMusic: return UIColor(red: 0.98, green: 0.18, blue: 0.29, alpha: 1)
        case .deezer: return UIColor(red: 0.635, green: 0.22, blue: 1.0, alpha: 1)
        case .soundCloud: return UIColor(red: 1.0, green: 0.333, blue: 0.0, alpha: 1)
        case .youtubeMusic: return UIColor(red: 1.0, green: 0.0, blue: 0.2, alpha: 1)
        }
    }
}

/// Ảnh bìa playlist đồng bộ: ô vuông bo góc màu dịch vụ, biểu tượng nốt nhạc trắng.
enum MusicCover {
    private static var cache: [String: UIImage] = [:]

    static func image(for key: String?) -> UIImage? {
        guard let key = key, let service = MusicService(rawValue: key) else { return nil }
        if let hit = cache[key] { return hit }
        let size: CGFloat = 256
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        let image = renderer.image { ctx in
            let rect = CGRect(x: 0, y: 0, width: size, height: size)
            let colors = [service.brand.cgColor, service.brand.withAlphaComponent(0.62).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                ctx.cgContext.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 0), end: CGPoint(x: size, y: size), options: [])
            }
            let note = Icons.music(120)
            if let cg = note.cgImage {
                let target = CGRect(x: size * 0.25, y: size * 0.25, width: size * 0.5, height: size * 0.5)
                let c = ctx.cgContext
                c.saveGState()
                c.translateBy(x: 0, y: size)
                c.scaleBy(x: 1, y: -1)
                let flipped = CGRect(x: target.minX, y: size - target.maxY, width: target.width, height: target.height)
                c.clip(to: flipped, mask: cg)
                c.setFillColor(UIColor.white.cgColor)
                c.fill(rect)
                c.restoreGState()
            }
        }
        cache[key] = image
        return image
    }
}

/// Lưu chuỗi bí mật (token) trong Keychain; nếu bản cài không có quyền Keychain thì dùng UserDefaults.
enum Keychain {
    private static let service = "com.puc.mochyios.accounts"

    static func set(_ value: String?, for key: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrService as String: service,
                                   kSecAttrAccount as String: key]
        SecItemDelete(base as CFDictionary)
        UserDefaults.standard.removeObject(forKey: "kc." + key)
        guard let value = value else { return }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        if SecItemAdd(add as CFDictionary, nil) != errSecSuccess {
            UserDefaults.standard.set(value, forKey: "kc." + key)
        }
    }

    static func get(_ key: String) -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: key,
                                    kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        var result: AnyObject?
        if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data,
           let text = String(data: data, encoding: .utf8) {
            return text
        }
        return UserDefaults.standard.string(forKey: "kc." + key)
    }
}
