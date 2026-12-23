import UIKit

/// Các dịch vụ nhạc có thể liên kết để tự đồng bộ playlist.
enum MusicService: String, CaseIterable {
    case spotify, appleMusic, deezer, soundCloud, youtubeMusic

    var title: String {
        switch self {
        case .spotify: return "Spotify"
        case .appleMusic: return "Apple Music"
        case .deezer: return "Deezer"
        case .soundCloud: return "SoundCloud"
        case .youtubeMusic: return "YouTube Music"
        }
    }

    var brand: UIColor {
        switch self {
        case .spotify: return UIColor(red: 0.114, green: 0.725, blue: 0.329, alpha: 1)
        case .appleMusic: return UIColor(red: 0.98, green: 0.18, blue: 0.29, alpha: 1)
        case .deezer: return UIColor(red: 0.635, green: 0.22, blue: 1.0, alpha: 1)
        case .soundCloud: return UIColor(red: 1.0, green: 0.333, blue: 0.0, alpha: 1)
        case .youtubeMusic: return UIColor(red: 1.0, green: 0.0, blue: 0.2, alpha: 1)
        }
    }

}

/// Ảnh bìa playlist đồng bộ: ô vuông bo góc màu dịch vụ, biểu tượng nốt nhạc trắng.
enum MusicCover {
    private static var cache: [String: UIImage] = [:]

    static func image(for key: String?) -> UIImage? {
        guard let key = key, let service = MusicService(rawValue: key) else { return nil }
        if let hit = cache[key] { return hit }
        let size: CGFloat = 256
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        let image = renderer.image { ctx in
            let rect = CGRect(x: 0, y: 0, width: size, height: size)
            let colors = [service.brand.cgColor, service.brand.withAlphaComponent(0.62).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                ctx.cgContext.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 0), end: CGPoint(x: size, y: size), options: [])
            }
            let note = Icons.music(120)
            if let cg = note.cgImage {
                let target = CGRect(x: size * 0.25, y: size * 0.25, width: size * 0.5, height: size * 0.5)
                let c = ctx.cgContext
                c.saveGState()
                c.translateBy(x: 0, y: size)
                c.scaleBy(x: 1, y: -1)
                let flipped = CGRect(x: target.minX, y: size - target.maxY, width: target.width, height: target.height)
                c.clip(to: flipped, mask: cg)
                c.setFillColor(UIColor.white.cgColor)
                c.fill(rect)
                c.restoreGState()
            }
        }
        cache[key] = image
        return image
    }
}

/// Lưu chuỗi bí mật (token) trong Keychain; nếu bản cài không có quyền Keychain thì dùng UserDefaults.
enum Keychain {
    private static let service = "com.puc.mochyios.accounts"

    static func set(_ value: String?, for key: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrService as String: service,
                                   kSecAttrAccount as String: key]
        SecItemDelete(base as CFDictionary)
        UserDefaults.standard.removeObject(forKey: "kc." + key)
        guard let value = value else { return }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        if SecItemAdd(add as CFDictionary, nil) != errSecSuccess {
            UserDefaults.standard.set(value, forKey: "kc." + key)
        }
    }

    static func get(_ key: String) -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: key,
                                    kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        var result: AnyObject?
        if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data,
           let text = String(data: data, encoding: .utf8) {
            return text
        }
        return UserDefaults.standard.string(forKey: "kc." + key)
    }
}

struct SyncTrack {
    let key: String
    let track: ImportedTrack
}

struct SyncList {
    let key: String
    let name: String
    var tracks: [SyncTrack]
    var directSongs: [Song] = []
}

private struct MatchCacheFile: Codable {
    var songs: [String: Song] = [:]
    var missed: [String] = []
}

/// Liên kết tài khoản nhạc và tự đồng bộ: mỗi playlist Deezer được ghép từng bài
/// sang catalog (có nhớ kết quả để lần sau chỉ ghép bài mới).
final class AccountSync {
    static let shared = AccountSync()

    private let defaults = UserDefaults.standard
    private let lock = NSLock()
    private var cacheFile = MatchCacheFile()
    private var cacheLoaded = false
    private(set) var syncing = false
    private let maxMatchesPerRun = 250

    // MARK: Trạng thái

    func isLinked(_ s: MusicService) -> Bool { return defaults.string(forKey: "acct.\(s.rawValue).name") != nil }
    func accountName(_ s: MusicService) -> String? { return defaults.string(forKey: "acct.\(s.rawValue).name") }
    var linkedServices: [MusicService] { return MusicService.allCases.filter { isLinked($0) } }
    private func setAccount(_ s: MusicService, name: String, id: String? = nil) {
        defaults.set(name, forKey: "acct.\(s.rawValue).name")
        if let id = id { defaults.set(id, forKey: "acct.\(s.rawValue).id") }
    }
    private func accountId(_ s: MusicService) -> String? { return defaults.string(forKey: "acct.\(s.rawValue).id") }

    // MARK: Playlist đã bị người dùng xoá (không tạo lại khi đồng bộ)

    private var dismissed: Set<String> {
        get { return Set(defaults.stringArray(forKey: "acct.dismissed") ?? []) }
        set { defaults.set(Array(newValue), forKey: "acct.dismissed") }
    }

    func dismiss(_ key: String) {
        var d = dismissed
        d.insert(key)
        dismissed = d
    }

    private func clearDismissed(_ s: MusicService) {
        dismissed = dismissed.filter { !$0.hasPrefix("acct:\(s.rawValue):") }
    }

    func disconnect(_ s: MusicService) {
        for k in ["name", "id", "links", "client.cid"] { defaults.removeObject(forKey: "acct.\(s.rawValue).\(k)") }
        switch s {
        case .spotify: break
        case .deezer: Keychain.set(nil, for: "deezer.arl")
        case .soundCloud: Keychain.set(nil, for: "soundcloud.token")
        case .appleMusic: Keychain.set(nil, for: "apple.mut")
        case .youtubeMusic: Keychain.set(nil, for: "youtube.cookie")
        }
    }

    // MARK: Hộp nhập

    static func prompt(from presenter: UIViewController, title: String, message: String, placeholder: String,
                       text: String? = nil, action: String = L("Tiếp tục"), completion: @escaping (String?) -> Void) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addTextField { f in
            f.placeholder = placeholder
            f.text = text
            f.autocapitalizationType = .none
            f.autocorrectionType = .no
            f.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: L("Huỷ"), style: .cancel) { _ in completion(nil) })
        alert.addAction(UIAlertAction(title: action, style: .default) { _ in
            let v = (alert.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            completion(v.isEmpty ? nil : v)
        })
        var top = presenter
        while let next = top.presentedViewController { top = next }
        top.present(alert, animated: true, completion: nil)
    }

    private static func cancelled() -> UpdateError { return UpdateError(L("Đã huỷ"), cancelled: true) }

    // MARK: Liên kết (đăng nhập thật bằng trang web của dịch vụ)

    private static let safariUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 16_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.6 Mobile/15E148 Safari/604.1"

    func connect(_ s: MusicService, from presenter: UIViewController,
                 completion: @escaping (Result<String, UpdateError>) -> Void) {
        let finish: (Result<String, UpdateError>) -> Void = { result in
            DispatchQueue.main.async {
                if case .success = result {
                    self.clearDismissed(s)
                    self.syncSoon(s)
                }
                completion(result)
            }
        }
        guard s == .deezer else {
            finish(.failure(UpdateError(L("Chỉ còn hỗ trợ liên kết Deezer."))))
            return
        }
        WebLoginViewController.present(from: presenter, service: s, startURL: URL(string: "https://www.deezer.com/login")!, required: ["arl"],
                                       domains: ["deezer.com"]) { header, jar in
            guard header != nil else { finish(.failure(AccountSync.cancelled())); return }
            DispatchQueue.global(qos: .userInitiated).async {
                self.finishDeezer(jar, finish)
            }
        }
    }

    private func finishDeezer(_ jar: [String: String], _ finish: (Result<String, UpdateError>) -> Void) {
        guard let arl = jar["arl"] else { finish(.failure(UpdateError(L("Không thấy cookie đăng nhập Deezer.")))); return }
        Keychain.set(arl, for: "deezer.arl")
        guard let data = dzGW("deezer.getUserData", token: "", body: [:]), let user = data["USER"] as? [String: Any],
              let uid = user["USER_ID"] else {
            finish(.failure(UpdateError(L("Không đọc được tài khoản Deezer."))))
            return
        }
        let name = (user["BLOG_NAME"] as? String) ?? "Deezer"
        setAccount(.deezer, name: name, id: "\(uid)")
        finish(.success(name))
    }

    // MARK: Gọi API có đăng nhập

    private func postSync(_ urlString: String, headers: [String: String], body: Data?) -> [String: Any]? {
        guard let url = URL(string: urlString) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        request.timeoutInterval = 25
        request.setValue(AccountSync.safariUA, forHTTPHeaderField: "User-Agent")
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        let sem = DispatchSemaphore(value: 0)
        var out: [String: Any]?
        URLSession.shared.dataTask(with: request) { data, _, _ in
            if let data = data { out = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any] }
            sem.signal()
        }.resume()
        sem.wait()
        return out
    }

    // Deezer: API nội bộ của trang web (cookie arl).
    private func dzGW(_ method: String, token: String, body: [String: Any]) -> [String: Any]? {
        guard let arl = Keychain.get("deezer.arl"),
              let data = try? JSONSerialization.data(withJSONObject: body, options: []) else { return nil }
        let urlString = "https://www.deezer.com/ajax/gw-light.php?method=\(method)&input=3&api_version=1.0&api_token=\(token)"
        let json = postSync(urlString, headers: ["Cookie": "arl=\(arl)", "Content-Type": "text/plain;charset=UTF-8"], body: data)
        return json?["results"] as? [String: Any]
    }

    private func dzToken() -> String? {
        guard let r = dzGW("deezer.getUserData", token: "", body: [:]) else { return nil }
        return r["checkForm"] as? String
    }

    // MARK: Đọc danh sách từ Deezer (chạy ở luồng nền)

    private func deezerTracks(_ path: String, cap: Int) -> [SyncTrack] {
        var out: [SyncTrack] = []
        var index = 0
        while index < cap {
            guard let url = URL(string: "https://api.deezer.com\(path)?limit=100&index=\(index)"),
                  let j = Web.json(url) as? [String: Any], let data = j["data"] as? [[String: Any]], !data.isEmpty else { break }
            for t in data {
                guard let id = t["id"] as? Int, let title = t["title"] as? String else { continue }
                let artist = ((t["artist"] as? [String: Any])?["name"] as? String) ?? ""
                let sec = (t["duration"] as? NSNumber)?.doubleValue ?? 0
                out.append(SyncTrack(key: "dz:\(id)", track: ImportedTrack(title: title, artist: artist, duration: sec > 0 ? sec : nil)))
            }
            if j["next"] == nil { break }
            index += 100
        }
        return out
    }

    private func dzSong(_ t: [String: Any]) -> SyncTrack? {
        guard let id = t["SNG_ID"], let title = t["SNG_TITLE"] as? String else { return nil }
        let artist = (t["ART_NAME"] as? String) ?? ""
        let sec = Double("\(t["DURATION"] ?? "")") ?? 0
        return SyncTrack(key: "dz:\(id)", track: ImportedTrack(title: title, artist: artist, duration: sec > 0 ? sec : nil))
    }

    private func deezerPrivateLists(uid: String) -> [SyncList] {
        guard let token = dzToken() else { return [] }
        var lists: [SyncList] = []
        if let r = dzGW("deezer.pageProfile", token: token, body: ["user_id": uid, "tab": "loved", "nb": 300]),
           let tab = r["TAB"] as? [String: Any], let loved = tab["loved"] as? [String: Any], let data = loved["data"] as? [[String: Any]] {
            lists.append(SyncList(key: "acct:deezer:liked", name: L("Bài hát đã thích (Deezer)"), tracks: data.compactMap { dzSong($0) }))
        }
        if let r = dzGW("deezer.pageProfile", token: token, body: ["user_id": uid, "tab": "playlists", "nb": 100]),
           let tab = r["TAB"] as? [String: Any], let pl = tab["playlists"] as? [String: Any], let data = pl["data"] as? [[String: Any]] {
            for p in data.prefix(40) {
                guard let pid = p["PLAYLIST_ID"], let title = p["TITLE"] as? String else { continue }
                if let r2 = dzGW("deezer.pagePlaylist", token: token, body: ["playlist_id": "\(pid)", "lang": "en", "nb": 200, "start": 0, "tags": true]),
                   let songs = r2["SONGS"] as? [String: Any], let sd = songs["data"] as? [[String: Any]] {
                    let tracks = sd.compactMap { dzSong($0) }
                    if !tracks.isEmpty { lists.append(SyncList(key: "acct:deezer:playlist:\(pid)", name: "\(title) (Deezer)", tracks: tracks)) }
                }
            }
        }
        return lists
    }

    private func deezerLists() -> [SyncList] {
        guard let uid = accountId(.deezer) else { return [] }
        let priv = deezerPrivateLists(uid: uid)
        if !priv.isEmpty { return priv }
        var lists: [SyncList] = []
        lists.append(SyncList(key: "acct:deezer:liked", name: L("Bài hát đã thích (Deezer)"), tracks: deezerTracks("/user/\(uid)/tracks", cap: 300)))
        if let url = URL(string: "https://api.deezer.com/user/\(uid)/playlists?limit=100"),
           let j = Web.json(url) as? [String: Any], let data = j["data"] as? [[String: Any]] {
            for p in data.prefix(40) {
                guard let id = p["id"] as? Int, let title = p["title"] as? String else { continue }
                let tracks = deezerTracks("/playlist/\(id)/tracks", cap: 200)
                if !tracks.isEmpty { lists.append(SyncList(key: "acct:deezer:playlist:\(id)", name: "\(title) (Deezer)", tracks: tracks)) }
            }
        }
        return lists
    }

    // MARK: Đồng bộ

    func syncSoon(_ s: MusicService) {
        DispatchQueue.main.async {
            if self.syncing { return }
            self.syncing = true
            Toast.show(Lf("Đang đồng bộ %@…", s.title))
            DispatchQueue.global(qos: .utility).async {
                self.syncOne(s)
                DispatchQueue.main.async { self.syncing = false }
            }
        }
    }

    /// Đồng bộ lại tất cả tài khoản đã liên kết (gọi thủ công).
    func syncAll(manual: Bool) {
        DispatchQueue.main.async {
            // Chỉ còn Deezer là nguồn tài khoản; link cũ (Spotify/YouTube Music…)
            // ngừng tự đồng bộ nhưng vẫn hiện trong linkedServices để ngắt được.
            let services = self.linkedServices.filter { $0 == .deezer }
            if services.isEmpty || self.syncing { return }
            self.syncing = true
            if manual { Toast.show(L("Đang đồng bộ tài khoản nhạc…")) }
            DispatchQueue.global(qos: .utility).async {
                for s in services { self.syncOne(s) }
                self.defaults.set(Date().timeIntervalSince1970, forKey: "acct.lastSync")
                DispatchQueue.main.async { self.syncing = false }
            }
        }
    }

    /// Tự đồng bộ mỗi khi mở app nếu đã quá 12 giờ.
    func autoSyncIfNeeded() {
        let last = defaults.double(forKey: "acct.lastSync")
        if Date().timeIntervalSince1970 - last > 12 * 3600 { syncAll(manual: false) }
    }

    private func loadCache() {
        lock.lock()
        defer { lock.unlock() }
        if cacheLoaded { return }
        cacheLoaded = true
        if let data = try? Data(contentsOf: cacheURL()), let file = try? JSONDecoder().decode(MatchCacheFile.self, from: data) {
            cacheFile = file
        }
    }

    private func cacheURL() -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: nil)
        return dir.appendingPathComponent("account_match_cache.json")
    }

    private func saveCache() {
        lock.lock()
        let file = cacheFile
        lock.unlock()
        if let data = try? JSONEncoder().encode(file) { try? data.write(to: cacheURL(), options: .atomic) }
    }

    private func publish(_ lists: [SyncList], _ s: MusicService) {
        lock.lock()
        let songsByKey = cacheFile.songs
        lock.unlock()
        DispatchQueue.main.sync {
            for l in lists {
                var songs = l.directSongs
                for t in l.tracks { if let song = songsByKey[t.key] { songs.append(song) } }
                if songs.isEmpty && l.tracks.isEmpty { continue }
                Library.shared.importPlaylist(name: l.name, songs: songs, sourceURL: l.key, cover: s.rawValue)
            }
        }
    }

    private func syncOne(_ s: MusicService) {
        loadCache()
        guard s == .deezer else { return }
        let all = deezerLists()
        let skip = dismissed
        let lists = all.filter { !skip.contains($0.key) }
        if lists.isEmpty {
            Toast.show(Lf("%@: chưa đọc được playlist nào (kiểm tra quyền công khai/mạng).", s.title))
            return
        }
        publish(lists, s)

        var pending: [SyncTrack] = []
        var seen = Set<String>()
        lock.lock()
        for l in lists {
            for t in l.tracks where cacheFile.songs[t.key] == nil && !cacheFile.missed.contains(t.key) && !seen.contains(t.key) {
                seen.insert(t.key)
                pending.append(t)
            }
        }
        lock.unlock()
        let remaining = max(0, pending.count - maxMatchesPerRun)
        pending = Array(pending.prefix(maxMatchesPerRun))

        if !pending.isEmpty {
            let gate = DispatchSemaphore(value: 3)
            let group = DispatchGroup()
            var done = 0
            let total = pending.count
            for t in pending {
                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    gate.wait()
                    let song = PlaylistImporter.shared.bestMatch(for: t.track)
                    self.lock.lock()
                    if let song = song { self.cacheFile.songs[t.key] = song } else { self.cacheFile.missed.append(t.key) }
                    done += 1
                    let n = done
                    self.lock.unlock()
                    gate.signal()
                    if n % 60 == 0 {
                        self.saveCache()
                        Toast.show(Lf("%@: đã ghép %@/%@ bài…", s.title, n, total))
                    }
                    group.leave()
                }
            }
            group.wait()
            saveCache()
            publish(lists, s)
        }
        var songCount = 0
        lock.lock()
        for l in lists {
            songCount += l.directSongs.count
            for t in l.tracks where cacheFile.songs[t.key] != nil { songCount += 1 }
        }
        lock.unlock()
        var message = Lf("Đồng bộ %@ xong: %@ playlist, %@ bài.", s.title, lists.count, songCount)
        if remaining > 0 { message += Lf(" Còn %@ bài sẽ ghép ở lần đồng bộ sau.", remaining) }
        Toast.show(message)
    }
}
