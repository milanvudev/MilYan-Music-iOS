import Foundation
import UIKit

/// Sao lưu và khôi phục dữ liệu của người dùng (yêu thích, playlist, lịch sử, cài đặt) ra một tệp JSON.
/// Tệp nằm trong Documents/MilYanBackup nên xem được trong ứng dụng Tệp; khôi phục luôn là GỘP, không xoá dữ liệu đang có.
enum BackupManager {
    struct Settings: Codable {
        var quality: Int
        var video: Bool
        var blur: Int
        var lyricWeight: Int
        var theme: Int
    }

    /// Hồ sơ người dùng (tên + ảnh đại diện + ảnh bìa) — ảnh là JPEG base64.
    /// Để dữ liệu này sống sót khi xoá app cài lại qua bản sao lưu ngoài container (AutoBackup).
    struct ProfilePayload: Codable {
        var name: String
        var avatar: String?
        var cover: String?
    }

    struct Envelope: Codable {
        var app: String
        var version: String
        var date: Date
        var library: Library.Store
        var settings: Settings
        var plays: [PlayRecord]?
        var profile: ProfilePayload?
    }

    static var directory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("MilYanBackup", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: nil)
        return dir
    }

    /// Data JSON của bản sao lưu hiện tại — dùng chung cho backup() và AutoBackup (ghi ra Tệp).
    static func envelopeData() -> Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return try? encoder.encode(makeEnvelope())
    }

    private static func profilePayload() -> ProfilePayload {
        ProfilePayload(name: UserProfile.displayName,
                       avatar: UserProfile.avatarImage?.jpegData(compressionQuality: 0.85)?.base64EncodedString(),
                       cover: UserProfile.coverImage?.jpegData(compressionQuality: 0.82)?.base64EncodedString())
    }

    private static func makeEnvelope() -> Envelope {
        let settings = Settings(quality: AppSettings.audioQuality.rawValue, video: AppSettings.videoBackdrop,
                                blur: AppSettings.playerBlur.rawValue, lyricWeight: AppSettings.lyricWeight, theme: Theme.mode.rawValue)
        return Envelope(app: UpdateConfig.appId, version: AppInfo.version, date: Date(),
                        library: Library.shared.snapshot(), settings: settings, plays: PlayLog.shared.records,
                        profile: profilePayload())
    }

    /// Ghi một bản sao lưu; `name` là phần tên tệp sau "MilYan-".
    @discardableResult
    static func backup(name: String) -> URL? {
        guard let data = envelopeData() else { return nil }
        let url = directory.appendingPathComponent("MilYan-\(name).json")
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    /// Sao lưu tự động mỗi khi mở app (tối đa 12 giờ một lần). Chỉ giữ một tệp "tu-dong" nên không phình ra.
    static func autoBackupIfNeeded() {
        let key = "backup.lastAuto"
        if let last = UserDefaults.standard.object(forKey: key) as? Date, Date().timeIntervalSince(last) < 12 * 3600 { return }
        let library = Library.shared
        if library.liked.isEmpty && library.playlists.isEmpty && library.history.isEmpty { return }
        DispatchQueue.global(qos: .utility).async {
            if backup(name: "tu-dong") != nil {
                UserDefaults.standard.set(Date(), forKey: key)
            }
        }
    }

    static func timestampName() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        return formatter.string(from: Date())
    }

    /// Đọc tệp sao lưu và gộp vào thư viện. Trả về số mục thêm mới hoặc thông báo lỗi.
    static func restore(from url: URL) -> Result<Int, UpdateError> {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return .failure(UpdateError(L("Không đọc được tệp."))) }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let envelope = try? decoder.decode(Envelope.self, from: data), envelope.app == UpdateConfig.appId else {
            return .failure(UpdateError(L("Đây không phải tệp sao lưu của MilYan.")))
        }
        let added = Library.shared.merge(envelope.library)
        if let plays = envelope.plays { PlayLog.shared.merge(plays) }
        // Hồ sơ (tên + ảnh) — chỉ khôi phục khi bản sao lưu có mang theo.
        if let p = envelope.profile {
            UserProfile.displayName = p.name
            if let b = p.avatar, let d = Data(base64Encoded: b), let img = UIImage(data: d) { UserProfile.setAvatar(img) }
            if let b = p.cover, let d = Data(base64Encoded: b), let img = UIImage(data: d) { UserProfile.setCover(img) }
        }
        // Cài đặt chỉ áp dụng khi máy này đang để mặc định (chưa chỉnh gì), tránh ghi đè lựa chọn mới.
        if UserDefaults.standard.object(forKey: "lyrics.weight") == nil { AppSettings.lyricWeight = envelope.settings.lyricWeight }
        if UserDefaults.standard.object(forKey: "player.blur") == nil, let blur = PlayerBlur(rawValue: envelope.settings.blur) { AppSettings.playerBlur = blur }
        return .success(added)
    }
}
