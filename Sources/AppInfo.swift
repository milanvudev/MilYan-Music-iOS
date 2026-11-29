import UIKit

/// Thông tin bản dựng đang chạy (đọc từ Info.plist do build.sh ghi vào).
enum AppInfo {
    private static func string(_ key: String) -> String? {
        return Bundle.main.object(forInfoDictionaryKey: key) as? String
    }

    static var version: String { return string("CFBundleShortVersionString") ?? "?" }
    static var build: Int { return Int(string("CFBundleVersion") ?? "") ?? 0 }
    static var commit: String { return string("MochyBuildCommit") ?? "" }
    /// Kênh mà bản dựng này được phát hành ("stable" hoặc "dev").
    static var builtChannel: String { return string("MochyChannel") ?? "stable" }
    /// Cài bằng .deb (jailbreak) thì app nằm trong /Applications.
    static var isJailbreakInstall: Bool { return Bundle.main.bundlePath.hasPrefix("/Applications/") }
    static var osVersion: String { return UIDevice.current.systemVersion }
}

enum AudioQuality: Int {
    case best = 0      // Tự động: mức cao nhất nguồn đó có
    case saver = 1     // Tiết kiệm: mức nén thấp nhất
    case mp3 = 2       // MP3 / nén (Tidal không có MP3 nên dùng AAC nén)
    case lossless = 3  // Lossless (FLAC CD)
    case hiRes = 4     // Hi-Res (chỉ Tidal có; nguồn khác tự xuống mức gần nhất)

    var title: String {
        switch self {
        case .best: return L("Tự động")
        case .saver: return L("Tiết kiệm")
        case .mp3: return "MP3"
        case .lossless: return "Lossless"
        case .hiRes: return "Hi-Res"
        }
    }
}

/// Cài đặt người dùng, lưu trong UserDefaults.
enum PlayerBlur: Int {
    case auto = 0, light, dark
    var title: String {
        switch self {
        case .auto: return L("Tự động theo ảnh bìa")
        case .light: return L("Sáng")
        case .dark: return L("Tối")
        }
    }
}

enum AppSettings {
    private static let defaults = UserDefaults.standard

    static var audioQuality: AudioQuality {
        get { return AudioQuality(rawValue: defaults.integer(forKey: "audio.quality")) ?? .best }
        set { defaults.set(newValue.rawValue, forKey: "audio.quality") }
    }

    /// Nguồn tìm kiếm/phát đang chọn trong tab Tìm kiếm.
    static var searchSource: MusicSourceKind {
        get {
            let raw = defaults.string(forKey: "search.source") ?? MusicSourceKind.youtube.rawValue
            return MusicSourceKind(rawValue: raw) ?? .youtube
        }
        set { defaults.set(newValue.rawValue, forKey: "search.source") }
    }

    /// Dùng video MV làm nền màn hình đang phát (nếu bài có).
    /// Màu nhấn của app đổi theo ảnh bìa bài đang phát.
    static var dynamicAccent: Bool {
        get {
            if defaults.object(forKey: "ui.dynamicAccent") == nil { return true }
            return defaults.bool(forKey: "ui.dynamicAccent")
        }
        set { defaults.set(newValue, forKey: "ui.dynamicAccent") }
    }

    /// Mã màu nhấn tự chọn ("RRGGBB"); rỗng = màu mặc định.
    static var customAccentHex: String {
        get { return defaults.string(forKey: "ui.accentHex") ?? "" }
        set { defaults.set(newValue, forKey: "ui.accentHex") }
    }

    static var videoBackdrop: Bool {
        get {
            if defaults.object(forKey: "player.video") == nil { return true }
            return defaults.bool(forKey: "player.video")
        }
        set { defaults.set(newValue, forKey: "player.video") }
    }

    /// Kiểu làm mờ phía dưới màn hình đang phát khi chưa bật lời.
    static var playerBlur: PlayerBlur {
        get { return PlayerBlur(rawValue: defaults.integer(forKey: "player.blur")) ?? .auto }
        set { defaults.set(newValue.rawValue, forKey: "player.blur") }
    }

    /// Độ đậm của lời bài hát: 0 (Light) ... 6 (Black).
    static var lyricWeight: Int {
        get {
            if defaults.object(forKey: "lyrics.weight") == nil { return RoundedFont.defaultLyricIndex }
            return min(max(defaults.integer(forKey: "lyrics.weight"), 0), 6)
        }
        set { defaults.set(min(max(newValue, 0), 6), forKey: "lyrics.weight") }
    }

    /// Ẩn các dòng lời đã hát: 0 = tự động (chỉ khi xoay ngang), 1 = luôn ẩn, 2 = luôn hiện.
    static var hidePastLyrics: Int {
        get { return min(max(defaults.integer(forKey: "lyrics.hidePast"), 0), 2) }
        set { defaults.set(min(max(newValue, 0), 2), forKey: "lyrics.hidePast") }
    }

    static var recentSearches: [String] {
        get { return defaults.stringArray(forKey: "search.recent") ?? [] }
        set { defaults.set(Array(newValue.prefix(12)), forKey: "search.recent") }
    }
}
