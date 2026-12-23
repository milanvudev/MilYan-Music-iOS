import Foundation
import UIKit

/// Tiền tố videoId của bài lấy từ catalog Apple Music: "am:{id Apple Music}".
enum MusicSourceKind: String, CaseIterable {
    case apple = "am"
    case youtube = ""
    case spotify = "sp"
    case deezer = "dz"
    case tidal = "tidal"

    var title: String {
        switch self {
        case .apple: return "Apple Music"
        case .youtube: return "YouTube Music"
        case .spotify: return "Spotify"
        case .deezer: return "Deezer"
        case .tidal: return "Tidal"
        }
    }
}

extension Song {
    var musicSource: MusicSourceKind {
        if videoId.hasPrefix("am:") { return .apple }
        if videoId.hasPrefix("sp:") { return .spotify }
        if videoId.hasPrefix("dz:") { return .deezer }
        if videoId.hasPrefix("tidal:") { return .tidal }
        return .youtube
    }

    /// ID bài hát trên nguồn gốc (bỏ tiền tố "dz:"/"tidal:").
    var providerTrackId: String {
        guard let i = videoId.firstIndex(of: ":") else { return videoId }
        return String(videoId[videoId.index(after: i)...])
    }
}

/// Điều phối giải luồng phát theo nguồn của bài hát.
/// Catalog chính thống ("am:") phát qua Deezer → Tidal theo ISRC; KHÔNG tự fallback
/// sang YouTube — bài không khớp nguồn chính thức báo lỗi để UI mời tìm bản dự phòng
/// thủ công. Bài YouTube cũ trong thư viện vẫn phát qua InnerTube như trước.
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
        // Callback của Deezer/Tidal chạy trên URLSession queue (nền), còn caller
        // luôn chạm trạng thái player + UIKit → hop về main trước khi trả kết quả,
        // nếu không postState() gọi isIdleTimerDisabled sẽ SIGTRAP (EXC_BREAKPOINT).
        let done = { (result: Result<StreamInfo, Error>) in
            DispatchQueue.main.async { completion(result) }
        }
        let quality = AppSettings.audioQuality
        if rotate == 0, song.musicSource == .youtube, let hit = cachedStream(for: song, quality: quality) {
            done(.success(hit))
            return
        }
        switch song.musicSource {
        case .apple:
            // Catalog chuẩn: ISRC → Deezer → Tidal. Không có nguồn chính thức thì
            // báo lỗi — YouTube chỉ được tìm khi người dùng tự bấm nút dự phòng.
            deezerCatalogMatch(song: song, quality: quality) { result in
                switch result {
                case .success(let info): done(.success(info))
                case .failure:
                    TidalProvider.shared.match(song: song, quality: quality) { tidal in
                        switch tidal {
                        case .success(let info): done(.success(info))
                        case .failure(let error): done(.failure(error))
                        }
                    }
                }
            }
        case .spotify:
            SpotifyProvider.shared.resolve(song, quality: quality) { result in
                if case .success = result { done(result); return }
                // Spotify chỉ là metadata: trượt Deezer thì thử Tidal theo cùng luật ±3s.
                TidalProvider.shared.match(song: song, quality: quality, completion: done)
            }
        case .deezer:
            DeezerProvider.shared.resolve(song, quality: quality) { result in
                if case .success = result { done(result); return }
                // Bài Deezer trượt stream → thử bản Tidal khớp ISRC/tên ±3s.
                TidalProvider.shared.match(song: song, quality: quality, completion: done)
            }
        case .tidal:
            TidalProvider.shared.resolve(song, quality: quality, completion: done)
        case .youtube:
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
    }

    /// Bài catalog "am:": tra ISRC → Deezer (tra ISRC trực tiếp, không có thì tìm
    /// theo artist/track với duration ±3s). ISRC lấy từ `song.isrc`, thiếu thì tra
    /// lại Apple catalog theo tên + nghệ sĩ.
    private static func deezerCatalogMatch(song: Song, quality: AudioQuality,
                                           completion: @escaping (Result<StreamInfo, Error>) -> Void) {
        func tryISRC(_ isrc: String?) {
            guard let isrc = isrc, !isrc.isEmpty else {
                fallbackSearch()
                return
            }
            DeezerProvider.shared.trackByISRC(isrc) { result in
                switch result {
                case .success(let match):
                    guard let match = match else { fallbackSearch(); return }
                    DeezerProvider.shared.resolve(match, quality: quality) { res in
                        if case .failure = res { fallbackSearch() } else { completion(res) }
                    }
                case .failure:
                    fallbackSearch()
                }
            }
        }
        func fallbackSearch() {
            DeezerProvider.shared.searchArtistTrack(
                artist: song.artist, title: song.title,
                durationSeconds: LyricsService.seconds(song.duration)
            ) { result in
                switch result {
                case .failure(let error): completion(.failure(error))
                case .success(let match):
                    guard let match = match else {
                        completion(.failure(UpdateError(L("Không có bản phát chính thức trên Deezer/Tidal."))))
                        return
                    }
                    DeezerProvider.shared.resolve(match, quality: quality, completion: completion)
                }
            }
        }
        if let isrc = song.isrc, !isrc.isEmpty {
            tryISRC(isrc)
        } else {
            CatalogService.shared.isrc(for: song) { isrc in tryISRC(isrc) }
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

// MARK: - Deezer

/// Phát trực tiếp từ Deezer bằng cookie `arl` (lấy khi liên kết tài khoản trong Cài đặt → Tài khoản nhạc).
/// Tài khoản thường cho MP3 ~128 kbps; tài khoản HiFi cho thêm FLAC lossless (CD 16-bit/44.1 kHz).
/// Deezer không có nhạc hi-res nên không có mức Hi-Res.
final class DeezerProvider {
    static let shared = DeezerProvider()
    private init() {}

    private let session = URLSession(configuration: .ephemeral)

    var isLinked: Bool { return Keychain.get("deezer.arl") != nil }

    // MARK: Tìm kiếm (api.deezer.com công khai, không cần đăng nhập)

    func search(_ query: String, completion: @escaping (Result<[Song], Error>) -> Void) {
        guard let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://api.deezer.com/search?q=\(q)&limit=100") else {
            completion(.failure(UpdateError(L("Từ khoá tìm kiếm không hợp lệ."))))
            return
        }
        var request = URLRequest(url: url)
        request.setValue("MilYan/0.18", forHTTPHeaderField: "User-Agent")
        session.dataTask(with: request) { data, response, error in
            if let error = error { completion(.failure(error)); return }
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
                  let items = json["data"] as? [[String: Any]] else {
                completion(.failure(UpdateError(L("Deezer trả về dữ liệu không đọc được."))))
                return
            }
            let songs = items.compactMap { self.song(from: $0) }
            completion(.success(songs))
        }.resume()
    }

    /// Parse 1 item track của api.deezer.com → Song "dz:{id}" kèm ISRC.
    /// Dùng chung cho search, chart và tra theo ISRC.
    func catalogSong(from item: [String: Any]) -> Song? {
        guard let id = item["id"] as? Int else { return nil }
        let title = (item["title"] as? String) ?? ""
        let artist = (item["artist"] as? [String: Any])?["name"] as? String ?? ""
        let album = item["album"] as? [String: Any]
        let albumTitle = album?["title"] as? String ?? ""
        let cover = album?["cover_xl"] as? String ?? album?["cover_big"] as? String
        let seconds = (item["duration"] as? Int) ?? 0
        var parts = [artist]
        if !albumTitle.isEmpty { parts.append(albumTitle) }
        if seconds > 0 { parts.append(Self.mmss(seconds)) }
        let isrc = (item["isrc"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return Song(videoId: "dz:\(id)", title: title, artist: artist,
                    subtitle: parts.filter { !$0.isEmpty }.joined(separator: " · "),
                    duration: seconds > 0 ? Self.mmss(seconds) : nil,
                    thumbnailURL: cover.flatMap { URL(string: $0) },
                    explicit: item["explicit_lyrics"] as? Bool,
                    artistId: nil,
                    isrc: (isrc?.isEmpty == false) ? isrc : nil)
    }

    private func song(from item: [String: Any]) -> Song? {
        return catalogSong(from: item)
    }

    // MARK: Tra cứu catalog theo ISRC / tên chuẩn

    /// GET /track/isrc:{isrc} — trả đúng 1 bản ghi; không có thì Deezer trả
    /// {"DataException":{"code":800}} → coi như "không tìm thấy" (không phải lỗi mạng).
    func trackByISRC(_ isrc: String, completion: @escaping (Result<Song?, Error>) -> Void) {
        guard let q = isrc.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://api.deezer.com/track/isrc:\(q)") else {
            completion(.failure(UpdateError(L("Mã ISRC không hợp lệ."))))
            return
        }
        var request = URLRequest(url: url)
        request.setValue("MilYan/0.18", forHTTPHeaderField: "User-Agent")
        session.dataTask(with: request) { data, _, error in
            if let error = error { completion(.failure(error)); return }
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] else {
                completion(.failure(UpdateError(L("Deezer trả về dữ liệu không đọc được."))))
                return
            }
            if json["DataException"] != nil {
                completion(.success(nil))
                return
            }
            completion(.success(self.catalogSong(from: json)))
        }.resume()
    }

    /// Tìm dự phòng theo tên khi ISRC trượt: q=artist:"…" track:"…", chỉ nhận
    /// kết quả có duration lệch tối đa ±3 giây so với bản gốc catalog.
    func searchArtistTrack(artist: String, title: String, durationSeconds: Double,
                           completion: @escaping (Result<Song?, Error>) -> Void) {
        let q = "artist:\"\(artist)\" track:\"\(title)\""
        search(q) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let candidates):
                guard durationSeconds > 0 else {
                    completion(.success(candidates.first))
                    return
                }
                var best: (Song, Double)?
                for s in candidates {
                    let secs = LyricsService.seconds(s.duration)
                    guard secs > 0, abs(secs - durationSeconds) <= 3 else { continue }
                    let track = ImportedTrack(title: title, artist: artist, duration: durationSeconds)
                    let sc = SongMatcher.score(track: track, candidate: s)
                    if best == nil || sc > best!.1 { best = (s, sc) }
                }
                completion(.success(best?.0))
            }
        }
    }

    static func mmss(_ seconds: Int) -> String {
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    // MARK: Giải luồng phát

    /// Luồng phát: pageTrack (gw-light) lấy TRACK_TOKEN → media.deezer.com trả danh sách URL theo định dạng.
    /// Không cần đăng nhập: bản ẩn danh chỉ có MP3 nén; có cookie `arl` (Cài đặt → Tài khoản nhạc) mới mở FLAC HiFi.
    /// Chất lượng theo cài đặt: MP3 chọn bản nén, Lossless/Hi-Res/Tự động chọn FLAC nếu tài khoản có.
    func resolve(_ song: Song, quality: AudioQuality, completion: @escaping (Result<StreamInfo, Error>) -> Void) {
        let arl = Keychain.get("deezer.arl") ?? ""
        let trackId = song.providerTrackId
        let finish: (String) -> Void = { [weak self] apiToken in
            guard let self = self else { return }
            self.trackToken(arl: arl, apiToken: apiToken, trackId: trackId) { result in
                switch result {
                case .failure(let error):
                    completion(.failure(error))
                case .success(let trackToken):
                    self.streamURL(arl: arl, trackId: trackId, trackToken: trackToken, quality: quality) { urlResult in
                        switch urlResult {
                        case .failure(let error):
                            completion(.failure(error))
                        case .success(let picked):
                            var info = StreamInfo(url: picked.url,
                                                  userAgent: Web.desktopUA,
                                                  mimeType: picked.flac ? "audio/flac" : "audio/mpeg",
                                                  clientName: "Deezer \(picked.format)",
                                                  bitrate: picked.flac ? 1411 : (picked.kbps > 0 ? picked.kbps * 1000 : 128000),
                                                  sampleRate: 44100)
                            info.durationSeconds = LyricsService.seconds(song.duration)
                            self.probeLength(info) { completion(.success($0)) }
                        }
                    }
                }
            }
        }
        if arl.isEmpty {
            // Ẩn danh: gw-light chấp nhận api_token rỗng, chỉ trả định dạng miễn phí.
            finish("")
        } else {
            apiToken(arl: arl) { result in
                switch result {
                case .failure(let error): completion(.failure(error))
                case .success(let token): finish(token)
                }
            }
        }
    }

    /// api_token của gw-light: lấy từ deezer.getUserData (checkForm), giống AccountSync.
    private func apiToken(arl: String, completion: @escaping (Result<String, Error>) -> Void) {
        gwLight("deezer.getUserData", arl: arl, apiToken: "", body: [:]) { result in
            switch result {
            case .success(let json):
                if let token = json["checkForm"] as? String, !token.isEmpty {
                    completion(.success(token))
                } else {
                    completion(.success(""))
                }
            case .failure(let error):
                completion(.failure(error))
            }
        }
    }

    private func trackToken(arl: String, apiToken: String, trackId: String, completion: @escaping (Result<String, Error>) -> Void) {
        let sngId: Any = Int(trackId) ?? trackId
        gwLight("deezer.pageTrack", arl: arl, apiToken: apiToken, body: ["sng_id": sngId]) { result in
            switch result {
            case .success(let json):
                if let token = json["TRACK_TOKEN"] as? String, !token.isEmpty {
                    completion(.success(token))
                } else {
                    completion(.failure(UpdateError(L("Deezer không trả về token phát cho bài này (có thể bài chỉ phát được trong ứng dụng Deezer)."))))
                }
            case .failure(let error):
                completion(.failure(error))
            }
        }
    }

    /// Gọi API nội bộ gw-light.php của deezer.com (cookie arl).
    private func gwLight(_ method: String, arl: String, apiToken: String, body: [String: Any],
                         completion: @escaping (Result<[String: Any], Error>) -> Void) {
        guard let url = URL(string: "https://www.deezer.com/ajax/gw-light.php?method=\(method)&input=3&api_version=1.0&api_token=\(apiToken)") else {
            completion(.failure(UpdateError(L("Địa chỉ Deezer không hợp lệ."))))
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        if !arl.isEmpty { request.setValue("arl=\(arl)", forHTTPHeaderField: "Cookie") }
        request.setValue("text/plain;charset=UTF-8", forHTTPHeaderField: "Content-Type")
        request.setValue(Web.desktopUA, forHTTPHeaderField: "User-Agent")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [])
        request.timeoutInterval = 20
        session.dataTask(with: request) { data, _, error in
            if let error = error { completion(.failure(error)); return }
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
                  let results = json["results"] as? [String: Any] else {
                completion(.failure(UpdateError(L("Deezer trả về dữ liệu không đọc được."))))
                return
            }
            completion(.success(results))
        }.resume()
    }

    private struct DeezerStream {
        let url: URL
        let format: String
        let flac: Bool
        let kbps: Int
    }

    private func streamURL(arl: String, trackId: String, trackToken: String, quality: AudioQuality,
                           completion: @escaping (Result<DeezerStream, Error>) -> Void) {
        guard let url = URL(string: "https://media.deezer.com/v1/get_url?license_token=\(trackToken)&media_id=\(trackId)") else {
            completion(.failure(UpdateError(L("Địa chỉ Deezer không hợp lệ."))))
            return
        }
        var request = URLRequest(url: url)
        if !arl.isEmpty { request.setValue("arl=\(arl)", forHTTPHeaderField: "Cookie") }
        request.setValue(Web.desktopUA, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 20
        session.dataTask(with: request) { data, _, error in
            if let error = error { completion(.failure(error)); return }
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
                  let list = json["data"] as? [[String: Any]] else {
                completion(.failure(UpdateError(L("Deezer không trả về link phát (tài khoản có thể không được phép chất lượng này)."))))
                return
            }
            var candidates: [DeezerStream] = []
            for entry in list {
                guard let urlString = entry["url"] as? String, let streamURL = URL(string: urlString),
                      let format = entry["format"] as? String else { continue }
                let flac = format.uppercased().contains("FLAC")
                candidates.append(DeezerStream(url: streamURL, format: format, flac: flac, kbps: Self.formatKbps(format)))
            }
            if let picked = Self.pick(candidates, quality: quality) {
                completion(.success(picked))
            } else {
                completion(.failure(UpdateError(L("Deezer không trả về định dạng phát nào."))))
            }
        }.resume()
    }

    /// "MP3_128" → 128; "FLAC" → 1411 (ước lượng); định dạng lạ → 0.
    private static func formatKbps(_ format: String) -> Int {
        if format.uppercased().contains("FLAC") { return 1411 }
        if let range = format.range(of: "_(\\d+)$", options: .regularExpression) {
            return Int(String(format[range].dropFirst())) ?? 0
        }
        return 0
    }

    /// Chọn định dạng theo chất lượng người dùng chọn; luôn có dự phòng nếu nguồn không có đúng mức đó.
    private static func pick(_ list: [DeezerStream], quality: AudioQuality) -> DeezerStream? {
        guard !list.isEmpty else { return nil }
        func kbps(_ s: DeezerStream) -> Int { return s.kbps > 0 ? s.kbps : (s.flac ? 1411 : 128) }
        switch quality {
        case .saver:
            let compressed = list.filter { !$0.flac }
            return (compressed.isEmpty ? list : compressed).min { kbps($0) < kbps($1) }
        case .mp3:
            let compressed = list.filter { !$0.flac }
            if let best = compressed.max(by: { kbps($0) < kbps($1) }) { return best }
            return list.max { kbps($0) < kbps($1) }
        case .best, .lossless, .hiRes:
            if let flac = list.filter({ $0.flac }).max(by: { kbps($0) < kbps($1) }) { return flac }
            return list.max { kbps($0) < kbps($1) }
        }
    }

    /// HEAD request lấy Content-Length cho tải xuống; thất bại thì để 0 (vẫn phát/tải được).
    private func probeLength(_ info: StreamInfo, completion: @escaping (StreamInfo) -> Void) {
        var request = URLRequest(url: info.url)
        request.httpMethod = "HEAD"
        request.setValue(info.userAgent, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 10
        session.dataTask(with: request) { _, response, _ in
            var copy = info
            if let http = response as? HTTPURLResponse,
               let len = (http.allHeaderFields["Content-Length"] as? String) ?? (http.allHeaderFields["content-length"] as? String),
               let value = Int64(len) {
                copy.contentLength = value
            }
            DispatchQueue.main.async { completion(copy) }
        }.resume()
    }
}

// MARK: - Tidal

/// Phát trực tiếp từ Tidal bằng API key riêng (đăng ký miễn phí ở developer.tidal.com).
/// Chất lượng tự động: thử HIRES (24-bit) → LOSSLESS (FLAC CD) → HIGH → LOW theo quyền tài khoản.
final class TidalProvider {
    static let shared = TidalProvider()
    private init() {}

    private let session = URLSession(configuration: .ephemeral)
    private var tokenCache: (token: String, expiry: Date)?

    private let defaults = UserDefaults.standard

    /// Credential Tidal: ưu tiên giá trị người dùng nhập (Keychain) → giá trị
    /// inject lúc build (BundledSecrets) → rỗng = bỏ qua Tidal ngay, không gọi API.
    /// Giá trị cũ lưu plain trong UserDefaults được migrate sang Keychain một lần.
    private static func credential(_ key: String, bundled: String) -> String {
        if let v = Keychain.get(key), !v.isEmpty { return v }
        let legacy = UserDefaults.standard.string(forKey: key) ?? ""
        if !legacy.isEmpty {
            Keychain.set(legacy, for: key)
            UserDefaults.standard.removeObject(forKey: key)
            return legacy
        }
        return bundled
    }

    var clientId: String {
        get { return TidalProvider.credential("tidal.clientId", bundled: BundledSecrets.tidalClientId) }
        set {
            let v = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            Keychain.set(v.isEmpty ? nil : v, for: "tidal.clientId")
            defaults.removeObject(forKey: "tidal.clientId")
        }
    }
    var clientSecret: String {
        get { return TidalProvider.credential("tidal.clientSecret", bundled: BundledSecrets.tidalClientSecret) }
        set {
            let v = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            Keychain.set(v.isEmpty ? nil : v, for: "tidal.clientSecret")
            defaults.removeObject(forKey: "tidal.clientSecret")
        }
    }

    var isConfigured: Bool { return !clientId.isEmpty && !clientSecret.isEmpty }

    /// Key đã được nhúng sẵn lúc build (GitHub Secrets) → màn Nguồn nhạc ẩn phần nhập tay.
    var isBundled: Bool { return !BundledSecrets.tidalClientId.isEmpty && !BundledSecrets.tidalClientSecret.isEmpty }

    /// Xoá credential người dùng nhập — quay về giá trị inject lúc build (nếu có).
    func clearCredentials() {
        Keychain.set(nil, for: "tidal.clientId")
        Keychain.set(nil, for: "tidal.clientSecret")
        defaults.removeObject(forKey: "tidal.clientId")
        defaults.removeObject(forKey: "tidal.clientSecret")
        tokenCache = nil
    }

    // MARK: Tìm kiếm (Tidal OpenAPI)

    func search(_ query: String, completion: @escaping (Result<[Song], Error>) -> Void) {
        guard isConfigured else {
            completion(.failure(UpdateError(L("Nhập Tidal Client ID và Secret trong Cài đặt → Nguồn nhạc."))))
            return
        }
        accessToken { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let token):
                guard let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                      let url = URL(string: "https://openapi.tidal.com/v2/search?query=\(q)&types=TRACKS&limit=100&offset=0") else {
                    completion(.failure(UpdateError(L("Từ khoá tìm kiếm không hợp lệ."))))
                    return
                }
                var request = URLRequest(url: url)
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                request.setValue("MilYan/0.18", forHTTPHeaderField: "User-Agent")
                self.session.dataTask(with: request) { data, _, error in
                    if let error = error { completion(.failure(error)); return }
                    guard let data = data,
                          let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] else {
                        completion(.failure(UpdateError(L("Tidal trả về dữ liệu không đọc được."))))
                        return
                    }
                    let items = Self.searchItems(json)
                    let songs = items.compactMap { self.song(from: $0) }
                    completion(.success(songs))
                }.resume()
            }
        }
    }

    /// OpenAPI trả "items" là mảng ở một số phiên bản, object {tracks:[…]} ở phiên bản khác — chịu cả hai.
    private static func searchItems(_ json: [String: Any]) -> [[String: Any]] {
        if let items = json["items"] as? [[String: Any]] { return items }
        if let items = json["items"] as? [String: Any] {
            for key in ["tracks", "TRACKS", "items"] {
                if let tracks = items[key] as? [[String: Any]] { return tracks }
            }
            var tracks: [[String: Any]] = []
            for value in items.values {
                if let list = value as? [[String: Any]] {
                    tracks.append(contentsOf: list.filter { ($0["title"] as? String) != nil && $0["id"] != nil })
                }
            }
            return tracks
        }
        if let tracks = json["tracks"] as? [[String: Any]] { return tracks }
        return []
    }

    private func song(from item: [String: Any]) -> Song? {
        guard let rawId = item["id"] else { return nil }
        let id = "\(rawId)"
        let title = (item["title"] as? String) ?? ""
        var artist = ""
        if let artists = item["artists"] as? [[String: Any]], let first = artists.first {
            artist = first["name"] as? String ?? ""
        }
        if artist.isEmpty, let a = item["artist"] as? [String: Any] {
            artist = a["name"] as? String ?? ""
        }
        var seconds = 0
        if let d = item["duration"] as? Int {
            // Tidal OpenAPI trả duration tính bằng mili-giây ở một số phiên bản, giây ở phiên bản khác.
            seconds = d > 10000 ? d / 1000 : d
        } else if let d = item["duration"] as? Double {
            seconds = Int(d > 10000 ? d / 1000 : d)
        } else if let d = item["duration"] as? String, let v = Double(d) {
            seconds = Int(v > 10000 ? v / 1000 : v)
        }
        var thumb: URL?
        var cover = item["cover"] as? String ?? ""
        if cover.isEmpty, let album = item["album"] as? [String: Any] {
            cover = album["cover"] as? String ?? ""
        }
        if !cover.isEmpty {
            thumb = URL(string: "https://resources.tidal.com/images/\(cover)/640x640.jpg")
        }
        var parts = [artist]
        if seconds > 0 { parts.append(DeezerProvider.mmss(seconds)) }
        return Song(videoId: "tidal:\(id)", title: title, artist: artist,
                    subtitle: parts.filter { !$0.isEmpty }.joined(separator: " · "),
                    duration: seconds > 0 ? DeezerProvider.mmss(seconds) : nil,
                    thumbnailURL: thumb,
                    explicit: item["explicit"] as? Bool ?? item["explicit_lyrics"] as? Bool,
                    artistId: nil,
                    isrc: (item["isrc"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Khớp bài catalog Apple ("am:") sang bản Tidal: tìm theo tên + nghệ sĩ,
    /// chỉ nhận kết quả duration lệch ≤ ±3 giây, ưu tiên trùng ISRC.
    func match(song: Song, quality: AudioQuality, completion: @escaping (Result<StreamInfo, Error>) -> Void) {
        // Không có credentials → bỏ qua Tidal ngay, không gọi API, báo lỗi chung
        // để UI hiện trạng thái "không có nguồn phát chính thức".
        guard isConfigured else {
            completion(.failure(UpdateError(L("Không có bản phát chính thức trên Deezer/Tidal."))))
            return
        }
        search("\(song.title) \(song.artist)") { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let candidates):
                let targetSecs = LyricsService.seconds(song.duration)
                var pool = candidates
                if targetSecs > 0 {
                    pool = candidates.filter {
                        let s = LyricsService.seconds($0.duration)
                        return s > 0 && abs(s - targetSecs) <= 3
                    }
                }
                // Ưu tiên bản trùng ISRC trước, rồi mới tới chấm điểm tên/nghệ sĩ.
                var best: Song?
                var bestScore = 0.0
                let track = ImportedTrack(title: song.title, artist: song.artist,
                                          duration: targetSecs > 0 ? targetSecs : nil)
                for s in pool {
                    var sc = SongMatcher.score(track: track, candidate: s)
                    if let want = song.isrc, !want.isEmpty, s.isrc == want { sc += 1.0 }
                    if sc > bestScore { bestScore = sc; best = s }
                }
                guard let best = best, bestScore >= 0.5 else {
                    completion(.failure(UpdateError(L("Không có bản phát chính thức trên Deezer/Tidal."))))
                    return
                }
                self.resolve(best, quality: quality, completion: completion)
            }
        }
    }

    // MARK: Token (client credentials)

    private func accessToken(completion: @escaping (Result<String, Error>) -> Void) {
        if let cache = tokenCache, cache.expiry > Date().addingTimeInterval(120) {
            completion(.success(cache.token))
            return
        }
        guard let url = URL(string: "https://auth.tidal.com/v1/oauth2/token") else {
            completion(.failure(UpdateError(L("Địa chỉ Tidal không hợp lệ."))))
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        let basic = Data("\(clientId):\(clientSecret)".utf8).base64EncodedString()
        request.setValue("Basic \(basic)", forHTTPHeaderField: "Authorization")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = "grant_type=client_credentials".data(using: .utf8)
        request.timeoutInterval = 20
        session.dataTask(with: request) { [weak self] data, _, error in
            guard let self = self else { return }
            if let error = error { completion(.failure(error)); return }
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
                  let token = json["access_token"] as? String else {
                completion(.failure(UpdateError(L("Tidal không cấp token — kiểm tra lại Client ID/Secret."))))
                return
            }
            let expires = (json["expires_in"] as? Int) ?? 3600
            self.tokenCache = (token, Date().addingTimeInterval(TimeInterval(expires)))
            completion(.success(token))
        }.resume()
    }

    /// Kiểm tra Client ID/Secret có lấy được token không (dùng trong màn Cài đặt → Nguồn nhạc).
    func validate(completion: @escaping (Result<Void, Error>) -> Void) {
        guard isConfigured else {
            completion(.failure(UpdateError(L("Nhập Tidal Client ID và Secret trước."))))
            return
        }
        accessToken { result in
            switch result {
            case .success: completion(.success(()))
            case .failure(let error): completion(.failure(error))
            }
        }
    }

    // MARK: Giải luồng phát

    /// playbackinfopostpaywall/v4 trả manifest chứa danh sách URL theo codec.
    /// Thứ tự mức chất lượng theo cài đặt; mức không khả dụng sẽ tự thử mức thấp hơn.
    func resolve(_ song: Song, quality: AudioQuality, completion: @escaping (Result<StreamInfo, Error>) -> Void) {
        guard isConfigured else {
            completion(.failure(UpdateError(L("Nhập Tidal Client ID và Secret trong Cài đặt → Nguồn nhạc."))))
            return
        }
        let qualities = Self.qualities(for: quality)
        accessToken { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let token):
                self.tryQualities(qualities, index: 0, token: token, trackId: song.providerTrackId,
                                  song: song, completion: completion)
            }
        }
    }

    private func tryQualities(_ qualities: [String], index: Int, token: String, trackId: String,
                              song: Song, completion: @escaping (Result<StreamInfo, Error>) -> Void) {
        guard index < qualities.count else {
            completion(.failure(UpdateError(L("Tidal không có luồng phát nào cho bài này (kiểm tra quyền tài khoản)."))))
            return
        }
        let quality = qualities[index]
        guard let url = URL(string: "https://api.tidal.com/v1/tracks/\(trackId)/playbackinfopostpaywall/v4?playbackmode=STREAM&assetpresentation=FULL&audioquality=\(quality)&prefetch=false") else {
            completion(.failure(UpdateError(L("Địa chỉ Tidal không hợp lệ."))))
            return
        }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("MilYan/0.18", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 20
        session.dataTask(with: request) { [weak self] data, _, error in
            guard let self = self else { return }
            if let error = error { completion(.failure(error)); return }
            if let picked = self.pickStream(data: data) {
                var info = StreamInfo(url: picked.url,
                                      userAgent: Web.desktopUA,
                                      mimeType: picked.mime,
                                      clientName: "Tidal \(quality)",
                                      bitrate: picked.bitrate,
                                      sampleRate: picked.sampleRate)
                info.durationSeconds = LyricsService.seconds(song.duration)
                self.probeLength(info) { final in completion(.success(final)) }
                return
            }
            // Mức này không khả dụng → thử mức thấp hơn.
            self.tryQualities(qualities, index: index + 1, token: token, trackId: trackId,
                              song: song, completion: completion)
        }.resume()
    }

    /// MP3 trên Tidal không có sẵn: chọn luồng nén tốt nhất (HIGH) rồi LOW; Lossless/Hi-Res theo đúng tên mức.
    private static func qualities(for quality: AudioQuality) -> [String] {
        switch quality {
        case .saver: return ["LOW", "HIGH"]
        case .mp3: return ["HIGH", "LOW"]
        case .lossless: return ["LOSSLESS", "HIRES", "HIGH", "LOW"]
        case .hiRes, .best: return ["HIRES", "LOSSLESS", "HIGH", "LOW"]
        }
    }

    private struct TidalStream {
        let url: URL
        let mime: String
        let bitrate: Int
        let sampleRate: Int
    }

    /// Tìm URL phát trong manifest: chấp nhận cả manifest là JSON string lẫn object, và cả khoá "urls" ở gốc.
    private func pickStream(data: Data?) -> TidalStream? {
        guard let data = data,
              let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] else { return nil }

        var manifest: [String: Any]?
        if let m = json["manifest"] as? [String: Any] {
            manifest = m
        } else if let m = json["manifest"] as? String,
                  let inner = try? JSONSerialization.jsonObject(with: Data(m.utf8), options: []) as? [String: Any] {
            manifest = inner
        }
        let containers = [manifest, json].compactMap { $0 }
        var urls: [[String: Any]] = []
        var container: [String: Any] = [:]
        for candidate in containers {
            if let found = Self.findURLs(in: candidate), !found.urls.isEmpty {
                urls = found.urls
                container = found.container
                break
            }
        }
        guard !urls.isEmpty else { return nil }

        var best: TidalStream?
        var bestScore = -1
        for entry in urls {
            guard let urlString = entry["url"] as? String, let streamURL = URL(string: urlString) else { continue }
            let codec = ((entry["codec"] as? String) ?? (entry["mimeType"] as? String) ?? (container["codecs"] as? String) ?? "").lowercased()
            let mime = ((container["mimeType"] as? String) ?? (entry["mimeType"] as? String) ?? "").lowercased()
            let (type, score) = Self.classify(codec: codec, mime: mime)
            if score > bestScore {
                bestScore = score
                best = TidalStream(url: streamURL, mime: type, bitrate: Self.bitrate(codec: codec, sampleRate: 0), sampleRate: 0)
            }
        }
        return best
    }

    /// Tìm khoá "urls" ở bất kỳ độ sâu nào trong manifest (cấu trúc Tidal thay đổi theo phiên bản).
    private static func findURLs(in node: Any) -> (urls: [[String: Any]], container: [String: Any])? {
        if let dict = node as? [String: Any] {
            if let urls = dict["urls"] as? [[String: Any]] { return (urls, dict) }
            for value in dict.values {
                if let found = findURLs(in: value) { return found }
            }
        } else if let array = node as? [Any] {
            for value in array {
                if let found = findURLs(in: value) { return found }
            }
        }
        return nil
    }

    /// flac > mqa > mp4/aac > khác.
    private static func classify(codec: String, mime: String) -> (String, Int) {
        let hay = codec + " " + mime
        if hay.contains("flac") { return ("audio/flac", 400) }
        if hay.contains("hires") || hay.contains("mqa") { return ("audio/flac", 450) }
        if hay.contains("mp4") || hay.contains("aac") || hay.contains("alac") { return ("audio/mp4", 300) }
        if hay.contains("mp3") || hay.contains("mpeg") { return ("audio/mpeg", 200) }
        return ("application/octet-stream", 100)
    }

    private static func bitrate(codec: String, sampleRate: Int) -> Int {
        let c = codec.lowercased()
        if c.contains("flac") || c.contains("hires") || c.contains("mqa") { return 0 } // không rõ, UI tự ghi codec
        if c.contains("aac") || c.contains("mp4") { return 320000 }
        if c.contains("mp3") || c.contains("mpeg") { return 128000 }
        return 0
    }

    private func probeLength(_ info: StreamInfo, completion: @escaping (StreamInfo) -> Void) {
        var request = URLRequest(url: info.url)
        request.httpMethod = "HEAD"
        request.setValue(info.userAgent, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 10
        session.dataTask(with: request) { _, response, _ in
            var copy = info
            if let http = response as? HTTPURLResponse,
               let len = (http.allHeaderFields["Content-Length"] as? String) ?? (http.allHeaderFields["content-length"] as? String),
               let value = Int64(len) {
                copy.contentLength = value
            }
            DispatchQueue.main.async { completion(copy) }
        }.resume()
    }
}

// MARK: - Spotify

/// Spotify chỉ làm catalog (tìm kiếm + metadata): API không cấp link audio nên khi phát,
/// bài "sp:" được ghép sang nguồn audio khác — thử Deezer trước (có thể lossless),
/// không khớp thì tìm bài tương ứng trên YouTube Music.
final class SpotifyProvider {
    static let shared = SpotifyProvider()
    private init() {}

    private let session = URLSession(configuration: .ephemeral)
    private var tokenCache: (token: String, expiry: Date)?
    private let defaults = UserDefaults.standard

    /// Client ID/Secret đi kèm app; có thể ghi đè trong Cài đặt → Nguồn nhạc.
    static let fallbackClientId = "bc1ce52a11864e8bbb7e728965433b8b"
    static let fallbackClientSecret = "79ed682c167f48d48811d19398c4b1fd"

    var clientId: String {
        get {
            let v = (defaults.string(forKey: "spotify.clientId") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return v.isEmpty ? SpotifyProvider.fallbackClientId : v
        }
        set { defaults.set(newValue, forKey: "spotify.clientId") }
    }

    var clientSecret: String {
        get {
            let v = (defaults.string(forKey: "spotify.clientSecret") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return v.isEmpty ? SpotifyProvider.fallbackClientSecret : v
        }
        set { defaults.set(newValue, forKey: "spotify.clientSecret") }
    }

    var isConfigured: Bool { return !clientId.isEmpty && !clientSecret.isEmpty }

    // MARK: Token (client credentials)

    private func accessToken(completion: @escaping (Result<String, Error>) -> Void) {
        if let cache = tokenCache, cache.expiry > Date().addingTimeInterval(120) {
            completion(.success(cache.token))
            return
        }
        guard let url = URL(string: "https://accounts.spotify.com/api/token") else {
            completion(.failure(UpdateError(L("Địa chỉ Spotify không hợp lệ."))))
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        let basic = Data("\(clientId):\(clientSecret)".utf8).base64EncodedString()
        request.setValue("Basic \(basic)", forHTTPHeaderField: "Authorization")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = "grant_type=client_credentials".data(using: .utf8)
        request.timeoutInterval = 20
        session.dataTask(with: request) { [weak self] data, _, error in
            guard let self = self else { return }
            if let error = error { completion(.failure(error)); return }
            var json: [String: Any]?
            if let data = data {
                json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any]
            }
            guard let token = json?["access_token"] as? String else {
                let detail = (json?["error_description"] as? String) ?? (json?["error"] as? String)
                let msg = detail.map { "Spotify: \($0)" } ?? L("Spotify không cấp token — kiểm tra lại Client ID.")
                completion(.failure(UpdateError(msg)))
                return
            }
            let expires = (json?["expires_in"] as? Int) ?? 3600
            self.tokenCache = (token, Date().addingTimeInterval(TimeInterval(expires)))
            completion(.success(token))
        }.resume()
    }

    /// Kiểm tra Client ID/Secret có lấy được token không (dùng trong màn Cài đặt → Nguồn nhạc).
    func validate(completion: @escaping (Result<Void, Error>) -> Void) {
        guard isConfigured else {
            completion(.failure(UpdateError(L("Nhập Spotify Client ID và Secret trước."))))
            return
        }
        accessToken { result in
            switch result {
            case .success: completion(.success(()))
            case .failure(let error): completion(.failure(error))
            }
        }
    }

    // MARK: Tìm kiếm (catalog công khai, không cần tài khoản nghe)

    func search(_ query: String, completion: @escaping (Result<[Song], Error>) -> Void) {
        guard isConfigured else {
            completion(.failure(UpdateError(L("Nhập Spotify Client ID và Secret trong Cài đặt → Nguồn nhạc."))))
            return
        }
        accessToken { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let token):
                var c = URLComponents(string: "https://api.spotify.com/v1/search")
                c?.queryItems = [
                    URLQueryItem(name: "q", value: query),
                    URLQueryItem(name: "type", value: "track"),
                    URLQueryItem(name: "limit", value: "50"),
                    URLQueryItem(name: "market", value: "VN")
                ]
                guard let url = c?.url else {
                    completion(.failure(UpdateError(L("Từ khoá tìm kiếm không hợp lệ."))))
                    return
                }
                var request = URLRequest(url: url)
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                request.setValue("MilYan/0.18", forHTTPHeaderField: "User-Agent")
                self.session.dataTask(with: request) { data, _, error in
                    if let error = error { completion(.failure(error)); return }
                    guard let data = data,
                          let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
                          let tracks = ((json["tracks"] as? [String: Any])?["items"] as? [[String: Any]]) else {
                        completion(.failure(UpdateError(L("Spotify trả về dữ liệu không đọc được."))))
                        return
                    }
                    let songs = tracks.compactMap { self.song(from: $0) }
                    completion(.success(songs))
                }.resume()
            }
        }
    }

    private func song(from item: [String: Any]) -> Song? {
        guard let id = item["id"] as? String, !id.isEmpty else { return nil }
        let title = (item["name"] as? String) ?? ""
        let artists = (item["artists"] as? [[String: Any]])?.compactMap { $0["name"] as? String } ?? []
        let artist = artists.joined(separator: ", ")
        let album = item["album"] as? [String: Any]
        let albumTitle = album?["name"] as? String ?? ""
        // Spotify trả nhiều kích thước ảnh, lấy ảnh nhỏ nhất đủ nét (~64px) cho thumbnail.
        var thumb: URL?
        if let images = album?["images"] as? [[String: Any]],
           let smallest = images.min(by: { (($0["width"] as? Int) ?? 0) < (($1["width"] as? Int) ?? 0) }),
           let u = smallest["url"] as? String {
            thumb = URL(string: u)
        }
        let ms = (item["duration_ms"] as? Int) ?? 0
        let seconds = ms / 1000
        var parts = [artist]
        if !albumTitle.isEmpty { parts.append(albumTitle) }
        if seconds > 0 { parts.append(DeezerProvider.mmss(seconds)) }
        return Song(videoId: "sp:\(id)", title: title, artist: artist,
                    subtitle: parts.filter { !$0.isEmpty }.joined(separator: " · "),
                    duration: seconds > 0 ? DeezerProvider.mmss(seconds) : nil,
                    thumbnailURL: thumb,
                    explicit: nil,
                    artistId: nil)
    }

    // MARK: Giải luồng phát — ghép sang nguồn audio khác

    /// Spotify không có link audio: ưu tiên bản Deezer ĐÚNG là bài này (có thể FLAC lossless).
    /// Không có bản khớp thì báo thất bại để `StreamResolver` tìm bản YouTube Music có chấm điểm —
    /// không tự chọn bừa một bài khác dưới bìa và tên của bài đã bấm.
    func resolve(_ song: Song, quality: AudioQuality, completion: @escaping (Result<StreamInfo, Error>) -> Void) {
        deezerMatch(song: song, quality: quality, completion: completion)
    }

    /// Tìm bài Deezer khớp tên + nghệ sĩ + độ dài (cùng bộ chấm điểm với YouTube).
    /// Trước đây chỉ chọn bài có độ dài gần nhất trong kết quả, không so tên → phát hẳn một bài khác.
    private func deezerMatch(song: Song, quality: AudioQuality,
                             completion: @escaping (Result<StreamInfo, Error>) -> Void) {
        DeezerProvider.shared.search("\(song.artist) \(song.title)") { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let candidates):
                guard let match = StreamResolver.bestMatch(song, in: candidates) else {
                    completion(.failure(UpdateError(L("Không tìm thấy bản Deezer khớp."))))
                    return
                }
                DeezerProvider.shared.resolve(match, quality: quality, completion: completion)
            }
        }
    }
}

// MARK: - Bản phát dự phòng YouTube (CHỈ khi người dùng bấm nút)

/// Tìm bản YouTube Music cho bài catalog khi Deezer/Tidal không có — lọc cứng:
/// kênh Topic/VEVO được cộng điểm, duration lệch ≤ ±3 giây, loại mọi từ khoá
/// biến thể (AI cover, lofi, 8D, slowed, reverb, tiktok, sped up, nightcore…).
/// Không bao giờ được gọi tự động — chỉ từ nút "Tìm bản phát dự phòng".
enum YouTubeManualMatch {
    /// Từ khoá rác/biến thể — khớp nguyên từ trong title + subtitle + artist.
    private static let junk: [String] = [
        "ai", "ai cover", "ai song", "ai generated", "ai music", "suno", "udio",
        "lofi", "lo-fi", "lo fi", "8d", "slowed", "reverb", "tiktok",
        "sped up", "speed up", "nightcore", "karaoke", "off vocal",
        "1 hour", "full album", "lien khuc", "tong hop", "medley"
    ]

    /// Kênh chính thức: "… - Topic", "VEVO", hoặc tên kênh trùng tên nghệ sĩ.
    private static func isOfficialChannel(_ song: Song) -> Bool {
        let text = SongMatcher.normalize(song.subtitle + " " + song.artist)
        if text.contains("topic") || text.contains("vevo") { return true }
        let artist = SongMatcher.normalize(song.artist)
        return !artist.isEmpty && text.contains(artist)
    }

    private static func hasJunk(_ song: Song) -> Bool {
        let text = SongMatcher.normalize(song.title + " " + song.subtitle + " " + song.artist)
        for word in junk {
            let needle = SongMatcher.normalize(word)
            if text.contains(" " + needle) || text.hasPrefix(needle + " ") || text == needle { return true }
        }
        return false
    }

    /// Tìm bản YouTube phù hợp nhất; completion trên main.
    static func find(song: Song, completion: @escaping (Result<Song, Error>) -> Void) {
        InnerTube.shared.search("\(song.title) \(song.artist)") { result in
            switch result {
            case .failure(let error):
                DispatchQueue.main.async { completion(.failure(error)) }
            case .success(let found):
                let secs = LyricsService.seconds(song.duration)
                var best: (Song, Double)?
                for s in found {
                    guard !hasJunk(s) else { continue }
                    let sSecs = LyricsService.seconds(s.duration)
                    if secs > 0 && sSecs > 0 && abs(sSecs - secs) > 3 { continue }
                    if secs > 0 && sSecs <= 0 { continue }   // thiếu duration không tin được
                    var sc = SongMatcher.score(track: ImportedTrack(title: song.title, artist: song.artist,
                                                                    duration: secs > 0 ? secs : nil),
                                               candidate: s)
                    if sc < 0.5 { continue }
                    if isOfficialChannel(s) { sc += 0.5 }
                    if best == nil || sc > best!.1 { best = (s, sc) }
                }
                if let match = best?.0 {
                    DispatchQueue.main.async { completion(.success(match)) }
                } else {
                    DispatchQueue.main.async {
                        completion(.failure(UpdateError(L("Không tìm thấy bản YouTube phù hợp (đúng tên, đúng độ dài, kênh chính thức)."))))
                    }
                }
            }
        }
    }
}
