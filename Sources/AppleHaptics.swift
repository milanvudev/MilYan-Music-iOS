import UIKit
import MediaPlayer
import MediaAccessibility

/// Hỗ trợ "Music Haptics" của Apple (Cài đặt › Trợ năng › Ảnh động âm nhạc):
/// khi người dùng bật tính năng này, iOS tự phát bản nhạc xúc giác đi kèm cho các bài đã biết.
/// App chỉ cần: khai báo `MusicHapticsSupported` trong Info.plist, cung cấp ISRC qua
/// nowPlayingInfo, và theo dõi trạng thái qua MAMusicHapticsManager.
enum AppleHaptics {

    /// MAMusicHapticsManager chỉ có trên iOS 18+.
    static var managerAvailable: Bool {
        if #available(iOS 18.0, *) { return true }
        return false
    }

    /// Người dùng có đang bật "Nhạc xúc giác" trong Trợ năng không.
    static var isActive: Bool {
        guard #available(iOS 18.0, *) else { return false }
        return MAMusicHapticsManager.shared.isActive
    }

    /// Cache bền "ISRC → có bản nhạc xúc giác không" để duyệt nhanh không phải hỏi lại Apple.
    private static let cacheKey = "appleHaptics.availability.v1"
    private static let cacheLock = NSLock()

    static func cachedAvailability(isrc: String) -> Bool? {
        cacheLock.lock(); defer { cacheLock.unlock() }
        return (UserDefaults.standard.dictionary(forKey: cacheKey) as? [String: Bool])?[isrc]
    }

    private static func storeAvailability(isrc: String, _ ok: Bool) {
        cacheLock.lock()
        var dict = UserDefaults.standard.dictionary(forKey: cacheKey) as? [String: Bool] ?? [:]
        if dict.count > 4000 { dict.removeAll() }   // chống phình UserDefaults
        dict[isrc] = ok
        UserDefaults.standard.set(dict, forKey: cacheKey)
        cacheLock.unlock()
    }

    /// Bài hiện tại có bản nhạc xúc giác trong kho của Apple không (nil = chưa kiểm tra).
    private(set) static var trackAvailable: Bool?
    private static var checkedISRC = ""

    /// Trạng thái phát xúc giác do hệ thống báo qua status observer (nil = chưa có báo cáo).
    private static var playbackActive: Bool?
    private static var observerToken: AnyObject?
    private static var observing = false

    /// Gọi một lần khi app khởi động: đăng ký observer trạng thái + lắng nghe đổi cài đặt.
    static func start() {
        guard managerAvailable, !observing else { return }
        observing = true
        if #available(iOS 18.0, *) {
            observerToken = MAMusicHapticsManager.shared.addStatusObserver { isrc, active in
                DispatchQueue.main.async {
                    playbackActive = active
                    NotificationCenter.default.post(name: .appleHapticsStatusChanged, object: nil)
                }
            }
            NotificationCenter.default.addObserver(forName: MAMusicHapticsManager.activeStatusDidChangeNotification,
                                                   object: nil, queue: .main) { _ in
                playbackActive = nil
                checkedISRC = ""
                NotificationCenter.default.post(name: .appleHapticsStatusChanged, object: nil)
            }
        }
    }

    /// Kiểm tra bài có haptic track không — gọi lại mỗi khi ISRC đổi.
    static func checkAvailability(isrc: String?) {
        guard #available(iOS 18.0, *), isActive, let isrc = isrc, !isrc.isEmpty else {
            trackAvailable = nil
            return
        }
        guard isrc != checkedISRC else { return }
        checkedISRC = isrc
        trackAvailable = nil
        MAMusicHapticsManager.shared.checkHapticTrackAvailabilityForMedia(matchingCode: isrc) { available in
            DispatchQueue.main.async {
                storeAvailability(isrc: isrc, available)
                guard checkedISRC == isrc else { return }
                trackAvailable = available
                NotificationCenter.default.post(name: .appleHapticsStatusChanged, object: nil)
            }
        }
    }

    // MARK: - Duyệt bài hỗ trợ Music Haptics (Tìm kiếm / Trang chủ)

    private static let probeQueue = DispatchQueue(label: "milyan.haptics.probe")

    /// Một bài có bản nhạc xúc giác của Apple không. Trả false khi máy < iOS 18,
    /// không tra được ISRC, hoặc Apple báo không có. completion luôn trên main queue.
    static func supportsHaptics(song: Song, duration: Double = 0,
                                completion: @escaping (Bool) -> Void) {
        guard #available(iOS 18.0, *) else { completion(false); return }
        let dur = duration > 0 ? duration : LyricsService.seconds(song.duration)
        probeQueue.async {
            guard let isrc = LyricsService.isrc(for: song, duration: dur), !isrc.isEmpty else {
                DispatchQueue.main.async { completion(false) }
                return
            }
            if let cached = cachedAvailability(isrc: isrc) {
                DispatchQueue.main.async { completion(cached) }
                return
            }
            MAMusicHapticsManager.shared.checkHapticTrackAvailabilityForMedia(matchingCode: isrc) { ok in
                storeAvailability(isrc: isrc, ok)
                DispatchQueue.main.async { completion(ok) }
            }
        }
    }

    /// Lọc một danh sách ứng viên thành các bài có bản nhạc xúc giác.
    /// `limit` giới hạn số bài hỏi Apple (mỗi bài tốn 1 request ISRC Deezer + 1 check hệ thống).
    /// Mặc định 80 bài để tương thích nhiều hơn; có thể tăng thêm nếu cần.
    static func supportedSongs(from candidates: [Song], limit: Int = 80,
                               completion: @escaping ([Song]) -> Void) {
        guard #available(iOS 18.0, *), !candidates.isEmpty else {
            DispatchQueue.main.async { completion([]) }
            return
        }
        var seen = Set<String>()
        var unique: [Song] = []
        for s in candidates where seen.insert(s.videoId).inserted {
            unique.append(s)
            if unique.count >= limit { break }
        }
        let group = DispatchGroup()
        let lock = NSLock()
        var result: [Song] = []
        unique.forEach { song in
            group.enter()
            supportsHaptics(song: song) { ok in
                if ok { lock.lock(); result.append(song); lock.unlock() }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            result.sort { a, b in
                let da = Library.shared.history.first(where: { $0.song == a })?.date
                let db = Library.shared.history.first(where: { $0.song == b })?.date
                return (da ?? .distantPast) > (db ?? .distantPast)
            }
            completion(result)
        }
    }

    /// Biểu tượng trạng thái theo tài liệu Apple:
    /// `apple.haptics.and.music.note` = đang phát, `.slash` = tạm dừng,
    /// `exclamationmark.triangle` = không có bản xúc giác. nil = không áp dụng.
    static var statusSymbol: String? {
        guard managerAvailable, isActive else { return nil }
        if let ok = trackAvailable, !ok { return "apple.haptics.and.exclamationmark.triangle" }
        if let active = playbackActive {
            return active ? "apple.haptics.and.music.note" : "apple.haptics.and.music.note.slash"
        }
        return PlayerEngine.shared.isPlaying ? "apple.haptics.and.music.note" : "apple.haptics.and.music.note.slash"
    }
}

extension Notification.Name {
    static let appleHapticsStatusChanged = Notification.Name("MochyAppleHapticsStatusChanged")
}
