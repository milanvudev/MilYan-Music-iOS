import Foundation

/// Nguồn gợi ý cho trang chủ: bảng xếp hạng, nhạc mới, và "Vì bạn nghe …" theo lịch sử nghe. Lưu cache theo ngày.
final class HomeFeed {
    static let shared = HomeFeed()

    private(set) var shelves: [Shelf] = []
    private(set) var isLoading = false
    private(set) var lastError: String?

    private struct Cache: Codable {
        let day: String
        let shelves: [Shelf]
    }

    private init() {
        if let data = try? Data(contentsOf: cacheURL), let cache = try? JSONDecoder().decode(Cache.self, from: data) {
            shelves = cache.shelves
        }
    }

    private var cacheURL: URL {
        return Library.supportDirectory.appendingPathComponent("home.json")
    }

    private static func dayString() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: Date())
    }

    private func cachedForToday() -> Bool {
        guard let data = try? Data(contentsOf: cacheURL),
              let cache = try? JSONDecoder().decode(Cache.self, from: data) else { return false }
        return cache.day == HomeFeed.dayString() && !cache.shelves.isEmpty
    }

    /// Bài nổi bật hôm nay (đổi theo ngày, lấy từ hàng nhạc mới đầu tiên).
    func heroSong() -> (song: Song, kicker: String)? {
        guard let shelf = shelves.first(where: { $0.title.hasPrefix(L("Vì bạn nghe")) }) ?? shelves.first else { return nil }
        let pool = Array(shelf.songs.prefix(10))
        if pool.isEmpty { return nil }
        let day = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0
        let song = pool[day % pool.count]
        let kicker = shelf.title.hasPrefix(L("Vì bạn nghe")) ? shelf.title.uppercased() : L("GỢI Ý HÔM NAY")
        return (song, kicker)
    }

    /// Toàn bộ ứng viên cho thẻ "Gợi ý hôm nay" (tối đa 10), xoay theo ngày — vuốt để chuyển bài.
    func heroPool() -> [(song: Song, kicker: String)] {
        guard let shelf = shelves.first(where: { $0.title.hasPrefix(L("Vì bạn nghe")) }) ?? shelves.first else { return [] }
        let pool = Array(shelf.songs.prefix(10))
        if pool.isEmpty { return [] }
        let day = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0
        let kicker = shelf.title.hasPrefix(L("Vì bạn nghe")) ? shelf.title.uppercased() : L("GỢI Ý HÔM NAY")
        return (0..<pool.count).map { i in
            (song: pool[(day + i) % pool.count], kicker: kicker)
        }
    }

    // MARK: - Bộ lọc: chỉ nhạc Việt của nghệ sĩ trẻ, bản gốc

    /// Nghệ sĩ Việt trẻ / đang hot (so khớp theo tên đã bỏ dấu, viết thường).
    static let youngArtists: [String] = [
        "son tung", "hieuthuhai", "mck", "wren evans", "low g", "obito", "hurrykng", "tang duy tan", "amee", "orange",
        "grey d", "hoang dung", "vu.", "duc phuc", "hoa minzy", "bich phuong", "mono", "jack", "binz", "karik",
        "duong domic", "buitruonglinh", "phuong ly", "chi pu", "tlinh", "bray", "ca hoi hoang", "le hieu", "anh tu",
        "datkaa", "kay tran", "negav", "justatee", "andree right hand", "rhyder", "pháo", "phao", "da lab", "chillies",
        "thinh suy", "wxrdie", "gducky", "ngot", "madihu", "hoang duyen", "marzuz", "changg", "pialinh",
        "tuan hung", "nhu viet", "myra tran", "han sara", "juky san", "huong ly", "erik", "hoaprox", "citii", "mr.siro",
        "den vau", "lyly", "trung quan", "lou hoang", "vu cat tuong", "quanvrox", "cukak", "thanh hung", "vsoul",
        "6 kay", "nguyen hung", "tien tien", "ngo lan huong", "van mai huong", "thuy chi", "yuno bigboi", "wean",
        "khoi vu", "mikelodic", "pham quynh anh", "hoang ton", "dat g", "du uyen", "linh cao", "mew amazing",
        "trinh thang binh", "bui anh tuan", "ho quang hieu", "nguyen tran trung quan", "pion"
    ]

    private static let blockedWords: [String] = [
        "remix", "lofi", "lo-fi", "lo fi", "cover", "karaoke", "beat", "instrumental", "nightcore", "slowed", "sped up",
        "speed up", "reverb", "mashup", "live", "acoustic", "version", "ver.", "bolero", "tru tinh", "hat lai",
        "playlist", "1 hour", "tong hop", "lien khuc", "dj ", " edm", "extended", "vinahouse", "tone nu", "tone nam",
        "full album", "medley", "off vocal", "piano", "guitar", "sleep", "chill hop", "orinn", "house"
    ]

    private static let blockedArtists: [String] = [
        "quang le", "le quyen", "dam vinh hung", "nhu quynh", "tuan vu", "ngoc son", "phi nhung", "truong vu", "che linh",
        "duy khanh", "huong lan", "thanh tuyen", "elvis phuong", "ngoc ha", "giao tien", "le sang", "thien quang",
        "quynh trang", "dan nguyen", "lam truong", "bang kieu", "manh quynh", "cam ly", "ho ngoc ha", "tuan ngoc",
        "khanh ly", "ngoc lan", "dj", "various artists", "topic"
    ]

    private static func fold(_ text: String) -> String {
        let t = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi_VN"))
        return t.replacingOccurrences(of: "đ", with: "d").replacingOccurrences(of: "Đ", with: "d").lowercased()
    }

    /// Khớp nguyên từ (không khớp giữa chữ: "beat" không dính "heartbeat").
    private static func hasTerm(_ text: String, _ term: String) -> Bool {
        let t = term.trimmingCharacters(in: .whitespaces)
        var search = text.startIndex..<text.endIndex
        while let r = text.range(of: t, range: search) {
            let before = r.lowerBound == text.startIndex ? " " : String(text[text.index(before: r.lowerBound)])
            let after = r.upperBound == text.endIndex ? " " : String(text[r.upperBound])
            let isWord: (String) -> Bool = { $0.rangeOfCharacter(from: CharacterSet.alphanumerics) != nil }
            if !isWord(before) && (!isWord(after) || t.hasSuffix(".")) { return true }
            search = r.upperBound..<text.endIndex
        }
        return false
    }

    private static func isOriginalTitle(_ song: Song) -> Bool {
        let title = fold(song.title)
        for word in blockedWords where hasTerm(title, word) { return false }
        let sub = fold(song.subtitle)
        if hasTerm(sub, "remix") || hasTerm(sub, "karaoke") { return false }
        return true
    }

    private static func isBlockedArtist(_ song: Song) -> Bool {
        let artist = fold(song.artist)
        return blockedArtists.contains { hasTerm(artist, $0) }
    }

    private static func isYoungArtist(_ song: Song) -> Bool {
        let artist = fold(song.artist)
        return youngArtists.contains { hasTerm(artist, $0) }
    }

    /// Từ khoá nhạc vàng / bolero / trữ tình / nhạc AI — chỉ ẩn ở Khám phá, tìm kiếm vẫn ra.
    private static let goldenWords: [String] = [
        "bolero", "tru tinh", "tinh ca", "nhac vang", "vang do", "nhac do", "nhac vang do",
        "cai luong", "tai tu", "ho nhau", "luu thuy", "phieu lau", "que huong", "nam ai",
        "dao hoa", "kim tien", "hoai lang", "mong tung", "suno", "udio", "ai generated",
        "nhac ai", "bai hat ai", "ai cover", "ai song"
    ]

    static func isGoldenOldie(_ song: Song) -> Bool {
        for raw in [song.title, song.subtitle, song.artist] {
            let text = fold(raw)
            for word in goldenWords where hasTerm(text, word) { return true }
        }
        return false
    }

    /// Lọc cho trang Khám phá: sạch remix/cover/artists chặn + nhạc vàng/bolero/nhạc AI.
    static func cleanExplore(_ songs: [Song]) -> [Song] {
        clean(songs, requireYoung: false).filter { !isGoldenOldie($0) }
    }

    /// `requireYoung`: chỉ nhận nghệ sĩ nằm trong danh sách trẻ; không bật thì chỉ loại bản remix/cover và nghệ sĩ bolero/trung niên.
    static func clean(_ songs: [Song], requireYoung: Bool) -> [Song] {
        var seen = Set<String>()
        var out: [Song] = []
        for song in songs {
            guard isOriginalTitle(song), !isBlockedArtist(song) else { continue }
            if requireYoung && !isYoungArtist(song) { continue }
            let key = fold(song.title).trimmingCharacters(in: .whitespaces)
            if !seen.insert(song.videoId).inserted || !seen.insert(key).inserted { continue }
            out.append(song)
        }
        return out
    }

    func load(force: Bool, completion: @escaping () -> Void) {
        if isLoading { return }
        if !force && cachedForToday() {
            completion()
            return
        }
        isLoading = true
        lastError = nil
        // Kéo làm mới: xoá kệ cũ để các mục mới (bài khác) được nối vào, không dính cache theo tên.
        if force { shelves = [] }
        let year = Calendar.current.component(.year, from: Date())
        let day = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0
        let lock = NSLock()
        var charts: [Shelf] = []
        var tiktok: [Song] = []
        var errors: [String] = []

        func add(_ error: Error) { lock.lock(); errors.append(error.localizedDescription); lock.unlock() }

        // Giai đoạn A (4 request): đủ nhanh để hiện trang chủ ngay — phần còn lại đổ về sau.
        // Kệ "Vì bạn nghe …" không còn nằm ở đây: recommendPersonal() chạy song song và merge sau.
        let groupA = DispatchGroup()

        groupA.enter()
        InnerTube.shared.browse("FEmusic_charts", formData: ["selectedValues": ["VN"]]) { result in
            if case .success(let found) = result, let first = found.first {
                let ok = HomeFeed.clean(first.songs, requireYoung: true)
                if ok.count >= 3 { lock.lock(); charts = [Shelf(title: L("Xu hướng"), songs: Array(ok.prefix(20)))]; lock.unlock() }
            }
            groupA.leave()
        }

        for query in ["nhạc việt hot tiktok \(year)", "bài hát viral tiktok việt nam", "nhạc trẻ trend tiktok gốc"] {
            groupA.enter()
            InnerTube.shared.search(query) { result in
                switch result {
                case .success(let songs):
                    lock.lock(); tiktok += HomeFeed.clean(songs, requireYoung: false); lock.unlock()
                case .failure(let error): add(error)
                }
                groupA.leave()
            }
        }

        // Giai đoạn B: danh mục chi tiết, nghệ sĩ trẻ đang lên, nhạc mới.
        // ~30 truy vấn — chỉ chạy tối đa 4 luồng cùng lúc để không nghẽn mạng (trước đây bắn hết một lúc
        // khiến nhiều mục tải rất lâu hoặc kẹt trạng thái "đang tải").
        let groupB = DispatchGroup()
        var fresh: [Song] = []
        var rising: [Int: [Song]] = [:]
        var extraSongs: [Int: [Song]] = [:]
        var jobs: [(@escaping () -> Void) -> Void] = []

        for query in ["nhạc trẻ mới \(year)", "vpop hits mới \(year)"] {
            jobs.append { done in
                groupB.enter()
                InnerTube.shared.search(query) { result in
                    switch result {
                    case .success(let songs):
                        lock.lock(); fresh += HomeFeed.clean(songs, requireYoung: false); lock.unlock()
                    case .failure(let error): add(error)
                    }
                    done()
                }
            }
        }

        // Mỗi ngày xoay vòng 5 nghệ sĩ trẻ để gợi ý đa dạng.
        let names = ["Sơn Tùng M-TP", "HIEUTHUHAI", "MCK", "Wren Evans", "Low G", "AMEE", "Grey D", "Hoàng Dũng", "Đức Phúc", "Tăng Duy Tân",
                     "Dương Domic", "buitruonglinh", "tlinh", "Orange", "Vũ.", "Obito", "HURRYKNG", "Binz", "Hòa Minzy", "Bích Phương",
                     "Justatee", "Phương Ly", "Rhyder", "Hoàng Duyên", "marzuz"]
        for k in 0..<5 {
            let name = names[(day * 5 + k) % names.count]
            jobs.append { done in
                groupB.enter()
                InnerTube.shared.search(name + " bài hát") { result in
                    switch result {
                    case .success(let songs):
                        let ok = HomeFeed.clean(songs, requireYoung: true)
                        lock.lock(); rising[k] = Array(ok.prefix(4)); lock.unlock()
                    case .failure(let error): add(error)
                    }
                    done()
                }
            }
        }

        // Các danh mục riêng: mỗi thể loại một truy vấn, tách thành từng mục trên trang chủ
        // (nhạc trẻ, nhạc hot, đang nổi, US-UK, K-pop, ballad, nhạc AI, ca sĩ đã nghe…).
        // Thứ tự như Spotify/Apple Music: thịnh hành trước, thể loại lớn ở giữa, mục phụ ở cuối.
        let categoryQueries: [(query: String, title: String)] = [
            ("bài hát đang nổi", L("Đang nổi")),
            ("nhạc trẻ hay nhất \(year)", L("Nhạc trẻ")),
            ("nhạc hot nhất hiện nay", L("Nhạc hot")),
            ("kpop hot", L("K-pop")),
            ("nhạc trung hoa hay nhất", L("Nhạc Trung")),
            ("nhạc hàn ballad hot", L("Nhạc Hàn")),
            ("nhạc nhật anime gốc", L("Nhạc Nhật")),
            ("top hits us uk", L("US-UK")),
            ("ballad hay", L("Ballad")),
            ("rock hits", L("Rock")),
            ("nhạc dance electronic", L("Dance")),
            ("nhạc phim hay nhất", L("Nhạc phim")),
            ("nhạc phim hàn quốc ost", L("OST Hàn")),
            ("guitar acoustic hay", L("Acoustic")),
            ("lofi chill beats", L("Lo-fi")),
            ("rap vietnam hot", L("Rap")),
            ("nhạc đỏ bolero trữ tình", L("Nhạc đỏ")),
            ("nhạc ai công nghệ mới nhất", L("Nhạc AI")),
            ("ai generated music viral", L("Nhạc AI khác")),
            ("ca sĩ việt hot nhất", L("Ca sĩ đã nghe")),
            ("nhạc gây nghiện tiktok", L("Nhạc rung"))
        ]
        for (i, entry) in categoryQueries.enumerated() {
            jobs.append { done in
                groupB.enter()
                InnerTube.shared.search(entry.query) { result in
                    switch result {
                    case .success(let songs):
                        lock.lock(); extraSongs[i] = HomeFeed.clean(songs, requireYoung: false); lock.unlock()
                    case .failure(let error): add(error)
                    }
                    done()
                }
            }
        }

        // Chạy jobs theo đợt tối đa 4 request cùng lúc.
        var nextJob = 0
        var running = 0
        func pump() {
            while running < 4 && nextJob < jobs.count {
                running += 1
                let job = jobs[nextJob]
                nextJob += 1
                job {
                    running -= 1
                    groupB.leave()
                    pump()
                }
            }
        }
        pump()

        /// Nối các mục mới vào danh sách (bỏ mục trùng tên), lưu cache rồi báo UI vẽ lại.
        /// Kệ "Vì bạn nghe …" chỉ giữ bản mới nhất — nghệ sĩ top đổi thì kệ cũ bị thay.
        func merge(_ newShelves: [Shelf]) {
            var shelves = self.shelves
            var changed = false
            if newShelves.contains(where: { $0.title.hasPrefix(L("Vì bạn nghe")) }) {
                let kept = shelves.filter { !$0.title.hasPrefix(L("Vì bạn nghe")) }
                changed = kept.count != shelves.count
                shelves = kept
            }
            for shelf in newShelves where !shelves.contains(where: { $0.title == shelf.title }) {
                shelves.append(shelf)
                changed = true
            }
            guard changed else { return }
            self.shelves = shelves
            let cache = Cache(day: HomeFeed.dayString(), shelves: shelves)
            if let data = try? JSONEncoder().encode(cache) {
                try? data.write(to: self.cacheURL, options: .atomic)
            }
            completion()
        }

        /// Gợi ý cá nhân hoá bằng RecommendationEngine: dựng hồ sơ gu từ hành vi nghe →
        /// search các nghệ sĩ top (cộng thêm nghệ sĩ tương tự từ Last.fm nếu đã liên kết —
        /// đó là phần collaborative filtering) → chấm điểm, lọc bài 48h, xếp lại rồi merge.
        /// Chạy song song với nhóm A/B; xong lúc nào merge lúc đó.
        func recommendPersonal() {
            var taste = RecommendationEngine.shared.buildTaste()
            guard !taste.isCold else { return }
            let artists = RecommendationEngine.shared.topArtists(taste, limit: 6)
            guard !artists.isEmpty else { return }

            func run(names: [String], taste: RecommendationEngine.Taste) {
                var seenNames = Set<String>()
                let all = Array(names.filter { seenNames.insert($0.lowercased()).inserted }.prefix(8))
                guard !all.isEmpty else { return }
                var candidates: [Song] = []
                let plock = NSLock()
                var idx = 0, running = 0, completed = 0, finished = false

                func finish() {
                    guard !finished else { return }
                    finished = true
                    let pool = HomeFeed.clean(candidates, requireYoung: false)
                    let trending = charts.flatMap { $0.songs } + HomeFeed.clean(tiktok, requireYoung: false)
                    let ranked = RecommendationEngine.shared.rank(pool, taste: taste, trending: trending)
                    if ranked.count >= 3 {
                        merge([Shelf(title: Lf("Vì bạn nghe %@", artists.first ?? ""), songs: ranked)])
                    }
                }
                func pump() {
                    while running < 3 && idx < all.count {
                        running += 1
                        let name = all[idx]
                        idx += 1
                        InnerTube.shared.search(name + " bài hát") { result in
                            if case .success(let songs) = result {
                                plock.lock(); candidates += songs; plock.unlock()
                            }
                            running -= 1
                            completed += 1
                            if completed >= all.count { finish() } else { pump() }
                        }
                    }
                }
                pump()
            }

            if LastFM.shared.isLoggedIn, let top = artists.first {
                LastFM.shared.similarArtists(top) { result in
                    if case .success(let names) = result, !names.isEmpty {
                        // Nghệ sĩ tương tự (collaborative filtering) được cộng điểm nhẹ vào gu.
                        for n in names.prefix(6) {
                            let key = "name:" + SongMatcher.normalize(n)
                            taste.artist[key, default: 0] += 1.5
                            taste.names[key] = n
                        }
                        run(names: artists + names.prefix(4).map { $0 }, taste: taste)
                    } else {
                        run(names: artists, taste: taste)
                    }
                }
            } else {
                run(names: artists, taste: taste)
            }
        }
        recommendPersonal()

        // Hiện trang chủ ngay khi nhóm A xong; nhóm B về thì nối thêm mục vào cuối.
        groupA.notify(queue: .main) { [weak self] in
            guard let self = self else { return }
            var shelves: [Shelf] = []
            let hot = HomeFeed.clean(tiktok, requireYoung: false)
            if hot.count >= 3 { shelves.append(Shelf(title: L("Hot TikTok"), songs: Array(hot.prefix(20)))) }
            shelves += charts
            if !shelves.isEmpty { merge(shelves) }
        }

        groupB.notify(queue: .main) { [weak self] in
            guard let self = self else { return }
            self.isLoading = false
            var shelves: [Shelf] = []
            let mix = HomeFeed.clean((0..<5).flatMap { rising[$0] ?? [] }, requireYoung: true)
            if mix.count >= 3 { shelves.append(Shelf(title: L("Nghệ sĩ trẻ đang lên"), songs: Array(mix.prefix(20)))) }
            let newer = HomeFeed.clean(fresh, requireYoung: false)
            if newer.count >= 3 { shelves.append(Shelf(title: L("Nhạc trẻ mới"), songs: Array(newer.prefix(20)))) }
            // Danh mục: bỏ bài đã xuất hiện ở các mục trước để mỗi mục có nội dung riêng.
            var used = Set(self.shelves.flatMap { $0.songs.map { $0.videoId } })
            for (i, entry) in categoryQueries.enumerated() {
                let ok = (extraSongs[i] ?? []).filter { used.insert($0.videoId).inserted }
                if ok.count >= 3 { shelves.append(Shelf(title: entry.title, songs: Array(ok.prefix(20)))) }
            }
            if self.shelves.isEmpty && shelves.isEmpty {
                self.lastError = errors.first ?? L("Không tải được gợi ý. Kéo xuống để thử lại.")
                completion()
            } else {
                merge(shelves)
            }
        }
    }
}
