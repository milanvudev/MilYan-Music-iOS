import Foundation

/// Gợi ý theo hành vi nghe ngay trên máy (không cần tài khoản, không gửi dữ liệu đi đâu):
///
/// 1. Chấm điểm ngầm (implicit feedback) từ PlayLog + thư viện:
///    nghe gần hết bài +3 · nghe dở +1.5/+0.5 · bỏ qua <15s -3 · thích/playlist +5 · tải về +1.5
///    rồi nhân hệ số giảm dần theo thời gian (chu kỳ bán rã 3 tuần) để ưu tiên gu mới nhất.
///    Bài bị bỏ qua >= 2 lần tự động bị chặn (tương đương "không thích").
/// 2. Xếp hạng lai: điểm nghệ sĩ (content-based, trọng số 75%) + điểm bài hát (25%).
///    Collaborative filtering đến từ Last.fm `artist.getSimilar` — nghệ sĩ "người nghe giống bạn
///    cũng nghe" được cộng điểm nhẹ khi user đã liên kết Last.fm (xem HomeFeed.recommendPersonal).
/// 3. Luật đầu ra: cấm bài đã nghe 48h qua, không xếp 2 bài cùng nghệ sĩ cạnh nhau,
///    trộn ~70% đúng gu / ~20% khám phá lân cận / ~10% thịnh hành.
/// 4. Cold start (chưa đủ dữ liệu): trả về danh sách trending để caller dùng thay.
final class RecommendationEngine {
    static let shared = RecommendationEngine()

    /// Hồ sơ gu: điểm theo khoá nghệ sĩ và theo videoId, kèm danh sách cấm.
    struct Taste {
        var artist: [String: Double] = [:]   // "id:<browseId>" hoặc "name:<tên chuẩn hoá>" -> điểm
        var names: [String: String] = [:]    // khoá -> tên hiển thị (để đặt tiêu đề kệ)
        var song: [String: Double] = [:]     // videoId -> điểm
        var blocked: Set<String> = []        // videoId: dislike / bỏ qua nhiều lần
        var played48h: Set<String> = []
        var maxArtist: Double = 0
        var maxSong: Double = 0
        var totalWeight: Double = 0
        var isCold: Bool { totalWeight < 1 }
    }

    /// Chu kỳ bán rã của gu: sau 3 tuần điểm còn một nửa → gu mới nổi được ưu tiên.
    private static let halfLifeDays = 21.0

    private init() {}

    private static func decay(_ date: Date) -> Double {
        let age = max(0, Date().timeIntervalSince(date)) / 86400
        return pow(0.5, age / halfLifeDays)
    }

    /// Các khoá nghệ sĩ của một bài: ưu tiên browseId, ngoài ra tách tên theo dấu phẩy/&/feat để
    /// "A, B" hay "A feat. B" vẫn khớp được khi một bên chỉ ghi một nghệ sĩ.
    static func artistKeys(_ song: Song) -> [String] {
        var keys: [String] = []
        if let id = song.artistId, !id.isEmpty { keys.append("id:" + id) }
        var names = song.artist.components(separatedBy: CharacterSet(charactersIn: ",&•"))
        var extra: [String] = []
        for part in names {
            let lower = part.lowercased()
            for sep in [" feat.", " feat ", " ft.", " ft ", " featuring ", " vs. ", " vs ", " & "] {
                if let r = lower.range(of: sep) {
                    extra.append(String(part[..<r.lowerBound]))
                    extra.append(String(part[r.upperBound...]))
                }
            }
        }
        names += extra
        for name in names {
            let norm = SongMatcher.normalize(name)
            if !norm.isEmpty { keys.append("name:" + norm) }
        }
        return keys
    }

    /// Khoá nghệ sĩ chính (dùng cho luật "không 2 bài cùng ca sĩ cạnh nhau").
    static func primaryArtistKey(_ song: Song) -> String {
        if let id = song.artistId, !id.isEmpty { return "id:" + id }
        return artistKeys(song).first ?? ""
    }

    private func add(_ taste: inout Taste, videoId: String, artist: String, artistId: String?, name: String?, weight: Double) {
        guard weight != 0 else { return }
        taste.song[videoId, default: 0] += weight
        var keys: [String] = []
        if let artistId = artistId, !artistId.isEmpty { keys.append("id:" + artistId) }
        let norm = SongMatcher.normalize(artist)
        if !norm.isEmpty { keys.append("name:" + norm) }
        for key in keys {
            taste.artist[key, default: 0] += weight
            if let name = name, !name.isEmpty { taste.names[key] = name }
        }
        if weight > 0 { taste.totalWeight += weight }
    }

    /// Dựng hồ sơ gu từ toàn bộ hành vi đã ghi: phát nhạc, thích, playlist, tải về.
    func buildTaste() -> Taste {
        var t = Taste()
        let lib = Library.shared

        // Like +5, tải về +1.5, thêm vào playlist +3 (like đã tính thì không cộng chồng).
        let likedIds = Set(lib.liked.map { $0.videoId })
        for s in lib.liked { add(&t, videoId: s.videoId, artist: s.artist, artistId: s.artistId, name: s.artist, weight: 5) }
        for s in lib.downloads { add(&t, videoId: s.videoId, artist: s.artist, artistId: s.artistId, name: s.artist, weight: 1.5) }
        for p in lib.playlists {
            for s in p.songs where !likedIds.contains(s.videoId) {
                add(&t, videoId: s.videoId, artist: s.artist, artistId: s.artistId, name: s.artist, weight: 3)
            }
        }

        // PlayLog: nguồn giàu nhất — có cả thời gian nghe thật của từng lượt.
        var skipCount: [String: Int] = [:]
        for rec in PlayLog.shared.records {
            let w = Self.decay(rec.date)
            let weight: Double
            if rec.seconds < 15 {
                weight = -3
                skipCount[rec.id, default: 0] += 1
            } else {
                // >80% thời lượng bài = nghe xong (+3); nghe một nửa đầu (+1.5); còn lại (+0.5).
                // Bản ghi cũ không có duration: coi >=3 phút là đã nghe xong.
                let ratio = (rec.duration ?? 0) > 0 ? rec.seconds / (rec.duration ?? 1) : min(1, rec.seconds / 180)
                weight = ratio > 0.8 ? 3 : (ratio > 0.4 ? 1.5 : 0.5)
            }
            add(&t, videoId: rec.id, artist: rec.artist, artistId: rec.artistId, name: rec.artist, weight: weight * w)
        }
        // "Dislike" ngầm: bài bị bỏ qua >= 2 lần → chặn hẳn khỏi gợi ý.
        t.blocked = Set(skipCount.filter { $0.value >= 2 }.keys)

        // Máy mới chưa có PlayLog: dùng lịch sử nghe (mỗi lượt +1 × decay).
        if PlayLog.shared.records.isEmpty {
            for entry in lib.history {
                add(&t, videoId: entry.song.videoId, artist: entry.song.artist,
                    artistId: entry.song.artistId, name: entry.song.artist, weight: Self.decay(entry.date))
            }
        }

        // Bài đã nghe trong 48h qua: cấm xuất hiện lại trong gợi ý.
        let cutoff = Date().addingTimeInterval(-48 * 3600)
        t.played48h = Set(PlayLog.shared.records.filter { $0.date >= cutoff }.map { $0.id })
        if t.played48h.isEmpty {
            t.played48h = Set(lib.history.filter { $0.date >= cutoff }.map { $0.song.videoId })
        }

        t.maxArtist = t.artist.values.max() ?? 0
        t.maxSong = t.song.values.max() ?? 0
        return t
    }

    /// Điểm gu của một bài ứng viên: 75% nghệ sĩ + 25% chính bài đó.
    func score(_ song: Song, taste: Taste) -> Double {
        if taste.blocked.contains(song.videoId) { return -1 }
        var a = 0.0
        for key in Self.artistKeys(song) { a = max(a, taste.artist[key] ?? 0) }
        let an = taste.maxArtist > 0 ? min(1, max(0, a) / taste.maxArtist) : 0
        let s = max(0, taste.song[song.videoId] ?? 0)
        let sn = taste.maxSong > 0 ? min(1, s / taste.maxSong) : 0
        return 0.75 * an + 0.25 * sn
    }

    /// Top nghệ sĩ theo gu (để biết search ai) — trả về tên hiển thị, điểm giảm dần.
    func topArtists(_ taste: Taste, limit: Int) -> [String] {
        var best: [String: (name: String, score: Double)] = [:]
        for (key, score) in taste.artist where score > 0 {
            guard let name = taste.names[key], !name.isEmpty else { continue }
            let display = name.components(separatedBy: ",").first?
                .trimmingCharacters(in: .whitespaces) ?? name
            if let cur = best[key], cur.score >= score { continue }
            best[key] = (display, score)
        }
        return best.values.sorted { $0.score > $1.score }.prefix(limit).map { $0.name }
    }

    /// Xếp hạng + luật đầu ra. `trending`: bài thịnh hành (charts) chiếm ~10%.
    /// Cold start: không đủ dữ liệu → trả trending + candidates nguyên thứ tự.
    func rank(_ candidates: [Song], taste: Taste, trending: [Song] = [], limit: Int = 20) -> [Song] {
        var seen = Set<String>()
        var pool = candidates.filter {
            seen.insert($0.videoId).inserted && !taste.blocked.contains($0.videoId) && !taste.played48h.contains($0.videoId)
        }
        if taste.isCold {
            var out = Array(trending.prefix(limit / 5))
            for s in pool where out.count < limit && !out.contains(s) { out.append(s) }
            return Self.fixAdjacency(out)
        }

        let scored = pool.map { ($0, score($0, taste: taste)) }.sorted { $0.1 > $1.1 }
        let matchedCount = Int((Double(limit) * 0.7).rounded())   // 14/20 đúng gu
        let exploreCount = Int((Double(limit) * 0.2).rounded())  // 4/20 khám phá lân cận
        var out: [Song] = scored.prefix(matchedCount).map { $0.0 }

        // Khám phá: bài điểm thấp hơn nhưng của nghệ sĩ chưa có trong danh sách — mở rộng gu từ từ.
        var usedArtists = Set(out.map { Self.primaryArtistKey($0) })
        var picked: [Song] = []
        for item in scored.dropFirst(matchedCount) where item.1 > 0 {
            if picked.count >= exploreCount { break }
            let key = Self.primaryArtistKey(item.0)
            guard usedArtists.insert(key).inserted else { continue }
            picked.append(item.0)
        }
        for item in scored.dropFirst(matchedCount) where picked.count < exploreCount {
            if !picked.contains(item.0) { picked.append(item.0) }
        }
        out += picked

        // 10% thịnh hành + lấp đầy nếu thiếu.
        for s in trending where out.count < limit && !out.contains(s)
            && !taste.blocked.contains(s.videoId) && !taste.played48h.contains(s.videoId) {
            out.append(s)
        }
        for item in scored where out.count < limit && !out.contains(item.0) { out.append(item.0) }
        return Self.fixAdjacency(Array(out.prefix(limit)))
    }

    /// Đổi chỗ để không có 2 bài cùng nghệ sĩ đứng cạnh nhau.
    private static func fixAdjacency(_ songs: [Song]) -> [Song] {
        var out = songs
        for i in 1..<out.count {
            guard primaryArtistKey(out[i]) == primaryArtistKey(out[i - 1]), !primaryArtistKey(out[i]).isEmpty else { continue }
            if let j = ((i + 1)..<out.count).first(where: {
                primaryArtistKey(out[$0]) != primaryArtistKey(out[i - 1]) && primaryArtistKey(out[$0]) != primaryArtistKey(out[i])
            }) {
                out.swapAt(i, j)
            }
        }
        return out
    }
}
