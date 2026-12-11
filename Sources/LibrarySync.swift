import Foundation

/// Đồng bộ thư viện (yêu thích / playlist / lịch sử nghe) với Supabase theo tài khoản.
/// REST thuần như SupabaseAuth — không SDK. Chỉ chạy khi đã đăng nhập; thay đổi lúc
/// chưa đăng nhập vẫn nằm trong Library local và được merge lên cloud ở lần sync sau
/// (pull 2 chiều: cloud → local merge, rồi local còn thiếu → cloud).
final class LibrarySync: NSObject {
    static let shared = LibrarySync()
    private init() {
        NotificationCenter.default.addObserver(self, selector: #selector(authChanged), name: .supabaseAuthChanged, object: nil)
    }

    private var syncing = false
    private var resyncRequested = false
    private var hadSession = false

    // MARK: - Đồng bộ đầy đủ

    /// Kéo toàn bộ liked_songs + playlists (kèm items) + listening_history về,
    /// merge vào Library local rồi đẩy phần local còn thiếu lên cloud.
    func syncNow() {
        guard SupabaseAuth.shared.isSignedIn, !syncing else {
            if syncing { resyncRequested = true }
            return
        }
        hadSession = true
        syncing = true
        pull { [weak self] remote in
            guard let self = self else { return }
            self.mergeRemote(remote)
            self.pushLocalMissing(remote)
            self.syncing = false
            if self.resyncRequested {
                self.resyncRequested = false
                self.syncNow()
            }
        }
    }

    @objc private func authChanged() {
        if SupabaseAuth.shared.isSignedIn {
            hadSession = true
            syncNow()
        } else if hadSession {
            // Đăng xuất: xoá dữ liệu tài khoản khỏi máy để không lẫn khi đổi tài khoản.
            hadSession = false
            Library.shared.resetForAccountSwitch()
        }
    }

    // MARK: - Pull

    private struct Remote {
        var likedIds = Set<String>()
        var playlistIds = Set<String>()
        var historyIds = Set<String>()
        var store = Library.Store(liked: [], playlists: [], history: [], downloads: [])
    }

    private func pull(_ done: @escaping (Remote?) -> Void) {
        guard let uid = SupabaseAuth.shared.currentUserId else { done(nil); return }
        let q = "user_id=eq.\(uid)"
        // liked_songs + listening_history + playlists kèm items (embed qua FK).
        var pending = 3
        var remote = Remote()
        var failed = false
        let finishOne = {
            pending -= 1
            if pending == 0 { done(failed ? nil : remote) }
        }
        get("liked_songs", query: "\(q)&select=song_id,song_metadata") { result in
            if case .success(let rows) = result, let rows = rows as? [[String: Any]] {
                for row in rows {
                    guard let sid = row["song_id"] as? String,
                          let song = self.song(from: row["song_metadata"] as? [String: Any]) else { continue }
                    remote.likedIds.insert(sid)
                    remote.store.liked.append(song)
                }
            } else { failed = true }
            finishOne()
        }
        get("listening_history", query: "\(q)&select=song_id,song_metadata,played_at&order=played_at.desc&limit=500") { result in
            if case .success(let rows) = result, let rows = rows as? [[String: Any]] {
                for row in rows {
                    guard let sid = row["song_id"] as? String,
                          let song = self.song(from: row["song_metadata"] as? [String: Any]) else { continue }
                    remote.historyIds.insert(sid)
                    let date = self.date(from: row["played_at"] as? String) ?? Date()
                    remote.store.history.append(HistoryEntry(song: song, date: date))
                }
            } else { failed = true }
            finishOne()
        }
        // Playlists của user + items nhúng sẵn (RLS đã giới hạn row của mình).
        get("playlists", query: "\(q)&select=id,name,cover_url,created_at,updated_at,playlist_items(id,song_id,song_metadata,position)&order=created_at.asc") { result in
            if case .success(let rows) = result, let rows = rows as? [[String: Any]] {
                for row in rows {
                    guard let pid = row["id"] as? String else { continue }
                    remote.playlistIds.insert(pid)
                    var songs: [Song] = []
                    if let items = row["playlist_items"] as? [[String: Any]] {
                        for item in items.sorted(by: { ($0["position"] as? Int ?? 0) < ($1["position"] as? Int ?? 0) }) {
                            if let song = self.song(from: item["song_metadata"] as? [String: Any]) { songs.append(song) }
                        }
                    }
                    let created = self.date(from: row["created_at"] as? String) ?? Date()
                    remote.store.playlists.append(Playlist(id: pid,
                        name: row["name"] as? String ?? L("Playlist"),
                        songs: songs, created: created))
                }
            } else { failed = true }
            finishOne()
        }
    }

    private func mergeRemote(_ remote: Remote?) {
        guard let remote = remote else { return }
        Library.shared.merge(remote.store)
    }

    /// Đẩy lên cloud các mục local chưa có trên cloud (dữ liệu nghe lúc chưa đăng nhập,
    /// playlist mới tạo offline…). Liked/history dùng insert-bỏ-qua-trùng; playlist
    /// insert kèm toàn bộ items.
    private func pushLocalMissing(_ remote: Remote) {
        guard SupabaseAuth.shared.isSignedIn, let uid = SupabaseAuth.shared.currentUserId else { return }
        let lib = Library.shared
        // Liked
        let missingLikes = lib.liked.filter { syncable($0) && !remote.likedIds.contains($0.videoId) }
        if !missingLikes.isEmpty {
            let rows = missingLikes.map { ["user_id": uid, "song_id": $0.videoId, "song_metadata": self.metadata($0) ?? [:]] as [String: Any] }
            post("liked_songs", body: rows, prefer: "resolution=ignore-duplicates,return=minimal")
        }
        // Playlists do user tạo (bỏ playlist nhập từ dịch vụ/file và playlist hệ thống)
        for pl in lib.playlists where pl.sourceURL == nil && pl.id != Library.cloudDownloadsId
            && UUID(uuidString: pl.id) != nil && !remote.playlistIds.contains(pl.id) {
            upsertPlaylist(pl, uid: uid) { [weak self] in
                self?.rewriteItems(pl, uid: uid)
            }
        }
        // History: chỉ bài chưa có trên cloud; played_at giữ giờ nghe thật trên máy.
        var seen = Set<String>()
        let missingHistory = lib.history.compactMap { entry -> [String: Any]? in
            guard syncable(entry.song), !remote.historyIds.contains(entry.song.videoId),
                  seen.insert(entry.song.videoId).inserted else { return nil }
            return ["user_id": uid, "song_id": entry.song.videoId,
                    "song_metadata": self.metadata(entry.song) ?? [:],
                    "played_at": self.iso(entry.date), "play_count": 1]
        }
        if !missingHistory.isEmpty {
            post("listening_history", body: missingHistory, prefer: "resolution=ignore-duplicates,return=minimal")
        }
    }

    // MARK: - Thay đổi lẻ (gọi từ Library)

    /// Bài được thích/bỏ thích.
    func likeChanged(_ song: Song, liked: Bool) {
        guard syncable(song), SupabaseAuth.shared.isSignedIn, let uid = SupabaseAuth.shared.currentUserId else { return }
        if liked {
            let row: [String: Any] = ["user_id": uid, "song_id": song.videoId,
                                      "song_metadata": metadata(song) ?? [:]]
            post("liked_songs", body: [row],
                 prefer: "resolution=merge-duplicates,return=minimal")
        } else {
            delete("liked_songs", query: "user_id=eq.\(uid)&song_id=eq.\(encoded(song.videoId))")
        }
    }

    /// Bài bắt đầu phát — xác nhận sau ~8s (bài vẫn đang phát + đã qua mốc) mới ghi 1 lượt nghe,
    /// tránh ghi nhận khi user chỉ bấm skip lướt qua.
    func playStarted(_ song: Song) {
        guard syncable(song) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self = self,
                  PlayerEngine.shared.currentSong?.videoId == song.videoId else { return }
            let pos = PlayerEngine.shared.livePosition
            let dur = PlayerEngine.shared.duration
            let heard = pos >= 8 || (dur > 0 && dur < 15 && pos >= dur - 2)
            guard heard, SupabaseAuth.shared.isSignedIn else { return }
            let row: [String: Any] = ["p_song_id": song.videoId,
                                      "p_metadata": self.metadata(song) ?? [:]]
            self.post("rpc/record_play", body: row, prefer: "return=minimal")
        }
    }

    /// Playlist được tạo/đổi tên/thêm-bớt-xếp bài: upsert row rồi viết lại toàn bộ items
    /// (playlist nhỏ — rewrite đơn giản và luôn đúng vị trí).
    func playlistUpserted(_ playlist: Playlist) {
        guard playlist.sourceURL == nil, playlist.id != Library.cloudDownloadsId,
              UUID(uuidString: playlist.id) != nil,
              SupabaseAuth.shared.isSignedIn, let uid = SupabaseAuth.shared.currentUserId else { return }
        upsertPlaylist(playlist, uid: uid) { [weak self] in
            self?.rewriteItems(playlist, uid: uid)
        }
    }

    /// Playlist bị xoá (kèm items nhờ cascade).
    func playlistDeleted(_ playlist: Playlist) {
        guard playlist.sourceURL == nil, playlist.id != Library.cloudDownloadsId,
              UUID(uuidString: playlist.id) != nil,
              SupabaseAuth.shared.isSignedIn, let uid = SupabaseAuth.shared.currentUserId else { return }
        delete("playlists", query: "id=eq.\(playlist.id)&user_id=eq.\(uid)")
    }

    /// Xoá một mục lịch sử nghe (vuốt xoá trên Trang chủ).
    func historyEntryRemoved(_ song: Song) {
        guard syncable(song), SupabaseAuth.shared.isSignedIn, let uid = SupabaseAuth.shared.currentUserId else { return }
        delete("listening_history", query: "user_id=eq.\(uid)&song_id=eq.\(encoded(song.videoId))")
    }

    /// Xoá toàn bộ lịch sử nghe.
    func historyCleared() {
        guard SupabaseAuth.shared.isSignedIn, let uid = SupabaseAuth.shared.currentUserId else { return }
        delete("listening_history", query: "user_id=eq.\(uid)")
    }

    // MARK: - Ghi playlist

    private func upsertPlaylist(_ pl: Playlist, uid: String, done: (() -> Void)? = nil) {
        let row: [String: Any] = ["id": pl.id, "user_id": uid, "name": pl.name,
                                  "cover_url": NSNull(),
                                  "created_at": iso(pl.created), "updated_at": iso(Date())]
        post("playlists", body: [row],
             prefer: "resolution=merge-duplicates,return=minimal") { _ in done?() }
    }

    /// Viết lại items của playlist: xoá hết rồi insert lại theo thứ tự hiện tại.
    private func rewriteItems(_ pl: Playlist, uid: String) {
        guard SupabaseAuth.shared.isSignedIn else { return }
        delete("playlist_items", query: "playlist_id=eq.\(pl.id)") { [weak self] _ in
            let rows: [[String: Any]] = pl.songs.enumerated().compactMap { i, song in
                guard self?.syncable(song) == true else { return nil }
                let row: [String: Any] = ["playlist_id": pl.id, "song_id": song.videoId,
                                          "song_metadata": self?.metadata(song) ?? [:], "position": i]
                return row
            }
            if !rows.isEmpty {
                self?.post("playlist_items", body: rows, prefer: "return=minimal")
            }
        }
    }

    // MARK: - HTTP REST

    /// Bài sync được: bỏ bài nhạc nhập từ file máy ("local-…") — file không theo tài khoản.
    private func syncable(_ song: Song) -> Bool { return !song.videoId.hasPrefix("local-") }

    private func get(_ table: String, query: String, completion: @escaping (Result<Any?, Error>) -> Void) {
        request("GET", table, query: query, body: nil, prefer: nil, completion: completion)
    }

    private func post(_ path: String, body: Any, prefer: String?, completion: ((Result<Any?, Error>) -> Void)? = nil) {
        request("POST", path, query: "", body: body, prefer: prefer) { result in completion?(result) }
    }

    private func delete(_ table: String, query: String, completion: ((Result<Any?, Error>) -> Void)? = nil) {
        request("DELETE", table, query: query, body: nil, prefer: "return=minimal") { result in completion?(result) }
    }

    private func request(_ method: String, _ path: String, query: String, body: Any?, prefer: String?,
                         completion: @escaping (Result<Any?, Error>) -> Void) {
        SupabaseAuth.shared.accessToken { token in
            guard let token = token else {
                DispatchQueue.main.async { completion(.failure(SupabaseAuth.AuthError.noSession)) }
                return
            }
            var urlString = SupabaseConfig.projectURL + "/rest/v1/" + path
            if !query.isEmpty { urlString += "?" + query }
            guard let url = URL(string: urlString) else {
                DispatchQueue.main.async { completion(.failure(SupabaseAuth.AuthError.badRequest("URL không hợp lệ"))) }
                return
            }
            var req = URLRequest(url: url)
            req.httpMethod = method
            req.timeoutInterval = 30
            req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if let prefer = prefer { req.setValue(prefer, forHTTPHeaderField: "Prefer") }
            if let body = body { req.httpBody = try? JSONSerialization.data(withJSONObject: body) }
            URLSession.shared.dataTask(with: req) { data, resp, error in
                if let error = error {
                    DispatchQueue.main.async { completion(.failure(error)) }
                    return
                }
                let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
                guard (200..<300).contains(code) else {
                    let snippet = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                    DispatchQueue.main.async {
                        completion(.failure(SupabaseAuth.AuthError.badRequest("HTTP \(code): \(snippet.prefix(160))")))
                    }
                    return
                }
                var parsed: Any?
                if let data = data, !data.isEmpty {
                    parsed = try? JSONSerialization.jsonObject(with: data)
                }
                DispatchQueue.main.async { completion(.success(parsed)) }
            }.resume()
        }
    }

    // MARK: - Metadata Song ↔ jsonb

    private func metadata(_ song: Song) -> [String: Any]? {
        guard let data = try? JSONEncoder().encode(song),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return obj
    }

    private func song(from meta: Any?) -> Song? {
        guard let meta = meta as? [String: Any],
              let data = try? JSONSerialization.data(withJSONObject: meta),
              let song = try? JSONDecoder().decode(Song.self, from: data) else { return nil }
        return song
    }

    // MARK: - Ngày tháng

    private static let isoOut = ISO8601DateFormatter()
    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let isoPlain = ISO8601DateFormatter()

    private func iso(_ date: Date) -> String {
        LibrarySync.isoOut.dateFormat = "yyyy-MM-dd'T'HH:mm:ssXXX"
        return LibrarySync.isoOut.string(from: date)
    }

    private func date(from string: String?) -> Date? {
        guard let string = string else { return nil }
        if let d = LibrarySync.isoFrac.date(from: string) { return d }
        return LibrarySync.isoPlain.date(from: string)
    }

    private func encoded(_ s: String) -> String {
        return s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s
    }
}
