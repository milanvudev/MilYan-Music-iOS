import Foundation

/// Ảnh bìa động của Apple Music (stream HLS .m3u8) qua API miễn phí artwork.m8tec.top.
/// Chỉ bài có trên Apple Music VÀ nghệ sĩ bật animated cover mới có — còn lại API trả
/// "No animated artwork found". Link m3u8 không cần token, cache trong phiên là đủ
/// (mỗi bài chỉ tốn 1 request nhỏ, server của họ đã cache sẵn kết quả).
final class AppleArtwork {
    static let shared = AppleArtwork()

    struct Art {
        let stream: URL     // m3u8 vuông
        let tall: URL       // biến thể cao — hợp làm nền toàn màn hình hơn
    }

    private let lock = NSLock()
    private var results: [String: Art?] = [:]   // videoId → kết quả (nil = không có artwork động)
    private var inflight: Set<String> = []
    private let queue = DispatchQueue(label: "milyan.artwork", qos: .utility)

    /// nil = chưa hỏi; .some(nil) = bài này không có artwork động; .some(art) = có.
    func cached(_ videoId: String) -> Art?? {
        lock.lock(); defer { lock.unlock() }
        return results[videoId]
    }

    /// Xếp hàng tra artwork; completion(art) trên main (nil = không có).
    /// Gọi lại khi đang inflight thì không gọi completion — lần hỏi đầu sẽ tự refresh.
    func request(_ song: Song, completion: @escaping (Art?) -> Void) {
        lock.lock()
        if let hit = results[song.videoId] {
            lock.unlock()
            DispatchQueue.main.async { completion(hit) }
            return
        }
        if inflight.contains(song.videoId) { lock.unlock(); return }
        inflight.insert(song.videoId)
        lock.unlock()
        queue.async {
            let art = self.lookup(song)
            self.lock.lock()
            self.inflight.remove(song.videoId)
            self.results[song.videoId] = .some(art)
            self.lock.unlock()
            DispatchQueue.main.async { completion(art) }
        }
    }

    // MARK: - Tra cứu

    /// Tách tên album từ subtitle ("Nghệ sĩ · Album · 3:45"): bỏ phần đầu (nghệ sĩ)
    /// và phần trông giống thời lượng. Không có album trong subtitle thì đoán = tên bài
    /// đã clean — single trên Apple Music thường đặt tên album trùng tên bài.
    // MARK: - Ảnh bìa tĩnh độ phân giải cao (iTunes Search API, miễn phí không cần key)

    /// nil = chưa hỏi; .some(nil) = không tìm thấy match; .some(url) = cover album gốc.
    private var coverResults: [String: URL?] = [:]
    private var coverInflight: Set<String> = []

    /// Xếp hàng tìm cover Apple chất lượng cao cho bài; completion(url) trên main.
    func requestCover(_ song: Song, completion: @escaping (URL?) -> Void) {
        lock.lock()
        if let hit = coverResults[song.videoId] {
            lock.unlock()
            DispatchQueue.main.async { completion(hit) }
            return
        }
        if coverInflight.contains(song.videoId) { lock.unlock(); return }
        coverInflight.insert(song.videoId)
        lock.unlock()
        queue.async {
            let url = self.findCover(song)
            self.lock.lock()
            self.coverInflight.remove(song.videoId)
            self.coverResults[song.videoId] = .some(url)
            self.lock.unlock()
            DispatchQueue.main.async { completion(url) }
        }
    }

    /// Chuẩn hoá để so khớp tên: bỏ dấu, thường hoá, chỉ giữ chữ/số.
    private func norm(_ s: String) -> String {
        return s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init).joined()
    }

    /// "3:45" / "1:02:03" → giây.
    private func durationSeconds(_ s: String?) -> Double? {
        guard let s = s else { return nil }
        let parts = s.split(separator: ":").compactMap { Double($0) }
        guard !parts.isEmpty, parts.count <= 3 else { return nil }
        var total = 0.0
        for p in parts { total = total * 60 + p }
        return total
    }

    private func findCover(_ song: Song) -> URL? {
        let artist = LyricsService.cleanArtist(song.artist)
        let title = LyricsService.cleanTitle(song.title)
        guard !artist.isEmpty, !title.isEmpty,
              var comps = URLComponents(string: "https://itunes.apple.com/search") else { return nil }
        comps.queryItems = [
            URLQueryItem(name: "term", value: "\(artist) \(title)"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "8")
        ]
        guard let url = comps.url,
              let json = LyricsHTTP.json(url) as? [String: Any],
              let results = json["results"] as? [[String: Any]] else { return nil }

        let wantTitle = norm(title), wantArtist = norm(artist)
        guard !wantTitle.isEmpty else { return nil }
        let wantDur = durationSeconds(song.duration)
        var best: (score: Int, url: URL)?
        for r in results {
            guard let art = r["artworkUrl100"] as? String,
                  let cover = URL(string: art.replacingOccurrences(of: "100x100bb", with: "1200x1200bb")) else { continue }
            let rTitle = norm((r["trackName"] as? String) ?? "")
            let rArtist = norm((r["artistName"] as? String) ?? "")
            var score = 0
            if !rTitle.isEmpty, rTitle == wantTitle { score += 3 }
            else if !rTitle.isEmpty, rTitle.contains(wantTitle) || wantTitle.contains(rTitle) { score += 2 }
            if !wantArtist.isEmpty, !rArtist.isEmpty,
               rArtist.contains(wantArtist) || wantArtist.contains(rArtist) { score += 2 }
            if let ms = r["trackTimeMillis"] as? Double, let wantDur = wantDur,
               abs(ms / 1000 - wantDur) <= 4 { score += 3 }
            if best == nil || score > best!.score { best = (score, cover) }
        }
        // Cần ít nhất tên bài khớp + (nghệ sĩ khớp hoặc thời lượng khớp) — tránh cover sai bài.
        guard let b = best, b.score >= 5 else { return nil }
        return b.url
    }

    private func albumGuess(for song: Song) -> String? {
        let parts = song.subtitle.components(separatedBy: "·")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        for part in parts.dropFirst() where !part.contains(":") {
            return part
        }
        let title = LyricsService.cleanTitle(song.title)
        return title.isEmpty ? nil : title
    }

    private func lookup(_ song: Song) -> Art? {
        guard let album = albumGuess(for: song) else { return nil }
        let artist = LyricsService.cleanArtist(song.artist)
        let title = LyricsService.cleanTitle(song.title)
        guard !artist.isEmpty, !album.isEmpty else { return nil }
        guard var comps = URLComponents(string: "https://artwork.m8tec.top/api/v1/artwork/search") else { return nil }
        comps.queryItems = [
            URLQueryItem(name: "artist", value: artist),
            URLQueryItem(name: "album", value: album),
            URLQueryItem(name: "title", value: title)
        ]
        guard let url = comps.url,
              let json = LyricsHTTP.json(url) as? [String: Any],
              let streamText = json["url"] as? String,
              let stream = URL(string: streamText) else { return nil }
        // API trả "url_tall" riêng; thiếu thì dùng bản vuông.
        let tall = (json["url_tall"] as? String).flatMap { URL(string: $0) } ?? stream
        return Art(stream: stream, tall: tall)
    }
}
