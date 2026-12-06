import Foundation

/// Kết quả tìm MV: link video-only + User-Agent của client đã lấy link.
struct MVStream {
    let url: URL
    let userAgent: String
    let until: TimeInterval
}

/// Dạng lưu trữ xuống đĩa (UserDefaults) — link googlevideo hết hạn sau vài giờ
/// nhưng vẫn dùng được cho các lần phát lại trong ngày.
private struct DiskMV: Codable {
    let url: URL
    let ua: String
    let until: TimeInterval
}

/// Tìm MV chính thức của bài hát trên YouTube. Entry YouTube Music thường là bản "Topic" (ảnh tĩnh),
/// MV thật là một video riêng — lấy qua search không lọc bài hát rồi chọn kết quả dạng video.
/// API giống SpotifyCanvas: cached() nil = chưa hỏi, .some(nil) = không có MV.
final class MusicVideoResolver {
    static let shared = MusicVideoResolver()

    private let lock = NSLock()
    private var results: [String: MVStream?] = [:]
    private var inflight: Set<String> = []
    private var diskLoaded = false

    /// Nạp cache MV từ lần chạy app trước — bài đã từng phát có MV là hiện ngay,
    /// khỏi search + resolve lại (trước đây cache chỉ trong RAM, mỗi lần mở app lại chờ vài giây).
    private func loadDisk() {
        guard !diskLoaded else { return }
        diskLoaded = true
        let d = UserDefaults.standard
        if let data = d.data(forKey: "mv.hits.v1"),
           let hits = try? JSONDecoder().decode([String: DiskMV].self, from: data) {
            let now = Date().timeIntervalSince1970
            lock.lock()
            for (k, v) in hits where v.until > now {
                results[k] = .some(MVStream(url: v.url, userAgent: v.ua, until: v.until))
            }
            lock.unlock()
        }
        if let data = d.data(forKey: "mv.miss.v1"),
           let miss = try? JSONDecoder().decode([String].self, from: data) {
            lock.lock()
            for k in miss where results[k] == nil { results[k] = .some(nil) }
            lock.unlock()
        }
    }

    /// Ghi cache MV ra đĩa sau mỗi lần resolve xong.
    private func persist() {
        lock.lock()
        var hits: [String: DiskMV] = [:]
        var miss: [String] = []
        let now = Date().timeIntervalSince1970
        for (k, v) in results {
            if let s = v {
                if s.until > now { hits[k] = DiskMV(url: s.url, ua: s.userAgent, until: s.until) }
            } else {
                miss.append(k)
            }
        }
        lock.unlock()
        if miss.count > 500 { miss = Array(miss.suffix(500)) }
        let d = UserDefaults.standard
        if let data = try? JSONEncoder().encode(hits) { d.set(data, forKey: "mv.hits.v1") }
        if let data = try? JSONEncoder().encode(miss) { d.set(data, forKey: "mv.miss.v1") }
    }

    /// nil = chưa hỏi; .some(nil) = bài này không có MV; .some(.some(r)) = có link MV.
    func cached(_ videoId: String) -> MVStream?? {
        loadDisk()
        lock.lock(); defer { lock.unlock() }
        guard let r = results[videoId] else { return nil }
        if let s = r, s.until <= Date().timeIntervalSince1970 {
            results.removeValue(forKey: videoId)
            return nil
        }
        return r
    }

    /// Xếp hàng tìm MV cho bài hát; completion(result) trên main (nil = không có).
    /// Gọi lại khi đang inflight thì không gọi completion — lần hỏi đầu sẽ tự refresh.
    func request(_ song: Song, completion: @escaping (MVStream?) -> Void) {
        loadDisk()
        lock.lock()
        if let hit = results[song.videoId] {
            lock.unlock()
            DispatchQueue.main.async { completion(hit) }
            return
        }
        if inflight.contains(song.videoId) { lock.unlock(); return }
        inflight.insert(song.videoId)
        lock.unlock()

        findMVId(for: song) { [weak self] mvId in
            guard let self = self else { return }
            guard let mvId = mvId else {
                self.finish(song.videoId, nil, completion)
                return
            }
            InnerTube.shared.resolveStream(videoId: mvId) { result in
                var found: MVStream?
                if case .success(let info) = result, let v = info.videoURL {
                    found = MVStream(url: v, userAgent: info.userAgent, until: MusicVideoResolver.expiry(of: v))
                }
                self.finish(song.videoId, found, completion)
            }
        }
    }

    private func finish(_ videoId: String, _ result: MVStream?, _ completion: @escaping (MVStream?) -> Void) {
        lock.lock()
        inflight.remove(videoId)
        results[videoId] = .some(result)
        lock.unlock()
        persist()
        DispatchQueue.main.async { completion(result) }
    }

    /// Hết hạn link = tham số `expire` (unix giây) trong URL googlevideo, trừ trước 2 phút.
    private static func expiry(of url: URL) -> TimeInterval {
        var until = Date().timeIntervalSince1970 + 600
        if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let raw = comps.queryItems?.first(where: { $0.name == "expire" })?.value,
           let exp = TimeInterval(raw), exp > 0 {
            until = exp - 120
        }
        return until
    }

    // MARK: - Tìm videoId của MV

    private func findMVId(for song: Song, completion: @escaping (String?) -> Void) {
        let title = LyricsService.cleanTitle(song.title)
        let artist = LyricsService.cleanArtist(song.artist)
        InnerTube.shared.music("search", extra: ["query": "\"\(title)\" \(artist)"]) { result in
            guard case .success(let json) = result else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            var candidates: [(id: String, title: String, subtitle: String)] = []
            MusicVideoResolver.collectVideos(json, into: &candidates)
            let best = MusicVideoResolver.bestMatch(candidates, title: title, artist: artist)
            DispatchQueue.main.async { completion(best) }
        }
    }

    /// Gom mọi cặp (videoId, tiêu đề) từ các kệ thẻ — chỉ lấy kết quả là video (watchEndpoint),
    /// bỏ qua album/nghệ sĩ (browseEndpoint).
    private static func collectVideos(_ node: Any, into out: inout [(id: String, title: String, subtitle: String)]) {
        if let dict = node as? [String: Any] {
            if let shelf = dict["musicCardShelfRenderer"] as? [String: Any] {
                // Tiêu đề kệ có thể tự nó là link tới MV.
                if let runs = (shelf["title"] as? [String: Any])?["runs"] as? [[String: Any]] {
                    let text = runs.compactMap { $0["text"] as? String }.joined()
                    for run in runs {
                        if let vid = InnerTube.dig(run, ["navigationEndpoint", "watchEndpoint", "videoId"]) as? String {
                            out.append((vid, text, ""))
                        }
                    }
                }
                // Các thẻ video bên trong kệ.
                for content in (shelf["contents"] as? [[String: Any]]) ?? [] {
                    guard let item = content["musicTwoRowItemRenderer"] as? [String: Any] else { continue }
                    let title = ((item["title"] as? [String: Any])?["runs"] as? [[String: Any]])?
                        .compactMap { $0["text"] as? String }.joined() ?? ""
                    let subtitle = ((item["subtitle"] as? [String: Any])?["runs"] as? [[String: Any]])?
                        .compactMap { $0["text"] as? String }.joined() ?? ""
                    if let vid = findWatchVideoId(item) {
                        out.append((vid, title, subtitle))
                    }
                }
                return
            }
            for (_, v) in dict { collectVideos(v, into: &out) }
        } else if let arr = node as? [Any] {
            for v in arr { collectVideos(v, into: &out) }
        }
    }

    /// videoId đầu tiên trong một item (đi qua mọi watchEndpoint lồng nhau).
    private static func findWatchVideoId(_ node: Any) -> String? {
        if let dict = node as? [String: Any] {
            if let vid = InnerTube.dig(dict, ["navigationEndpoint", "watchEndpoint", "videoId"]) as? String { return vid }
            for (_, v) in dict { if let f = findWatchVideoId(v) { return f } }
        } else if let arr = node as? [Any] {
            for v in arr { if let f = findWatchVideoId(v) { return f } }
        }
        return nil
    }

    /// Chọn videoId khớp tên bài nhất; hoà thì ưu tiên tiêu đề/phụ đề chứa tên nghệ sĩ.
    private static func bestMatch(_ candidates: [(id: String, title: String, subtitle: String)],
                                  title: String, artist: String) -> String? {
        func norm(_ s: String) -> String { SongMatcher.normalize(SongMatcher.cleanTitle(s)) }
        let want = norm(title), who = norm(artist)
        var best: (id: String, score: Int)?
        for c in candidates {
            let t = norm(c.title + " " + c.subtitle)
            guard !want.isEmpty, !t.isEmpty, t.contains(want) || want.contains(t) else { continue }
            var score = 1
            if !who.isEmpty && t.contains(who) { score += 2 }
            if norm(c.title) == want { score += 3 }
            if score > (best?.score ?? 0) { best = (c.id, score) }
        }
        return best?.id
    }
}
