import Foundation

/// Một bài đọc được từ playlist nguồn ngoài (chưa có videoId YouTube).
struct ImportedTrack {
    let title: String
    let artist: String
    let duration: Double?   // giây, nếu nguồn có
}

/// Tải trang web/API bằng cách chờ (chỉ gọi từ luồng nền).
enum Web {
    static let desktopUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15"
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 20
        return URLSession(configuration: c)
    }()

    /// Trả về dữ liệu và địa chỉ cuối cùng (sau khi chuyển hướng).
    static func get(_ url: URL, headers: [String: String] = [:]) -> (data: Data, finalURL: URL)? {
        var request = URLRequest(url: url)
        request.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
        request.setValue("vi,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        let sem = DispatchSemaphore(value: 0)
        var out: (Data, URL)?
        session.dataTask(with: request) { data, response, _ in
            if let http = response as? HTTPURLResponse, http.statusCode == 200, let data = data {
                out = (data, http.url ?? url)
            }
            sem.signal()
        }.resume()
        sem.wait()
        return out
    }

    static func string(_ url: URL, headers: [String: String] = [:]) -> (text: String, finalURL: URL)? {
        guard let r = get(url, headers: headers), let text = String(data: r.data, encoding: .utf8) else { return nil }
        return (text, r.finalURL)
    }

    static func json(_ url: URL, headers: [String: String] = [:]) -> Any? {
        guard let r = get(url, headers: headers) else { return nil }
        return try? JSONSerialization.jsonObject(with: r.data, options: [])
    }

    static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []),
              let m = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: (text as NSString).length)),
              m.numberOfRanges > 1 else { return nil }
        return (text as NSString).substring(with: m.range(at: 1))
    }
}

/// Ghép một bài từ playlist đồng bộ sang bài trong catalog.
final class PlaylistImporter {
    static let shared = PlaylistImporter()

    func bestMatch(for track: ImportedTrack) -> Song? {
        let query = "\(SongMatcher.cleanTitle(track.title)) \(track.artist.components(separatedBy: ",").first ?? "")"
        let sem = DispatchSemaphore(value: 0)
        var results: [Song] = []
        DispatchQueue.main.async {
            CatalogService.shared.searchSongs(query, limit: 25) { r in
                if case .success(let songs) = r { results = songs }
                sem.signal()
            }
        }
        _ = sem.wait(timeout: .now() + 25)
        var best: (Song, Double)?
        for song in results.prefix(6) {
            let score = SongMatcher.score(track: track, candidate: song)
            if best == nil || score > best!.1 { best = (song, score) }
        }
        if let (song, score) = best, score >= 0.5 { return song }
        return nil
    }
}

/// So khớp tên bài / nghệ sĩ / độ dài giữa nguồn gốc và kết quả catalog.
enum SongMatcher {
    static func normalize(_ text: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US")).lowercased()
            .replacingOccurrences(of: "đ", with: "d")
        let allowed = folded.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(allowed).split(separator: " ").joined(separator: " ")
    }

    /// Bỏ phần "(feat. …)", "- Remastered", "[Official]" ở tên bài.
    static func cleanTitle(_ title: String) -> String {
        var t = title
        for pattern in ["\\([^)]*\\)", "\\[[^\\]]*\\]", "\\s-\\s.*(remaster|version|edit|mix|live|from).*$"] {
            t = t.replacingOccurrences(of: pattern, with: " ", options: [.regularExpression, .caseInsensitive])
        }
        let trimmed = t.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? title : trimmed
    }

    private static func tokens(_ text: String) -> Set<String> {
        return Set(normalize(text).split(separator: " ").map(String.init))
    }

    private static func similarity(_ a: String, _ b: String) -> Double {
        let x = tokens(a), y = tokens(b)
        if x.isEmpty || y.isEmpty { return 0 }
        let common = Double(x.intersection(y).count)
        return common / Double(max(x.count, y.count))
    }

    static func score(track: ImportedTrack, candidate: Song) -> Double {
        let titleScore = max(similarity(cleanTitle(track.title), cleanTitle(candidate.title)),
                             normalize(candidate.title).contains(normalize(cleanTitle(track.title))) ? 0.9 : 0)
        var artistScore = 0.0
        let wanted = tokens(track.artist)
        if wanted.isEmpty {
            artistScore = 0.6
        } else {
            let have = tokens(candidate.artist + " " + candidate.subtitle)
            artistScore = Double(wanted.intersection(have).count) / Double(wanted.count)
        }
        var durationScore = 0.5
        if let wantedSeconds = track.duration, let have = candidate.duration {
            let diff = abs(LyricsService.seconds(have) - wantedSeconds)
            durationScore = diff <= 3 ? 1 : (diff <= 8 ? 0.6 : (diff <= 20 ? 0.2 : 0))
        }
        return titleScore * 0.55 + artistScore * 0.3 + durationScore * 0.15
    }
}
