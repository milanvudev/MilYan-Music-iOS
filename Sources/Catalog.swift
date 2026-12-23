import Foundation
import UIKit

/// Catalog nhạc chính thống: Apple Music Catalog API (storefront vn) làm nguồn
/// chuẩn — mọi kết quả đều là bản thu thật có ISRC, không lẫn re-up/AI cover.
/// Khi không có developer token (scrape từ music.apple.com thất bại) thì rơi
/// về catalog công khai của Deezer (cũng trả ISRC + duration).
final class CatalogService {
    static let shared = CatalogService()
    private init() {
        // Làm nóng token Apple Music ngay từ đầu ở luồng nền — scrape
        // music.apple.com là request mạng blocking, không được gọi trên main.
        DispatchQueue.global(qos: .utility).async {
            _ = LyricsService.appleDevToken()
        }
    }

    private let session = URLSession(configuration: .ephemeral)
    private let lock = NSLock()
    /// Cache ISRC theo khoá "tên|nghệ sĩ" (bài cũ không mang ISRC tra 1 lần rồi nhớ).
    private var isrcCache: [String: String] = [:]
    private var isrcLoaded = false

    private static let isrcCacheKey = "catalog.isrc.v1"

    // MARK: - Apple Music token

    /// Token scrape sẵn trong LyricsSources (cache UserDefaults "acct.apple.dev").
    private func appleToken() -> String? {
        return LyricsService.appleDevToken()
    }

    private func appleHeaders() -> [String: String]? {
        guard let token = appleToken() else { return nil }
        return [
            "Authorization": "Bearer \(token)",
            "Origin": "https://music.apple.com",
            "Referer": "https://music.apple.com/"
        ]
    }

    /// GET JSON tới api.music.apple.com; completion trên main.
    private func appleGet(_ path: String, query: [URLQueryItem] = [],
                          completion: @escaping (Result<[String: Any], Error>) -> Void) {
        guard var comps = URLComponents(string: "https://api.music.apple.com/v1/catalog/vn" + path) else {
            completion(.failure(UpdateError(L("Địa chỉ Apple Music không hợp lệ."))))
            return
        }
        comps.queryItems = query.isEmpty ? nil : query
        guard let url = comps.url else {
            completion(.failure(UpdateError(L("Địa chỉ Apple Music không hợp lệ."))))
            return
        }
        // Token scrape từ music.apple.com là request mạng blocking — phải gọi ở luồng nền.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            func perform(retried: Bool) {
                guard let headers = self.appleHeaders() else {
                    DispatchQueue.main.async {
                        completion(.failure(UpdateError(L("Apple Music chưa sẵn sàng (thiếu token)."))))
                    }
                    return
                }
                var request = URLRequest(url: url)
                for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
                request.setValue("MilYan/0.18", forHTTPHeaderField: "User-Agent")
                request.timeoutInterval = 20
                self.session.dataTask(with: request) { data, response, error in
                    // Token web hết hạn (401/403): xoá cache rồi scrape lại 1 lần;
                    // vẫn lỗi thì caller tự fallback catalog Deezer như mọi lỗi khác.
                    if let http = response as? HTTPURLResponse,
                       (http.statusCode == 401 || http.statusCode == 403), !retried {
                        UserDefaults.standard.removeObject(forKey: "acct.apple.dev")
                        perform(retried: true)
                        return
                    }
                    if let error = error {
                        DispatchQueue.main.async { completion(.failure(error)) }
                        return
                    }
                    guard let data = data,
                          let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] else {
                        DispatchQueue.main.async {
                            completion(.failure(UpdateError(L("Apple Music trả về dữ liệu không đọc được."))))
                        }
                        return
                    }
                    if let errors = json["errors"] as? [[String: Any]], !errors.isEmpty {
                        let detail = (errors.first?["detail"] as? String) ?? L("lỗi không rõ")
                        DispatchQueue.main.async {
                            completion(.failure(UpdateError(Lf("Apple Music: %@", detail))))
                        }
                        return
                    }
                    DispatchQueue.main.async { completion(.success(json)) }
                }.resume()
            }
            perform(retried: false)
        }
    }

    // MARK: - Parse tài nguyên Apple

    /// URL artwork Apple là template {w}x{h} — thay bằng kích thước vuông.
    private static func artwork(_ attrs: [String: Any]?, size: Int) -> URL? {
        guard let raw = (attrs?["artwork"] as? [String: Any])?["url"] as? String else { return nil }
        return URL(string: raw.replacingOccurrences(of: "{w}", with: "\(size)")
                            .replacingOccurrences(of: "{h}", with: "\(size)"))
    }

    /// attrs của resource "songs" → Song mang videoId "am:{appleId}" + ISRC.
    private func appleSong(_ resource: [String: Any]) -> Song? {
        guard resource["type"] as? String == "songs",
              let id = resource["id"] as? String,
              let attrs = resource["attributes"] as? [String: Any] else { return nil }
        let title = (attrs["name"] as? String) ?? ""
        guard !title.isEmpty else { return nil }
        let artist = (attrs["artistName"] as? String) ?? ""
        let album = (attrs["albumName"] as? String) ?? ""
        let ms = (attrs["durationInMillis"] as? NSNumber)?.doubleValue ?? 0
        let seconds = Int(ms / 1000)
        var parts = [artist]
        if !album.isEmpty { parts.append(album) }
        if seconds > 0 { parts.append(DeezerProvider.mmss(seconds)) }
        let isrc = (attrs["isrc"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        // artistUrl dạng "…/artist/{tên}/{id}" — lấy id cuối để mở trang nghệ sĩ.
        var artistId: String? = nil
        if let urlStr = attrs["artistUrl"] as? String,
           let comps = URLComponents(string: urlStr),
           let last = comps.path.split(separator: "/").last {
            artistId = String(last)
        }
        return Song(videoId: "am:\(id)", title: title, artist: artist,
                    subtitle: parts.filter { !$0.isEmpty }.joined(separator: " · "),
                    duration: seconds > 0 ? DeezerProvider.mmss(seconds) : nil,
                    thumbnailURL: CatalogService.artwork(attrs, size: 300),
                    explicit: nil,
                    artistId: artistId,
                    isrc: (isrc?.isEmpty == false) ? isrc : nil)
    }

    private func appleSongs(_ json: [String: Any]) -> [Song] {
        guard let results = json["results"] as? [String: Any],
              let songsObj = results["songs"] as? [String: Any],
              let data = songsObj["data"] as? [[String: Any]] else { return [] }
        return data.compactMap { appleSong($0) }
    }

    /// Resource "songs" đơn lẻ (filter[isrc], /albums/{id}/tracks…): results không có,
    /// data nằm ở gốc json.
    private func appleSongsRoot(_ json: [String: Any]) -> [Song] {
        guard let data = json["data"] as? [[String: Any]] else { return [] }
        return data.compactMap { appleSong($0) }
    }

    // MARK: - Tìm kiếm

    /// Tìm bài hát: Apple catalog trước, thất bại/không token → Deezer search.
    func searchSongs(_ query: String, limit: Int = 25,
                     completion: @escaping (Result<[Song], Error>) -> Void) {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else {
            completion(.success([]))
            return
        }
        appleGet("/search", query: [
            URLQueryItem(name: "term", value: query),
            URLQueryItem(name: "types", value: "songs"),
            URLQueryItem(name: "limit", value: "\(min(max(limit, 1), 25))")
        ]) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let json):
                let songs = self.appleSongs(json)
                if songs.isEmpty {
                    self.deezerSearch(query: query, limit: limit, completion: completion)
                } else {
                    completion(.success(songs))
                }
            case .failure:
                self.deezerSearch(query: query, limit: limit, completion: completion)
            }
        }
    }

    /// Catalog search đầy đủ: bài hát + thẻ nghệ sĩ + thẻ album (màn Tìm kiếm).
    func searchAll(_ query: String,
                   completion: @escaping (Result<(songs: [Song], artists: [BrowseCard], albums: [BrowseCard]), Error>) -> Void) {
        appleGet("/search", query: [
            URLQueryItem(name: "term", value: query),
            URLQueryItem(name: "types", value: "songs,artists,albums"),
            URLQueryItem(name: "limit", value: "25")
        ]) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let json):
                guard let results = json["results"] as? [String: Any] else {
                    completion(.failure(UpdateError(L("Apple Music trả về dữ liệu không đọc được."))))
                    return
                }
                let songs = self.appleSongs(json)
                var artists: [BrowseCard] = []
                if let obj = results["artists"] as? [String: Any], let data = obj["data"] as? [[String: Any]] {
                    for item in data {
                        guard item["type"] as? String == "artists",
                              let id = item["id"] as? String,
                              let attrs = item["attributes"] as? [String: Any],
                              let name = attrs["name"] as? String, !name.isEmpty else { continue }
                        artists.append(BrowseCard(title: name, subtitle: L("Nghệ sĩ"),
                                                  thumbnail: CatalogService.artwork(attrs, size: 300),
                                                  browseId: "artist:\(id)"))
                    }
                }
                var albums: [BrowseCard] = []
                if let obj = results["albums"] as? [String: Any], let data = obj["data"] as? [[String: Any]] {
                    for item in data {
                        guard item["type"] as? String == "albums",
                              let id = item["id"] as? String,
                              let attrs = item["attributes"] as? [String: Any],
                              let name = attrs["name"] as? String, !name.isEmpty else { continue }
                        let artist = (attrs["artistName"] as? String) ?? ""
                        albums.append(BrowseCard(title: name, subtitle: artist,
                                                 thumbnail: CatalogService.artwork(attrs, size: 300),
                                                 browseId: "album:\(id)"))
                    }
                }
                if songs.isEmpty && artists.isEmpty && albums.isEmpty {
                    self.deezerSearchAll(query: query, completion: completion)
                } else {
                    completion(.success((songs, artists, albums)))
                }
            case .failure(let error):
                self.deezerSearchAll(query: query, completion: completion)
            }
        }
    }

    /// Gợi ý khi đang gõ: top bài hát của catalog theo từ khoá.
    func suggest(_ query: String, completion: @escaping ([String]) -> Void) {
        appleGet("/search", query: [
            URLQueryItem(name: "term", value: query),
            URLQueryItem(name: "types", value: "songs"),
            URLQueryItem(name: "limit", value: "8")
        ]) { [weak self] result in
            guard let self = self else { return }
            if case .success(let json) = result {
                let songs = self.appleSongs(json)
                if !songs.isEmpty {
                    var out: [String] = []
                    for s in songs {
                        let sug = s.artist.isEmpty ? s.title : "\(s.title) — \(s.artist)"
                        if !out.contains(sug) { out.append(sug) }
                    }
                    completion(Array(out.prefix(8)))
                    return
                }
            }
            completion([])
        }
    }

    // MARK: - Deezer catalog fallback

    private func deezerSearch(query: String, limit: Int,
                              completion: @escaping (Result<[Song], Error>) -> Void) {
        DeezerProvider.shared.search(query) { result in
            DispatchQueue.main.async { completion(result.map { Array($0.prefix(limit)) }) }
        }
    }

    private func deezerSearchAll(query: String,
                                 completion: @escaping (Result<(songs: [Song], artists: [BrowseCard], albums: [BrowseCard]), Error>) -> Void) {
        DeezerProvider.shared.search(query) { result in
            switch result {
            case .success(let songs):
                DispatchQueue.main.async {
                    completion(.success((Array(songs.prefix(25)), [], [])))
                }
            case .failure(let error):
                DispatchQueue.main.async { completion(.failure(error)) }
            }
        }
    }

    // MARK: - BXH

    /// Bảng xếp hạng bài hát storefront vn (chart "most-played").
    /// Token lỗi → fallback Deezer chart toàn cầu.
    func charts(completion: @escaping (Result<[Song], Error>) -> Void) {
        appleGet("/charts", query: [
            URLQueryItem(name: "types", value: "songs"),
            URLQueryItem(name: "limit", value: "50")
        ]) { [weak self] result in
            guard let self = self else { return }
            if case .success(let json) = result,
               let results = json["results"] as? [String: Any],
               let chartsObj = results["songs"] as? [[String: Any]],
               let first = chartsObj.first,
               let data = first["data"] as? [[String: Any]] {
                var out: [Song] = []
                for item in data { if let s = self.appleSong(item) { out.append(s) } }
                if !out.isEmpty { completion(.success(out)); return }
            }
            self.deezerChart(completion: completion)
        }
    }

    /// Deezer chart: /chart trả {tracks:{data:[…]}} — mỗi item đã có sẵn isrc.
    private func deezerChart(completion: @escaping (Result<[Song], Error>) -> Void) {
        guard let url = URL(string: "https://api.deezer.com/chart/tracks?limit=50") else {
            completion(.failure(UpdateError(L("Địa chỉ Deezer không hợp lệ."))))
            return
        }
        var request = URLRequest(url: url)
        request.setValue("MilYan/0.18", forHTTPHeaderField: "User-Agent")
        session.dataTask(with: request) { data, _, error in
            if let error = error {
                DispatchQueue.main.async { completion(.failure(error)) }
                return
            }
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
                  let tracks = (json["data"] as? [[String: Any]]) ??
                               ((json["tracks"] as? [String: Any])?["data"] as? [[String: Any]]) else {
                DispatchQueue.main.async {
                    completion(.failure(UpdateError(L("Deezer trả về dữ liệu không đọc được."))))
                }
                return
            }
            let songs = tracks.compactMap { DeezerProvider.shared.catalogSong(from: $0) }
            DispatchQueue.main.async { completion(.success(songs)) }
        }.resume()
    }

    // MARK: - Nghệ sĩ

    /// Tra nghệ sĩ theo tên → (id Apple, ảnh đại diện). Dùng khi bài hát không mang artistId.
    func findArtist(name: String, completion: @escaping (id: String?, thumb: URL?) -> Void) {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else {
            completion((nil, nil))
            return
        }
        appleGet("/search", query: [
            URLQueryItem(name: "term", value: name),
            URLQueryItem(name: "types", value: "artists"),
            URLQueryItem(name: "limit", value: "5")
        ]) { [weak self] result in
            guard let self = self else { return }
            guard case .success(let json) = result,
                  let results = json["results"] as? [String: Any],
                  let obj = results["artists"] as? [String: Any],
                  let data = obj["data"] as? [[String: Any]] else {
                completion((nil, nil))
                return
            }
            let wanted = SongMatcher.normalize(name)
            var best: (id: String, thumb: URL?, score: Double)?
            for item in data {
                guard let id = item["id"] as? String,
                      let attrs = item["attributes"] as? [String: Any],
                      let aname = attrs["name"] as? String else { continue }
                let norm = SongMatcher.normalize(aname)
                let score = norm == wanted ? 2.0 : (norm.contains(wanted) || wanted.contains(norm) ? 1.0 : 0.0)
                guard score > 0 else { continue }
                let thumb = CatalogService.artwork(attrs, size: 600)
                if best == nil || score > best!.score { best = (id, thumb, score) }
            }
            if let b = best { completion((b.id, b.thumb)) } else { completion((nil, nil)) }
        }
    }

    /// Trang nghệ sĩ: thông tin + danh sách album (cards) + bài hát nổi bật.
    /// - artist: GET /artists/{id}?include=albums (tối đa 25 album kèm phân trang).
    /// - songs: catalog search theo tên nghệ sĩ, lọc đúng artistName, lấy tối đa ~50.
    /// `id` nhận "artist:{appleId}", "UC…" (YouTube cũ) hoặc id trần — UC đi đường InnerTube.
    func artistPage(id: String, name fallbackName: String,
                    completion: @escaping (Result<ArtistPage, Error>) -> Void) {
        let appleId = id.hasPrefix("artist:") ? String(id.dropFirst(7)) : id
        appleGet("/artists/\(appleId)", query: [URLQueryItem(name: "include", value: "albums")]) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let json):
                guard let data = json["data"] as? [[String: Any]], let first = data.first,
                      let attrs = first["attributes"] as? [String: Any] else {
                    completion(.failure(UpdateError(L("Không đọc được trang nghệ sĩ"))))
                    return
                }
                let name = (attrs["name"] as? String) ?? fallbackName
                let thumb = CatalogService.artwork(attrs, size: 1400)
                // ?include=albums: album thật nằm trong mảng `included` (relationships
                // chỉ chứa id/type, không có attributes).
                var albums: [BrowseCard] = []
                if let included = json["included"] as? [[String: Any]] {
                    for item in included {
                        guard item["type"] as? String == "albums",
                              let aid = item["id"] as? String,
                              let a = item["attributes"] as? [String: Any],
                              let an = a["name"] as? String, !an.isEmpty else { continue }
                        albums.append(BrowseCard(title: an,
                                                 subtitle: (a["artistName"] as? String) ?? name,
                                                 thumbnail: CatalogService.artwork(a, size: 300),
                                                 browseId: "album:\(aid)"))
                    }
                }
                // Bài hát nổi bật: search catalog theo tên nghệ sĩ rồi lọc đúng artistName.
                self.artistSongs(name: name, limit: 50) { songs in
                    var page = ArtistPage(name: name, thumbnail: thumb, songs: songs, sections: [])
                    if !albums.isEmpty {
                        page.sections.append(ArtistSection(title: L("Album & đĩa đơn"), cards: Array(albums.prefix(14))))
                    }
                    if songs.isEmpty && albums.isEmpty {
                        completion(.failure(UpdateError(L("Nghệ sĩ này chưa có dữ liệu trên catalog."))))
                    } else {
                        completion(.success(page))
                    }
                }
            }
        }
    }

    /// Tìm bài của nghệ sĩ: search theo tên, chỉ giữ kết quả có artistName khớp.
    /// Phân trang `next` tối đa 3 trang (~75 bài).
    private func artistSongs(name: String, limit: Int,
                             completion: @escaping ([Song]) -> Void) {
        let wanted = SongMatcher.normalize(name)
        var out: [Song] = []
        var seen = Set<String>()

        func collect(_ json: [String: Any]) -> String? {
            guard let results = json["results"] as? [String: Any],
                  let obj = results["songs"] as? [String: Any],
                  let data = obj["data"] as? [[String: Any]] else { return nil }
            for item in data {
                guard let s = appleSong(item) else { continue }
                let an = SongMatcher.normalize(s.artist)
                guard an == wanted || an.contains(wanted) || wanted.contains(an) else { continue }
                if seen.insert(s.videoId).inserted { out.append(s) }
            }
            return obj["next"] as? String
        }

        appleGet("/search", query: [
            URLQueryItem(name: "term", value: name),
            URLQueryItem(name: "types", value: "songs"),
            URLQueryItem(name: "limit", value: "25")
        ]) { [weak self] result in
            guard let self = self else { return }
            guard case .success(let json) = result, let next = collect(json), !next.isEmpty else {
                completion(Array(out.prefix(limit)))
                return
            }
            self.followSearchNext(next, wanted: wanted, depth: 1) { more in
                out.append(contentsOf: more)
                completion(Array(out.prefix(limit)))
            }
        }
    }

    /// Đệ quy theo link `next` của search (path "/v1/catalog/vn/search?…").
    private func followSearchNext(_ next: String, wanted: String, depth: Int,
                                  completion: @escaping ([Song]) -> Void) {
        guard depth <= 3,
              let range = next.range(of: "/catalog/vn/"),
              let comps = URLComponents(string: "https://api.music.apple.com" + next) else {
            completion([])
            return
        }
        let path = comps.path.components(separatedBy: "/catalog/vn").last ?? ""
        guard !path.isEmpty else { completion([]); return }
        // `next` đã chứa sẵn offset/limit/term đúng — dùng nguyên query của nó.
        let items = comps.queryItems ?? Self.queryItems(from: next)
        appleGet(path, query: items) { [weak self] result in
            guard let self = self, case .success(let json) = result,
                  let results = json["results"] as? [String: Any],
                  let obj = results["songs"] as? [String: Any],
                  let data = obj["data"] as? [[String: Any]] else {
                completion([])
                return
            }
            var out: [Song] = []
            for item in data {
                guard let s = self.appleSong(item) else { continue }
                let an = SongMatcher.normalize(s.artist)
                guard an == wanted || an.contains(wanted) || wanted.contains(an) else { continue }
                out.append(s)
            }
            if let n = obj["next"] as? String, !n.isEmpty {
                self.followSearchNext(n, wanted: wanted, depth: depth + 1) { more in
                    completion(out + more)
                }
            } else {
                completion(out)
            }
        }
    }

    /// Tách query items từ URL `next` của Apple (dạng "/v1/catalog/vn/search?offset=..&term=..")
    /// thành các cặp key/value để gắn lại vào request sau.
    private static func queryItems(from next: String) -> [URLQueryItem] {
        guard let comps = URLComponents(string: "https://api.music.apple.com" + (next.hasPrefix("http") ? next : next)) else { return [] }
        // next có thể là path tương đối — thử parse trực tiếp trước.
        var items = comps.queryItems ?? []
        if items.isEmpty, let range = next.range(of: "?") {
            let tail = String(next[range.upperBound...])
            items = tail.split(separator: "&").compactMap { pair in
                let kv = pair.split(separator: "=", maxSplits: 1)
                guard kv.count == 2 else { return nil }
                return URLQueryItem(name: String(kv[0]),
                                    value: String(kv[1]).removingPercentEncoding)
            }
        }
        // Bỏ limit/offset cũ — caller tự đặt limit; giữ term/types.
        return items.filter { $0.name != "limit" && $0.name != "offset" }
    }

    // MARK: - Album

    func albumPage(id: String, completion: @escaping (Result<AlbumPage, Error>) -> Void) {
        appleGet("/albums/\(id)", query: []) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let json):
                guard let data = json["data"] as? [[String: Any]], let first = data.first,
                      let attrs = first["attributes"] as? [String: Any] else {
                    completion(.failure(UpdateError(L("Không đọc được album"))))
                    return
                }
                let title = (attrs["name"] as? String) ?? ""
                let artist = (attrs["artistName"] as? String) ?? ""
                let thumb = CatalogService.artwork(attrs, size: 600)
                self.appleGet("/albums/\(id)/tracks", query: [
                    URLQueryItem(name: "limit", value: "200")
                ]) { trackResult in
                    var songs: [Song] = []
                    if case .success(let tj) = trackResult {
                        songs = self.appleSongsRoot(tj).map { s in
                            Song(videoId: s.videoId, title: s.title,
                                 artist: s.artist.isEmpty ? artist : s.artist,
                                 subtitle: title, duration: s.duration,
                                 thumbnailURL: s.thumbnailURL ?? thumb,
                                 explicit: s.explicit, artistId: s.artistId, isrc: s.isrc)
                        }
                    }
                    if songs.isEmpty {
                        completion(.failure(UpdateError(L("Album này chưa có bài hát trên catalog."))))
                    } else {
                        completion(.success(AlbumPage(title: title, artist: artist, thumbnail: thumb, songs: songs)))
                    }
                }
            }
        }
    }

    /// Toàn bộ album của nghệ sĩ (phân trang `next`, tối đa ~100) — cho mục "Xem tất cả".
    func artistAlbums(id: String, completion: @escaping ([BrowseCard]) -> Void) {
        var out: [BrowseCard] = []
        var seen = Set<String>()
        var path: String? = "/artists/\(id)/albums"
        var query: [URLQueryItem] = [URLQueryItem(name: "limit", value: "25")]
        var depth = 0

        func step() {
            guard depth < 4, let p = path else { completion(out); return }
            depth += 1
            appleGet(p, query: query) { [weak self] result in
                guard let self = self else { return }
                guard case .success(let json) = result,
                      let data = json["data"] as? [[String: Any]] else {
                    completion(out); return
                }
                for item in data {
                    guard item["type"] as? String == "albums",
                          let aid = item["id"] as? String,
                          let attrs = item["attributes"] as? [String: Any],
                          let name = attrs["name"] as? String, !name.isEmpty,
                          seen.insert(aid).inserted else { continue }
                    out.append(BrowseCard(title: name,
                                          subtitle: (attrs["artistName"] as? String) ?? "",
                                          thumbnail: CatalogService.artwork(attrs, size: 300),
                                          browseId: "album:\(aid)"))
                }
                if let next = json["next"] as? String, !next.isEmpty,
                   let range = next.range(of: "/catalog/vn/"),
                   let comps = URLComponents(string: "https://api.music.apple.com" + next) {
                    let sub = comps.path.components(separatedBy: "/catalog/vn").last ?? ""
                    path = "/" + sub
                    query = comps.queryItems ?? []
                    step()
                } else {
                    completion(out)
                }
            }
        }
        step()
    }

    // MARK: - Thể loại (thay mục mood/genre của YouTube)

    /// Bảng thể loại Apple Music storefront vn → các nhóm MoodGroup cho trang chủ/Khám phá.
    /// Apple không trả màu → gán màu xoay vòng theo hue để tile vẫn đa sắc.
    /// Token lỗi → danh sách genre tĩnh (search theo tên trên catalog/Deezer).
    func moods(completion: @escaping (Result<[MoodGroup], Error>) -> Void) {
        appleGet("/genres", query: [URLQueryItem(name: "limit", value: "50")]) { [weak self] result in
            guard let self = self else { return }
            if case .success(let json) = result,
               let data = json["data"] as? [[String: Any]] {
                var items: [MoodEntryCodable] = []
                for (i, item) in data.enumerated() {
                    guard item["type"] as? String == "genres",
                          let id = item["id"] as? String,
                          let attrs = item["attributes"] as? [String: Any],
                          let name = attrs["name"] as? String, !name.isEmpty else { continue }
                    items.append(MoodEntryCodable(title: name,
                                                  browseId: "genre:\(id)",
                                                  params: nil,
                                                  stripeColor: Self.paletteColor(i)))
                }
                if !items.isEmpty {
                    completion(.success([MoodGroup(title: L("Thể loại"), items: items)]))
                    return
                }
            }
            completion(.success(Self.staticMoodGroups()))
        }
    }

    /// Bài của một thẻ mood: genre:{id} → genre charts của Apple (fallback search theo tên);
    /// term:{query} → search catalog theo từ khoá.
    func moodSongs(browseId: String, completion: @escaping (Result<[Shelf], Error>) -> Void) {
        if browseId.hasPrefix("genre:") {
            let gid = String(browseId.dropFirst(6))
            appleGet("/genres/\(gid)/charts", query: [
                URLQueryItem(name: "types", value: "songs"),
                URLQueryItem(name: "limit", value: "25")
            ]) { [weak self] result in
                guard let self = self else { return }
                if case .success(let json) = result,
                   let results = json["results"] as? [String: Any],
                   let chartsObj = results["songs"] as? [[String: Any]],
                   let first = chartsObj.first,
                   let data = first["data"] as? [[String: Any]] {
                    let songs = data.compactMap { self.appleSong($0) }
                    if !songs.isEmpty {
                        completion(.success([Shelf(title: L("Bài hát"), songs: songs)]))
                        return
                    }
                }
                // Genre charts không khả dụng → tìm theo tên thể loại.
                self.genreName(id: gid) { name in
                    guard let name = name, !name.isEmpty else {
                        completion(.failure(UpdateError(L("Không tải được mục này."))))
                        return
                    }
                    self.searchSongs(name, limit: 25) { r in
                        switch r {
                        case .success(let songs):
                            completion(.success(songs.isEmpty
                                ? [] : [Shelf(title: name, songs: songs)]))
                        case .failure(let e): completion(.failure(e))
                        }
                    }
                }
            }
            return
        }
        if browseId.hasPrefix("term:") {
            let term = String(browseId.dropFirst(5))
            searchSongs(term, limit: 25) { result in
                switch result {
                case .success(let songs):
                    completion(.success(songs.isEmpty ? [] : [Shelf(title: term, songs: songs)]))
                case .failure(let e): completion(.failure(e))
                }
            }
            return
        }
        completion(.failure(UpdateError(L("Mục này không hỗ trợ."))))
    }

    private func genreName(id: String, completion: @escaping (String?) -> Void) {
        appleGet("/genres/\(id)", query: []) { result in
            if case .success(let json) = result,
               let data = json["data"] as? [[String: Any]], let first = data.first,
               let attrs = first["attributes"] as? [String: Any] {
                completion(attrs["name"] as? String)
            } else {
                completion(nil)
            }
        }
    }

    /// Bảng màu xoay vòng cho tile mood (ARGB giống stripeColor của YouTube).
    private static func paletteColor(_ index: Int) -> UInt32 {
        let hues: [CGFloat] = [0.98, 0.08, 0.13, 0.55, 0.32, 0.75, 0.58, 0.85, 0.45, 0.62]
        let hue = hues[index % hues.count]
        let sat: CGFloat = 0.62
        let bri: CGFloat = 0.88
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(hue: hue, saturation: sat, brightness: bri, alpha: 1).getRed(&r, green: &g, blue: &b, alpha: &a)
        return (UInt32(r * 255) << 16) | (UInt32(g * 255) << 8) | UInt32(b * 255)
    }

    /// Fallback khi không có Apple token: nhóm thể loại tĩnh → search theo tên.
    private static func staticMoodGroups() -> [MoodGroup] {
        let names = [L("Pop"), L("Rock"), "K-pop", L("Nhạc trẻ"), L("Ballad"), L("EDM"),
                     L("Nhạc phim"), L("Acoustic"), L("Rap"), L("Nhạc Trung"),
                     "J-Pop", L("Nhạc Hàn"), L("Dance"), L("R&B"), L("Jazz")]
        let items = names.enumerated().map { i, name in
            MoodEntryCodable(title: name, browseId: "term:\(name)", params: nil,
                             stripeColor: paletteColor(i))
        }
        return [MoodGroup(title: L("Thể loại"), items: items)]
    }

    // MARK: - ISRC

    /// ISRC của bài hát: ưu tiên field trên Song, không có thì tra catalog theo
    /// tên + nghệ sĩ (chấm điểm SongMatcher, ưu tiên kết quả có ISRC).
    func isrc(for song: Song, completion: @escaping (String?) -> Void) {
        if let isrc = song.isrc, !isrc.isEmpty {
            completion(isrc)
            return
        }
        lock.lock()
        if !isrcLoaded {
            isrcLoaded = true
            if let data = UserDefaults.standard.data(forKey: CatalogService.isrcCacheKey),
               let disk = try? JSONDecoder().decode([String: String].self, from: data) {
                isrcCache = disk
            }
        }
        let key = Self.isrcKey(song)
        let cached = isrcCache[key]
        lock.unlock()
        if let cached = cached {
            completion(cached.isEmpty ? nil : cached)
            return
        }
        let query = "\(SongMatcher.cleanTitle(song.title)) \(song.artist)"
        appleGet("/search", query: [
            URLQueryItem(name: "term", value: query),
            URLQueryItem(name: "types", value: "songs"),
            URLQueryItem(name: "limit", value: "10")
        ]) { [weak self] result in
            guard let self = self else { return }
            // Chỉ cache khi request thật sự trả lời — lỗi mạng/token không ghi "không có ISRC".
            guard case .success = result else { completion(nil); return }
            var found: String?
            if case .success(let json) = result {
                let songs = self.appleSongs(json)
                let target = ImportedTrack(title: song.title, artist: song.artist,
                                           duration: LyricsService.seconds(song.duration))
                var bestScore = 0.0
                for s in songs {
                    guard let isrc = s.isrc, !isrc.isEmpty else { continue }
                    let sc = SongMatcher.score(track: target, candidate: s)
                    if sc > bestScore { bestScore = sc; found = isrc }
                }
                if bestScore < 0.5 { found = nil }
            }
            self.lock.lock()
            self.isrcCache[key] = found ?? ""
            if let data = try? JSONEncoder().encode(self.isrcCache) {
                UserDefaults.standard.set(data, forKey: CatalogService.isrcCacheKey)
            }
            self.lock.unlock()
            completion(found)
        }
    }

    private static func isrcKey(_ song: Song) -> String {
        let t = SongMatcher.normalize(SongMatcher.cleanTitle(song.title))
        let a = SongMatcher.normalize(song.artist)
        return "\(t)|\(a)"
    }
}
