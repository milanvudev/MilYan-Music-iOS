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
