import UIKit

extension Notification.Name {
    /// Đổi tên/ảnh đại diện hồ sơ — avatar trang chủ và màn Hồ sơ nghe để vẽ lại.
    static let userProfileChanged = Notification.Name("MochyiOSUserProfileChanged")
}

/// Hồ sơ người dùng lưu trên máy: tên hiển thị + ảnh đại diện.
/// Không cần tài khoản — chỉ là thông tin trang trí ở Hồ sơ và avatar trang chủ.
enum UserProfile {
    private static let nameKey = "profile.name"

    static var displayName: String {
        get { UserDefaults.standard.string(forKey: nameKey) ?? "" }
        set {
            UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: nameKey)
            NotificationCenter.default.post(name: .userProfileChanged, object: nil)
        }
    }

    /// Tên để hiện: tên tự đặt, không thì "MilYan".
    static var resolvedName: String {
        let n = displayName
        return n.isEmpty ? "MilYan" : n
    }

    /// Chữ cái đầu cho avatar tròn (kiểu App Store).
    static var letter: String {
        String(resolvedName.prefix(1)).uppercased()
    }

    // MARK: - Ảnh đại diện (JPEG 512px trong Documents)

    private static var avatarURL: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("profile-avatar.jpg")
    }

    static var hasAvatar: Bool {
        guard let url = avatarURL else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    static var avatarImage: UIImage? {
        guard let url = avatarURL,
              let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    static func setAvatar(_ image: UIImage?) {
        guard let url = avatarURL else { return }
        if let image = image {
            // Thu nhỏ về 512px vuông cho nhẹ.
            let size = CGSize(width: 512, height: 512)
            let resized = UIGraphicsImageRenderer(size: size).image { _ in
                let scale = max(size.width / image.size.width, size.height / image.size.height)
                let w = image.size.width * scale, h = image.size.height * scale
                image.draw(in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
            }
            if let data = resized.jpegData(compressionQuality: 0.85) {
                try? data.write(to: url)
            }
        } else {
            try? FileManager.default.removeItem(at: url)
        }
        NotificationCenter.default.post(name: .userProfileChanged, object: nil)
    }

    // MARK: - Ảnh bìa tiểu sử (JPEG ~1200×480, crop giữa)

    private static var coverURL: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("profile-cover.jpg")
    }

    static var hasCover: Bool {
        guard let url = coverURL else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    static var coverImage: UIImage? {
        guard let url = coverURL,
              let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    static func setCover(_ image: UIImage?) {
        guard let url = coverURL else { return }
        if let image = image {
            // Crop giữa về tỉ lệ banner ~2.5:1 rồi thu về 1200×480.
            let size = CGSize(width: 1200, height: 480)
            let resized = UIGraphicsImageRenderer(size: size).image { _ in
                let scale = max(size.width / image.size.width, size.height / image.size.height)
                let w = image.size.width * scale, h = image.size.height * scale
                image.draw(in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
            }
            if let data = resized.jpegData(compressionQuality: 0.82) {
                try? data.write(to: url)
            }
        } else {
            try? FileManager.default.removeItem(at: url)
        }
        NotificationCenter.default.post(name: .userProfileChanged, object: nil)
    }
}
