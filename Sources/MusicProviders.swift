import Foundation
import UIKit

/// Nguồn phát: YouTube Music qua InnerTube (SimpMusic-style), fallback Piped.
/// `Song.videoId` cũ có thể mang tiền tố "sp:"/"dz:"/"tidal:" — các bài đó được
/// ghép sang YouTube theo tên + nghệ sĩ khi phát.
enum MusicSourceKind: String, CaseIterable {
    case youtube = ""
    case spotify = "sp"
    case deezer = "dz"
    case tidal = "tidal"

    var title: String {
        switch self {
        case .youtube: return "YouTube Music"
        case .spotify: return "Spotify"
        case .deezer: return "Deezer"
        case .tidal: return "Tidal"
        }
    }
}

extension Song {
    var musicSource: MusicSourceKind {
        if videoId.hasPrefix("sp:") { return .spotify }
        if videoId.hasPrefix("dz:") { return .deezer }
        if videoId.hasPrefix("tidal:") { return .tidal }
        return .youtube
    }
}

/// Điều phối giải luồng phát: InnerTube trước, Piped dự phòng; bài nguồn ngoài
/// cũ (sp:/dz:/tidal:) tự ghép sang YouTube theo tên + nghệ sĩ.
enum StreamResolver {
    /// Cache link YouTube theo đúng hạn `expire` trong URL googlevideo: phát lại bài cũ,
    /// chuyển bài đã tải sẵn hoặc mở lại app đều bỏ qua được bước gọi Innertube.
    private struct CacheEntry: Codable {
        var info: StreamInfo
        var until: TimeInterval
    }
    private static var memCache: [String: CacheEntry] = [:]
    private static var diskLoaded = false
    private static let diskKey = "streamResolver.cache.v2"   // v2: entry cũ thiếu videoURL
    private static let lock = NSLock()

    static func resolve(_ song: Song, rotate: Int = 0, completion: @escaping (Result<StreamInfo, Error>) -> Void) {
        // Mọi callback đi qua main: caller (PlayerEngine, DownloadManager) chạm UIKit.
        let done = { (result: Result<StreamInfo, Error>) in
            DispatchQueue.main.async { completion(result) }
        }
        let quality = AppSettings.audioQuality
        if rotate == 0, song.musicSource == .youtube, let hit = cachedStream(for: song, quality: quality) {
            done(.success(hit))
            return
        }
        // Bài nguồn ngoài cũ (sp:/dz:/tidal:): ghép sang YouTube theo tên + nghệ sĩ.
        guard song.musicSource == .youtube else {
            youtubeMatch(song) { done($0) }
            return
        }
        InnerTube.shared.resolveStream(videoId: song.videoId, rotate: rotate) { result in
            switch result {
            case .success(let info):
                if rotate == 0 { storeStream(info, for: song, quality: quality) }
                done(.success(info))
            case .failure(let error):
                // InnerTube thất bại (bot-check/403…): thử Piped — instance
                // bên thứ ba gọi YouTube hộ nên IP user không bị check robot.
                Piped.shared.resolve(videoId: song.videoId) { piped in
                    switch piped {
                    case .success(let info):
                        if rotate == 0 { storeStream(info, for: song, quality: quality) }
                        done(.success(info))
                    case .failure:
                        done(.failure(error))
                    }
                }
            }
        }
    }

    private static func cacheKey(_ song: Song, quality: AudioQuality) -> String {
        return "\(song.videoId)#\(quality.rawValue)"
    }

    /// Hết hạn link = tham số `expire` (unix giây) trong URL googlevideo, trừ trước 2 phút cho an toàn.
    /// Không đọc được thì cache 10 phút.
    private static func expiry(of info: StreamInfo) -> TimeInterval {
        var until = Date().timeIntervalSince1970 + 600
        if let comps = URLComponents(url: info.url, resolvingAgainstBaseURL: false),
           let raw = comps.queryItems?.first(where: { $0.name == "expire" })?.value,
           let exp = TimeInterval(raw), exp > 0 {
            until = exp - 120
        }
        return until
    }

    private static func cachedStream(for song: Song, quality: AudioQuality) -> StreamInfo? {
        lock.lock()
        if !diskLoaded {
            diskLoaded = true
            if let data = UserDefaults.standard.data(forKey: diskKey),
               let disk = try? JSONDecoder().decode([String: CacheEntry].self, from: data) {
                memCache = disk
            }
        }
        let key = cacheKey(song, quality: quality)
        let now = Date().timeIntervalSince1970
        let hit = memCache[key]
        if let hit = hit, hit.until > now {
            lock.unlock()
            return hit.info
        }
        if hit != nil { memCache.removeValue(forKey: key) }
        lock.unlock()
        return nil
    }

    private static func storeStream(_ info: StreamInfo, for song: Song, quality: AudioQuality) {
        let entry = CacheEntry(info: info, until: expiry(of: info))
        guard entry.until > Date().timeIntervalSince1970 + 60 else { return }
        lock.lock()
        if !diskLoaded {
            diskLoaded = true
            if let data = UserDefaults.standard.data(forKey: diskKey),
               let disk = try? JSONDecoder().decode([String: CacheEntry].self, from: data) {
                memCache = disk
            }
        }
        // Dọn entry hết hạn để dictionary không phình.
        let now = Date().timeIntervalSince1970
        memCache = memCache.filter { $0.value.until > now }
        memCache[cacheKey(song, quality: quality)] = entry
        let snapshot = memCache
        lock.unlock()
        if let data = try? JSONEncoder().encode(snapshot) {
            UserDefaults.standard.set(data, forKey: diskKey)
        }
    }

    /// Tìm bài YouTube Music tương ứng theo tên + nghệ sĩ rồi giải luồng.
    private static func youtubeMatch(_ song: Song, completion: @escaping (Result<StreamInfo, Error>) -> Void) {
        InnerTube.shared.search("\(song.title) \(song.artist)") { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let found):
                guard let best = bestMatch(song, in: found) else {
                    completion(.failure(UpdateError(L("Không tìm thấy bản audio cho bài này."))))
                    return
                }
                // Đi qua resolve() để được cả fallback Piped khi InnerTube thất bại.
                resolve(best, completion: completion)
            }
        }
    }

    /// Chọn kết quả YouTube khớp nhất với bài gốc. Lấy `found.first` / điểm tên
    /// trùng đơn thuần có thể phát nhầm bản cover/live cùng tên (vd "We Don't
    /// Talk Anymore" có hàng chục bản) — chấm điểm bằng SongMatcher (tên + nghệ
    /// sĩ + duration) và bắt buộc trùng ít nhất 1 từ khoá nghệ sĩ.
    static func bestMatch(_ song: Song, in found: [Song]) -> Song? {
        guard !found.isEmpty else { return nil }
        let secs = LyricsService.seconds(song.duration)
        let track = ImportedTrack(title: song.title, artist: song.artist,
                                  duration: secs > 0 ? secs : nil)
        let wantArtist = Set(SongMatcher.normalize(song.artist).split(separator: " ").map(String.init))
        var best: Song?
        var bestScore = 0.0
        for s in found {
            if !wantArtist.isEmpty {
                let have = Set((SongMatcher.normalize(s.artist) + " " + SongMatcher.normalize(s.subtitle))
                    .split(separator: " ").map(String.init))
                if wantArtist.isDisjoint(with: have) { continue }
            }
            let sc = SongMatcher.score(track: track, candidate: s)
            if sc > bestScore { bestScore = sc; best = s }
        }
        // Điểm quá thấp = không có bản nào thật sự khớp — báo lỗi còn hơn phát nhầm bài.
        guard let best = best, bestScore >= 0.5 else { return nil }
        return best
    }
}

