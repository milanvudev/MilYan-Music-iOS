import Foundation
import UIKit

extension Notification.Name {
    static let libraryChanged = Notification.Name("MochyiOSLibraryChanged")
}

/// Thư viện của người dùng: yêu thích, playlist, lịch sử nghe, danh sách bài đã tải. Lưu thành JSON trong Application Support.
final class Library {
    static let shared = Library()

    private(set) var liked: [Song] = []
    private(set) var playlists: [Playlist] = []
    private(set) var history: [HistoryEntry] = []
    private(set) var downloads: [Song] = []
    private(set) var imported: [Song] = []   // nhạc nhập từ file trong máy

    struct Store: Codable {
        var liked: [Song]
        var playlists: [Playlist]
        var history: [HistoryEntry]
        var downloads: [Song]
        var imported: [Song]? = nil
    }

    private let ioQueue = DispatchQueue(label: "mochyios.library.io")
    private let historyLimit = 500

    // MARK: - Thư mục

    static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("MochyiOS", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: nil)
        return dir
    }

    static var downloadsDirectory: URL {
        let dir = supportDirectory.appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: nil)
        return dir
    }

    private var fileURL: URL {
        return Library.supportDirectory.appendingPathComponent("library.json")
    }

    // MARK: - Nạp và lưu

    private init() {
        guard let data = try? Data(contentsOf: fileURL),
              let store = try? JSONDecoder().decode(Store.self, from: data) else { return }
        liked = store.liked
        playlists = store.playlists
        history = store.history
        downloads = store.downloads
        imported = store.imported ?? []
    }

    private func save() {
        let store = Store(liked: liked, playlists: playlists, history: history, downloads: downloads, imported: imported)
        let url = fileURL
        ioQueue.async {
            if let data = try? JSONEncoder().encode(store) {
                try? data.write(to: url, options: .atomic)
            }
        }
        NotificationCenter.default.post(name: .libraryChanged, object: nil)
    }

    // MARK: - Sao lưu / khôi phục

    /// Bản chụp dữ liệu để sao lưu (không gồm tệp nhạc đã tải, chỉ gồm danh sách).
    func snapshot() -> Store {
        return Store(liked: liked, playlists: playlists, history: history, downloads: [])
    }

    /// Gộp dữ liệu từ bản sao lưu vào thư viện hiện tại, không xoá hay ghi đè gì đang có. Trả về số mục thêm mới.
    @discardableResult
    func merge(_ other: Store) -> Int {
        var added = 0
        for song in other.liked where !liked.contains(song) {
            liked.append(song)
            added += 1
        }
        for playlist in other.playlists {
            if let index = playlists.firstIndex(where: { $0.id == playlist.id }) {
                for song in playlist.songs where !playlists[index].songs.contains(song) {
                    playlists[index].songs.append(song)
                    added += 1
                }
            } else {
                playlists.append(playlist)
                added += 1 + playlist.songs.count
            }
        }
        let known = Set(history.map { "\($0.song.videoId)|\(Int($0.date.timeIntervalSince1970))" })
        for entry in other.history where !known.contains("\(entry.song.videoId)|\(Int(entry.date.timeIntervalSince1970))") {
            history.append(entry)
            added += 1
        }
        history.sort { $0.date > $1.date }
        if history.count > historyLimit { history = Array(history.prefix(historyLimit)) }
        save()
        return added
    }

    /// Thay yêu thích/playlist/lịch sử bằng dữ liệu từ tài khoản (dùng khi máy này chưa có thay đổi nào chưa đồng bộ).
    /// Giữ lại danh sách bài đã tải trên máy và playlist "đã tải trên tài khoản" (tự dựng lại).
    func replaceFromCloud(_ other: Store) {
        liked = other.liked
        let keep = playlists.filter { $0.id == Library.cloudDownloadsId }
        playlists = other.playlists.filter { $0.id != Library.cloudDownloadsId } + keep
        history = Array(other.history.sorted { $0.date > $1.date }.prefix(historyLimit))
        save()
    }

    static let cloudDownloadsId = "acct-downloads"

    /// Xoá dữ liệu thuộc tài khoản khi đăng xuất — tránh lẫn dữ liệu khi đăng nhập tài khoản khác.
    /// Giữ lại bài đã tải và playlist nhập từ file/dịch vụ (dữ liệu của máy, không thuộc tài khoản).
    func resetForAccountSwitch() {
        liked.removeAll()
        history.removeAll()
        playlists.removeAll { $0.sourceURL == nil }
        save()
    }

    /// Danh sách bài đã tải trên các máy khác của tài khoản: gom thành một playlist để tải lại một chạm.
    func setCloudDownloads(_ songs: [Song]) {
        let missing = songs.filter { !isDownloaded($0) }
        if let index = playlists.firstIndex(where: { $0.id == Library.cloudDownloadsId }) {
            if missing.isEmpty { playlists.remove(at: index) } else { playlists[index].songs = missing }
        } else if !missing.isEmpty {
            playlists.append(Playlist(id: Library.cloudDownloadsId, name: L("Đã tải trên tài khoản"), songs: missing, created: Date()))
        } else {
            return
        }
        save()
    }

    // MARK: - Yêu thích

    func isLiked(_ song: Song) -> Bool {
        return liked.contains(song)
    }

    @discardableResult
    func toggleLike(_ song: Song) -> Bool {
        if let index = liked.firstIndex(of: song) {
            liked.remove(at: index)
            save()
            LibrarySync.shared.likeChanged(song, liked: false)
            return false
        }
        liked.insert(song, at: 0)
        save()
        LibrarySync.shared.likeChanged(song, liked: true)
        return true
    }

    func removeLiked(at index: Int) {
        guard index >= 0 && index < liked.count else { return }
        let song = liked[index]
        liked.remove(at: index)
        save()
        LibrarySync.shared.likeChanged(song, liked: false)
    }

    // MARK: - Playlist

    func playlist(id: String) -> Playlist? {
        return playlists.first { $0.id == id }
    }

    @discardableResult
    func createPlaylist(name: String, with song: Song? = nil) -> Playlist {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let list = Playlist(id: UUID().uuidString, name: clean.isEmpty ? L("Playlist mới") : clean,
                            songs: song.map { [$0] } ?? [], created: Date())
        playlists.insert(list, at: 0)
        save()
        LibrarySync.shared.playlistUpserted(list)
        return list
    }

    /// Nhập một danh sách bài vào playlist: cùng link gốc thì cập nhật (chỉ thêm bài mới), không thì tạo playlist mới.
    @discardableResult
    func importPlaylist(name: String, songs: [Song], sourceURL: String, cover: String? = nil) -> (playlist: Playlist, added: Int) {
        if let i = playlists.firstIndex(where: { $0.sourceURL == sourceURL }) {
            var added = 0
            for song in songs where !playlists[i].songs.contains(song) {
                playlists[i].songs.append(song)
                added += 1
            }
            if playlists[i].cover == nil { playlists[i].cover = cover }
            save()
            return (playlists[i], added)
        }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var unique: [Song] = []
        for song in songs where !unique.contains(song) { unique.append(song) }
        var list = Playlist(id: UUID().uuidString, name: clean.isEmpty ? L("Playlist nhập") : clean, songs: unique, created: Date())
        list.sourceURL = sourceURL
        list.cover = cover
        playlists.insert(list, at: 0)
        save()
        return (list, unique.count)
    }

    func renamePlaylist(id: String, name: String) {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty { return }
        playlists[i].name = clean
        save()
        LibrarySync.shared.playlistUpserted(playlists[i])
    }

    func deletePlaylist(id: String) {
        if let key = playlists.first(where: { $0.id == id })?.sourceURL, key.hasPrefix("acct:") {
            AccountSync.shared.dismiss(key)
        }
        if let pl = playlists.first(where: { $0.id == id }) {
            LibrarySync.shared.playlistDeleted(pl)
        }
        PlaylistCover.remove(file: playlists.first(where: { $0.id == id })?.customCover)
        playlists.removeAll { $0.id == id }
        save()
    }

    func setCustomCover(id: String, image: UIImage) {
        guard let index = playlists.firstIndex(where: { $0.id == id }),
              let file = PlaylistCover.save(image, playlistId: id) else { return }
        PlaylistCover.remove(file: playlists[index].customCover)
        playlists[index].customCover = file
        save()
    }

    func clearCustomCover(id: String) {
        guard let index = playlists.firstIndex(where: { $0.id == id }) else { return }
        PlaylistCover.remove(file: playlists[index].customCover)
        playlists[index].customCover = nil
        save()
    }

    /// false nếu bài đã có trong playlist.
    @discardableResult
    func add(_ song: Song, toPlaylist id: String) -> Bool {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return false }
        if playlists[i].songs.contains(song) { return false }
        playlists[i].songs.append(song)
        save()
        LibrarySync.shared.playlistUpserted(playlists[i])
        return true
    }

    func removeSong(at index: Int, fromPlaylist id: String) {
        guard let i = playlists.firstIndex(where: { $0.id == id }),
              index >= 0 && index < playlists[i].songs.count else { return }
        playlists[i].songs.remove(at: index)
        save()
        LibrarySync.shared.playlistUpserted(playlists[i])
    }

    func moveSong(from: Int, to: Int, inPlaylist id: String) {
        guard let i = playlists.firstIndex(where: { $0.id == id }),
              from >= 0, to >= 0, from < playlists[i].songs.count, to < playlists[i].songs.count else { return }
        let song = playlists[i].songs.remove(at: from)
        playlists[i].songs.insert(song, at: to)
        save()
        LibrarySync.shared.playlistUpserted(playlists[i])
    }

    // MARK: - Lịch sử

    func addHistory(_ song: Song) {
        // Mỗi bài chỉ xuất hiện một lần trong lịch sử, lần nghe gần nhất nằm trên cùng.
        history.removeAll { $0.song == song }
        history.insert(HistoryEntry(song: song, date: Date()), at: 0)
        if history.count > historyLimit { history.removeLast(history.count - historyLimit) }
        save()
        LibrarySync.shared.playStarted(song)
    }

    func removeHistory(at index: Int) {
        guard index >= 0 && index < history.count else { return }
        let song = history[index].song
        history.remove(at: index)
        save()
        LibrarySync.shared.historyEntryRemoved(song)
    }

    func clearHistory() {
        history.removeAll()
        save()
        LibrarySync.shared.historyCleared()
    }

    /// Các bài nghe gần đây, không trùng.
    func recentSongs(limit: Int) -> [Song] {
        var seen = Set<String>()
        var out: [Song] = []
        for entry in history {
            if seen.contains(entry.song.videoId) { continue }
            seen.insert(entry.song.videoId)
            out.append(entry.song)
            if out.count >= limit { break }
        }
        return out
    }

    /// Nghệ sĩ nghe nhiều nhất (đếm theo lịch sử).
    func topArtists(limit: Int) -> [String] {
        var counts: [String: Int] = [:]
        for entry in history {
            let name = entry.song.artist.trimmingCharacters(in: .whitespaces)
            if name.isEmpty { continue }
            counts[name, default: 0] += 1
        }
        let sorted = counts.sorted { $0.value > $1.value }
        return sorted.prefix(limit).map { $0.key }
    }

    // MARK: - Tải xuống

    func isDownloaded(_ song: Song) -> Bool {
        if song.videoId.hasPrefix("local-") { return localURL(for: song.videoId) != nil }
        return downloads.contains(song) && localURL(for: song.videoId) != nil
    }

    func localURL(for videoId: String) -> URL? {
        // Bài từ nguồn ngoài (videoId có "dz:"/"tidal:") có thể là FLAC/MP3 chứ không chỉ M4A.
        let exts = videoId.hasPrefix("local-") || videoId.contains(":")
            ? ["m4a", "mp3", "flac", "aac", "wav", "caf", "aiff", "aif", "mp4", "m4b", "ogg", "opus"]
            : ["m4a"]
        for ext in exts {
            let url = Library.downloadsDirectory.appendingPathComponent(videoId + "." + ext)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return nil
    }

    // MARK: - Nhạc đã nhập

    /// Mọi bài đã nhập: file nhập từ máy và bài của các playlist nhập từ dịch vụ khác (không trùng).
    var allImported: [Song] {
        var seen = Set<String>(), out: [Song] = []
        for s in imported + playlists.filter({ $0.sourceURL != nil }).flatMap({ $0.songs }) where !seen.contains(s.videoId) {
            seen.insert(s.videoId)
            out.append(s)
        }
        return out
    }

    func addImported(_ song: Song) {
        imported.removeAll { $0 == song }
        imported.insert(song, at: 0)
        save()
    }

    func removeImported(_ song: Song) {
        guard song.videoId.hasPrefix("local-") else { return }
        if let url = localURL(for: song.videoId) { try? FileManager.default.removeItem(at: url) }
        try? FileManager.default.removeItem(at: Library.downloadsDirectory.appendingPathComponent(song.videoId + ".jpg"))
        DownloadStore.remove(song.videoId)
        imported.removeAll { $0 == song }
        for i in playlists.indices { playlists[i].songs.removeAll { $0 == song } }
        liked.removeAll { $0 == song }
        save()
    }

    func addDownload(_ song: Song) {
        downloads.removeAll { $0 == song }
        downloads.insert(song, at: 0)
        save()
    }

    func removeDownload(_ song: Song) {
        if let url = localURL(for: song.videoId) { try? FileManager.default.removeItem(at: url) }
        DownloadStore.remove(song.videoId)
        downloads.removeAll { $0 == song }
        save()
    }

    func removeAllDownloads() {
        for song in downloads {
            if let url = localURL(for: song.videoId) { try? FileManager.default.removeItem(at: url) }
            DownloadStore.remove(song.videoId)
        }
        downloads.removeAll()
        save()
    }

    func fileSize(of song: Song) -> Int64 {
        guard let url = localURL(for: song.videoId),
              let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? NSNumber else { return 0 }
        return size.int64Value
    }

    func totalDownloadBytes() -> Int64 {
        var total: Int64 = 0
        for song in downloads { total += fileSize(of: song) }
        return total
    }
}
