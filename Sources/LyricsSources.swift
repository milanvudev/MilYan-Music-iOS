import Foundation

/// HTTP đồng bộ nhỏ cho các nguồn lời (chỉ gọi từ luồng nền).
enum LyricsHTTP {
    static let browserUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Mobile/15E148 Safari/604.1"
    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 9
        c.timeoutIntervalForResource = 14
        c.httpCookieStorage = nil
        return URLSession(configuration: c)
    }()

    static func fetch(_ url: URL, method: String = "GET", headers: [String: String] = [:], body: Data? = nil) -> (data: Data?, status: Int) {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.setValue(browserUA, forHTTPHeaderField: "User-Agent")
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        let sem = DispatchSemaphore(value: 0)
        var out: Data?
        var status = 0
        session.dataTask(with: request) { data, response, _ in
            out = data
            status = (response as? HTTPURLResponse)?.statusCode ?? 0
            sem.signal()
        }.resume()
        sem.wait()
        return (out, status)
    }

    static func json(_ url: URL, method: String = "GET", headers: [String: String] = [:], body: Data? = nil) -> Any? {
        let r = fetch(url, method: method, headers: headers, body: body)
        guard r.status == 200, let data = r.data else { return nil }
        return try? JSONSerialization.jsonObject(with: data, options: [])
    }

    static func text(_ url: URL, headers: [String: String] = [:]) -> String? {
        let r = fetch(url, headers: headers)
        guard r.status == 200, let data = r.data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func url(_ base: String, _ items: [(String, String)]) -> URL? {
        guard var c = URLComponents(string: base) else { return nil }
        c.queryItems = items.map { URLQueryItem(name: $0.0, value: $0.1) }
        // URLComponents không mã hoá dấu "+" trong giá trị; tự mã hoá để không bị đổi thành khoảng trắng.
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return c.url
    }

    static func form(_ items: [(String, String)]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let text = items.map { k, v in
            (k.addingPercentEncoding(withAllowedCharacters: allowed) ?? k) + "=" + (v.addingPercentEncoding(withAllowedCharacters: allowed) ?? v)
        }.joined(separator: "&")
        return Data(text.utf8)
    }

    static func number(_ any: Any?) -> Double {
        if let d = any as? Double { return d }
        if let i = any as? Int { return Double(i) }
        if let s = any as? String, let d = Double(s) { return d }
        return 0
    }

    static func unescape(_ text: String) -> String {
        var t = text
        for (a, b) in [("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&apos;", "'"), ("&#x27;", "'"), ("&#39;", "'"),
                       ("&nbsp;", " "), ("&#10;", "\n"), ("&#13;", "")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        return t
    }
}

/// Đọc TTML kiểu Apple Music (BiniLyrics, Unison): từng dòng `<p begin end>` và từng chữ `<span begin end>`.
final class TTMLParser: NSObject, XMLParserDelegate {
    private(set) var lines: [LyricLine] = []
    private var inP = false
    private var pBegin: Double?
    private var words: [LyricWord] = []
    private var loose = ""
    private var stack: [(skip: Bool, word: Bool)] = []
    private var spanStart = 0.0
    private var spanEnd = 0.0
    private var spanText = ""

    static func parse(_ text: String) -> [LyricLine] {
        let parser = XMLParser(data: Data(text.utf8))
        let delegate = TTMLParser()
        parser.delegate = delegate
        parser.shouldProcessNamespaces = false
        parser.parse()
        return delegate.lines.sorted { $0.time < $1.time }
    }

    static func time(_ raw: String?) -> Double? {
        guard var s = raw?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        if s.hasSuffix("ms"), let v = Double(s.dropLast(2)) { return v / 1000 }
        if s.hasSuffix("s") { s = String(s.dropLast()) }
        let parts = s.split(separator: ":").map(String.init)
        var total = 0.0
        for p in parts {
            guard let v = Double(p) else { return nil }
            total = total * 60 + v
        }
        return total
    }

    private func local(_ name: String) -> String {
        if let i = name.lastIndex(of: ":") { return String(name[name.index(after: i)...]) }
        return name
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let name = local(elementName)
        func attr(_ key: String) -> String? {
            return attributeDict[key] ?? attributeDict.first { local($0.key) == key }?.value
        }
        if name == "p" {
            inP = true
            pBegin = TTMLParser.time(attr("begin"))
            words = []
            loose = ""
            stack = []
        } else if name == "span" && inP {
            let role = attr("role") ?? ""
            let parentSkip = stack.contains { $0.skip }
            let skip = parentSkip || role == "x-bg" || role.hasPrefix("x-translation") || role.hasPrefix("x-roman")
            let hasWordAncestor = stack.contains { $0.word }
            let begin = TTMLParser.time(attr("begin"))
            let isWord = !skip && !hasWordAncestor && begin != nil
            stack.append((skip, isWord))
            if isWord {
                spanStart = begin ?? 0
                spanEnd = TTMLParser.time(attr("end")) ?? (spanStart + 0.3)
                spanText = ""
                if !loose.isEmpty, var last = words.last, loose.rangeOfCharacter(from: .whitespacesAndNewlines) != nil, !last.text.hasSuffix(" ") {
                    last = LyricWord(text: last.text + " ", start: last.start, end: last.end)
                    words[words.count - 1] = last
                }
                loose = ""
            }
        } else if name == "br" && inP && stack.isEmpty {
            loose += " "
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard inP else { return }
        if stack.contains(where: { $0.skip }) { return }
        if stack.contains(where: { $0.word }) { spanText += string } else { loose += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let name = local(elementName)
        if name == "span" && inP, let top = stack.popLast(), top.word {
            if !spanText.isEmpty { words.append(LyricWord(text: spanText, start: spanStart, end: max(spanEnd, spanStart + 0.05))) }
        } else if name == "p" && inP {
            inP = false
            var text: String
            var lineWords: [LyricWord] = []
            if words.isEmpty {
                text = loose.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                text = words.map { $0.text }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
                lineWords = words
                if let last = lineWords.last {
                    lineWords[lineWords.count - 1] = LyricWord(text: last.text.trimmingCharacters(in: .whitespaces), start: last.start, end: last.end)
                }
            }
            guard let t = pBegin ?? words.first?.start, !text.isEmpty else { return }
            var line = LyricLine(time: t, text: text)
            line.words = lineWords
            lines.append(line)
        }
    }
}

extension LyricsService {
    // MARK: - 0. Apple Music (amp-api, ưu tiên chính)

    /// Developer token của music.apple.com — cùng cách AccountSync lấy, cache chung key.
    private static func appleDevToken() -> String? {
        let d = UserDefaults.standard
        if let t = d.string(forKey: "acct.apple.dev"), !t.isEmpty { return t }
        guard let home = Web.string(URL(string: "https://music.apple.com/vn/browse")!) else { return nil }
        guard let regex = try? NSRegularExpression(pattern: "(/assets/[A-Za-z0-9_\\-\\.]+\\.js)", options: []) else { return nil }
        let ns = home.text as NSString
        let paths = regex.matches(in: home.text, options: [], range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range(at: 1)) }
        for path in paths {
            guard let url = URL(string: "https://music.apple.com" + path), let js = Web.string(url) else { continue }
            if let token = Web.firstMatch("(eyJh[A-Za-z0-9_\\-]+\\.[A-Za-z0-9_\\-]+\\.[A-Za-z0-9_\\-]+)", in: js.text) {
                d.set(token, forKey: "acct.apple.dev")
                return token
            }
        }
        return nil
    }

    private static func appleHeaders(_ dev: String) -> [String: String] {
        var h = ["Authorization": "Bearer \(dev)",
                 "Origin": "https://music.apple.com",
                 "Referer": "https://music.apple.com/"]
        if let mut = Keychain.get("apple.mut") { h["media-user-token"] = mut }
        return h
    }

    /// Lời Apple Music: tìm bài trong catalog → lấy TTML (syllable-lyrics có timing từng từ,
    /// fallback lyrics từng dòng). Cần developer token scrape từ music.apple.com, không cần tài khoản.
    func fromAppleMusic(_ song: Song, duration: Double) -> LyricsResult? {
        guard let dev = LyricsService.appleDevToken() else { return nil }
        let title = LyricsService.cleanTitle(song.title)
        let artist = LyricsService.cleanArtist(song.artist)
        let storefront = "vn"
        guard let searchURL = LyricsHTTP.url("https://amp-api.music.apple.com/v1/catalog/\(storefront)/search",
                                             [("term", "\(title) \(artist)"), ("types", "songs"), ("limit", "6")]),
              let json = LyricsHTTP.json(searchURL, headers: LyricsService.appleHeaders(dev)) as? [String: Any],
              let songsObj = (json["results"] as? [String: Any])?["songs"] as? [String: Any],
              let items = songsObj["data"] as? [[String: Any]] else { return nil }
        for item in items {
            guard let songId = item["id"] as? String,
                  let attrs = item["attributes"] as? [String: Any],
                  let name = attrs["name"] as? String, LyricsService.titleLike(name, title) else { continue }
            let ms = LyricsHTTP.number(attrs["durationInMillis"]) / 1000
            if duration > 0 && ms > 0 && abs(ms - duration) > 10 { continue }
            for lrcType in ["syllable-lyrics", "lyrics"] {
                guard let lurl = URL(string: "https://amp-api.music.apple.com/v1/catalog/\(storefront)/songs/\(songId)/\(lrcType)?l=vi&extend=ttmlLocalizations"),
                      let lj = LyricsHTTP.json(lurl, headers: LyricsService.appleHeaders(dev)) as? [String: Any],
                      let data = lj["data"] as? [[String: Any]], let first = data.first,
                      let a = first["attributes"] as? [String: Any] else { continue }
                var ttml = a["ttml"] as? String
                if ttml == nil, let loc = a["ttmlLocalizations"] as? String,
                   let locData = loc.data(using: .utf8),
                   let locObj = try? JSONSerialization.jsonObject(with: locData) as? [String: Any] {
                    ttml = (locObj["vi"] as? String) ?? locObj.values.compactMap { $0 as? String }.first
                }
                guard let xml = ttml, !xml.isEmpty else { continue }
                let lines = TTMLParser.parse(xml)
                if let r = LyricsService.build(lines, source: "Apple Music", duration: duration) { return r }
            }
        }
        return nil
    }

    // MARK: - Tiện ích chung

    fileprivate static func titleLike(_ a: String, _ b: String) -> Bool {
        let x = SongMatcher.normalize(SongMatcher.cleanTitle(a)), y = SongMatcher.normalize(SongMatcher.cleanTitle(b))
        if x.isEmpty || y.isEmpty { return false }
        if x == y || x.contains(y) || y.contains(x) { return true }
        let tx = Set(x.split(separator: " ")), ty = Set(y.split(separator: " "))
        return Double(tx.intersection(ty).count) / Double(max(tx.count, ty.count)) >= 0.6
    }

    fileprivate static func fits(_ lines: [LyricLine], duration: Double) -> Bool {
        guard duration > 0, let last = lines.last else { return true }
        return last.time <= duration + 12
    }

    fileprivate static func dropCredits(_ lines: [LyricLine]) -> [LyricLine] {
        var out = lines
        let credit = "(作词|作詞|作曲|编曲|編曲|制作|製作|词|曲|lyricist|composer|arranger|producer|lyrics by|music by|written by|词：|曲：)"
        var n = 0
        while n < min(out.count, 8), out[n].text.range(of: "^\\s*" + credit + "\\s*[:：]", options: [.regularExpression, .caseInsensitive]) != nil { n += 1 }
        out.removeFirst(n)
        return out
    }

    static func build(_ lines: [LyricLine], plain: String? = nil, source: String, duration: Double) -> LyricsResult? {
        let sorted = lines.sorted { $0.time < $1.time }
        if !sorted.isEmpty && fits(sorted, duration: duration) {
            return LyricsResult(synced: sorted, plain: plain, source: source)
        }
        if let plain = plain, !plain.isEmpty { return LyricsResult(synced: [], plain: plain, source: source) }
        return nil
    }

    // MARK: - 1. Spicy Lyrics (key đóng gói sẵn từ GitHub Secret)

    func fromSpicyLyrics(_ song: Song, duration: Double) -> LyricsResult? {
        // Key đóng gói sẵn bởi build server (GitHub Secret SPICY_LYRICS_KEY); ô nhập tay đã bỏ.
        let key = BundledSecrets.spicyLyricsKey
        guard !key.isEmpty else { return nil }
        let headers = ["Authorization": "Bearer " + key, "Accept": "application/json"]
        let title = LyricsService.cleanTitle(song.title)
        let artist = LyricsService.cleanArtist(song.artist)
        var items = [("title", title), ("artist", artist)]
        if duration > 0 { items.append(("duration", String(format: "%.3f", duration))) }
        guard let searchURL = LyricsHTTP.url("https://api.spicylyrics.org/v1/tracks/search", items),
              let found = LyricsHTTP.json(searchURL, headers: headers) as? [String: Any] else { return nil }
        let body = (found["Body"] as? [String: Any]) ?? found
        guard let results = body["results"] as? [[String: Any]] else { return nil }
        let pick = results.first { ($0["tier"] as? String) == "exact" } ?? results.first { ($0["tier"] as? String) == "likely" }
        guard let id = pick?["id"] as? String, let url = URL(string: "https://api.spicylyrics.org/v1/lyrics/" + id),
              let json = LyricsHTTP.json(url, headers: headers) as? [String: Any] else { return nil }
        let data = (json["Body"] as? [String: Any]) ?? json
        let type = (data["Type"] as? String) ?? ""
        var credit = "Spicy Lyrics"
        if let a = data["UploadAttribution"] as? [String: Any], let who = (a["Maker"] ?? a["Uploader"]) as? String, !who.isEmpty {
            credit += " · " + who
        }
        let content = (data["Content"] as? [[String: Any]]) ?? (data["Lines"] as? [[String: Any]]) ?? []
        var lines: [LyricLine] = []
        var plainLines: [String] = []
        for item in content {
            if let lead = item["Lead"] as? [String: Any], let syl = lead["Syllables"] as? [[String: Any]] {
                var words: [LyricWord] = []
                for s in syl {
                    guard let t = s["Text"] as? String else { continue }
                    let st = LyricsHTTP.number(s["StartTime"]), en = LyricsHTTP.number(s["EndTime"])
                    let part = (s["IsPartOfWord"] as? Bool) ?? false
                    words.append(LyricWord(text: part ? t : t + " ", start: st, end: max(en, st + 0.05)))
                }
                guard let first = words.first else { continue }
                let text = words.map { $0.text }.joined().trimmingCharacters(in: .whitespaces)
                var line = LyricLine(time: first.start, text: text)
                var w = words
                if let last = w.last { w[w.count - 1] = LyricWord(text: last.text.trimmingCharacters(in: .whitespaces), start: last.start, end: last.end) }
                line.words = w
                lines.append(line)
            } else if let text = item["Text"] as? String {
                if type == "Static" || item["StartTime"] == nil {
                    plainLines.append(text)
                } else {
                    lines.append(LyricLine(time: LyricsHTTP.number(item["StartTime"]), text: text))
                }
            }
        }
        let plain = plainLines.isEmpty ? nil : plainLines.joined(separator: "\n")
        return LyricsService.build(lines, plain: plain, source: credit, duration: duration)
    }

    private static let isrcLock = NSLock()
    private static var isrcCache: [String: String] = [:]

    /// Tìm mã ISRC của bài qua Deezer (khớp độ dài trong 6 giây).
    static func isrc(for song: Song, duration: Double) -> String? {
        isrcLock.lock(); let hit = isrcCache[song.videoId]; isrcLock.unlock()
        if let hit = hit { return hit.isEmpty ? nil : hit }
        let title = cleanTitle(song.title), artist = cleanArtist(song.artist)
        var found: String?
        if let url = LyricsHTTP.url("https://api.deezer.com/search", [("q", "track:\"\(title)\" artist:\"\(artist)\""), ("limit", "6")]),
           let json = LyricsHTTP.json(url) as? [String: Any], let list = json["data"] as? [[String: Any]] {
            // Pass 1: khớp độ dài chặt (±6s). Pass 2 (khi pass 1 trượt): chỉ cần khớp
            // tên + nghệ sĩ — video YouTube hay dài/ngắn hơn bản studio >6s nên lọc
            // duration quá chặt sẽ làm mất ISRC → Music Haptics không match được.
            for strict in [true, false] {
                for item in list {
                    if strict {
                        let d = LyricsHTTP.number(item["duration"])
                        if duration > 0 && d > 0 && abs(d - duration) > 6 { continue }
                    }
                    guard let name = item["title"] as? String, titleLike(name, title), let id = item["id"] as? Int else { continue }
                    if let code = item["isrc"] as? String, !code.isEmpty {
                        found = code
                        break
                    }
                    guard let u2 = URL(string: "https://api.deezer.com/track/\(id)"),
                          let detail = LyricsHTTP.json(u2) as? [String: Any],
                          let code = detail["isrc"] as? String, !code.isEmpty else { continue }
                    found = code
                    break
                }
                if found != nil { break }
            }
        }
        isrcLock.lock(); isrcCache[song.videoId] = found ?? ""; isrcLock.unlock()
        return found
    }

    // MARK: - 3. Musixmatch (token ẩn danh của app Android)

    private static let mxmLock = NSLock()

    private func musixmatchToken(forceNew: Bool = false) -> String? {
        LyricsService.mxmLock.lock(); defer { LyricsService.mxmLock.unlock() }
        let d = UserDefaults.standard
        if !forceNew, let t = d.string(forKey: "mxm.token"), Date().timeIntervalSince1970 - d.double(forKey: "mxm.time") < 3600 { return t }
        let guid = d.string(forKey: "mxm.guid") ?? UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        d.set(guid, forKey: "mxm.guid")
        for (host, app) in [("apic.musixmatch.com", "android-player-v1.0"), ("apic-appmobile.musixmatch.com", "mac-ios-v2.0")] {
            guard let url = LyricsHTTP.url("https://\(host)/ws/1.1/token.get",
                                           [("app_id", app), ("guid", guid), ("format", "json"), ("t", String(Int(Date().timeIntervalSince1970 * 1000)))]),
                  let json = LyricsHTTP.json(url, headers: ["Accept-Language": "en"]) as? [String: Any],
                  let body = (json["message"] as? [String: Any])?["body"] as? [String: Any],
                  let token = body["user_token"] as? String, token.count > 8,
                  Set(token).count > 3 else { continue }
            d.set(token, forKey: "mxm.token")
            d.set(host, forKey: "mxm.host")
            d.set(app, forKey: "mxm.app")
            d.set(Date().timeIntervalSince1970, forKey: "mxm.time")
            return token
        }
        return nil
    }

    func fromMusixmatch(_ song: Song, duration: Double) -> LyricsResult? {
        let title = LyricsService.cleanTitle(song.title), artist = LyricsService.cleanArtist(song.artist)
        for attempt in 0..<2 {
            guard let token = musixmatchToken(forceNew: attempt == 1) else { return nil }
            let d = UserDefaults.standard
            let host = d.string(forKey: "mxm.host") ?? "apic.musixmatch.com"
            let app = d.string(forKey: "mxm.app") ?? "android-player-v1.0"
            var items: [(String, String)] = [("format", "json"), ("namespace", "lyrics_richsynched"), ("subtitle_format", "lrc"),
                                             ("optional_calls", "track.richsync"), ("app_id", app), ("usertoken", token),
                                             ("q_track", title), ("q_artist", artist)]
            if duration > 0 { items.append(("q_duration", String(Int(duration.rounded())))); items.append(("f_subtitle_length", String(Int(duration.rounded())))) }
            guard let url = LyricsHTTP.url("https://\(host)/ws/1.1/macro.subtitles.get", items),
                  let json = LyricsHTTP.json(url, headers: ["Accept-Language": "en"]) as? [String: Any],
                  let message = json["message"] as? [String: Any] else { continue }
            if let header = message["header"] as? [String: Any], (header["status_code"] as? Int) == 401 { continue }
            guard let body = message["body"] as? [String: Any], let calls = body["macro_calls"] as? [String: Any] else { continue }
            func inner(_ key: String) -> [String: Any]? {
                return (((calls[key] as? [String: Any])?["message"] as? [String: Any])?["body"]) as? [String: Any]
            }
            // Chống kết quả giả (token hỏng thường trả cùng một bài bất kể truy vấn).
            if let track = inner("matcher.track.get")?["track"] as? [String: Any], let name = track["track_name"] as? String,
               !LyricsService.titleLike(name, title) { return nil }
            if let rich = inner("track.richsync.get")?["richsync"] as? [String: Any], let text = rich["richsync_body"] as? String,
               let data = text.data(using: .utf8), let arr = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [[String: Any]] {
                var lines: [LyricLine] = []
                for entry in arr {
                    let ts = LyricsHTTP.number(entry["ts"]), te = LyricsHTTP.number(entry["te"])
                    guard let chunks = entry["l"] as? [[String: Any]], !chunks.isEmpty else { continue }
                    var words: [LyricWord] = []
                    for (i, c) in chunks.enumerated() {
                        guard let t = c["c"] as? String else { continue }
                        let start = ts + LyricsHTTP.number(c["o"])
                        var end = te
                        if i + 1 < chunks.count { end = ts + LyricsHTTP.number(chunks[i + 1]["o"]) }
                        words.append(LyricWord(text: t, start: start, end: max(end, start + 0.05)))
                    }
                    // Các mảnh là khoảng trắng riêng: ghép thành từ có dấu cách cuối.
                    var merged: [LyricWord] = []
                    for w in words {
                        if w.text.trimmingCharacters(in: .whitespaces).isEmpty, let last = merged.last {
                            merged[merged.count - 1] = LyricWord(text: last.text + " ", start: last.start, end: last.end)
                        } else {
                            merged.append(w)
                        }
                    }
                    let text = merged.map { $0.text }.joined().trimmingCharacters(in: .whitespaces)
                    if text.isEmpty { continue }
                    var line = LyricLine(time: ts, text: text)
                    line.words = merged
                    lines.append(line)
                }
                if let r = LyricsService.build(lines, source: "Musixmatch", duration: duration) { return r }
            }
            if let list = inner("track.subtitles.get")?["subtitle_list"] as? [[String: Any]],
               let sub = list.first?["subtitle"] as? [String: Any], let lrc = sub["subtitle_body"] as? String {
                var lines = LyricsService.parseLRC(lrc)
                if lines.isEmpty, let data = lrc.data(using: .utf8), let arr = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [[String: Any]] {
                    for e in arr {
                        if let t = e["text"] as? String, let tm = (e["time"] as? [String: Any]).map({ LyricsHTTP.number($0["total"]) }) {
                            lines.append(LyricLine(time: tm, text: t))
                        }
                    }
                }
                if let r = LyricsService.build(lines, source: "Musixmatch", duration: duration) { return r }
            }
            if let plain = (inner("track.lyrics.get")?["lyrics"] as? [String: Any])?["lyrics_body"] as? String, !plain.isEmpty {
                let cleaned = plain.components(separatedBy: "\n").filter { !$0.contains("NOT FOR COMMERCIAL USE") && !$0.hasPrefix("******") }.joined(separator: "\n")
                return LyricsResult(synced: [], plain: cleaned.trimmingCharacters(in: .whitespacesAndNewlines), source: "Musixmatch")
            }
            return nil
        }
        return nil
    }

    // MARK: - 4. Unison (Better Lyrics)

    func fromUnison(_ song: Song, duration: Double) -> LyricsResult? {
        let title = LyricsService.cleanTitle(song.title), artist = LyricsService.cleanArtist(song.artist)
        var attempts: [[(String, String)]] = [[("v", song.videoId)]]
        var byName: [(String, String)] = [("song", title), ("artist", artist)]
        if duration > 0 { byName.append(("duration", String(Int(duration.rounded())))) }
        attempts.append(byName)
        for base in ["https://unison.boidu.dev", "https://unison.betterlyrics.org"] {
            for items in attempts {
                guard let url = LyricsHTTP.url(base + "/lyrics", items),
                      let json = LyricsHTTP.json(url) as? [String: Any], (json["success"] as? Bool) != false,
                      let data = json["data"] as? [String: Any], let text = data["lyrics"] as? String, !text.isEmpty else { continue }
                let format = (data["format"] as? String) ?? ""
                if format == "ttml" || text.contains("<tt") {
                    if let r = LyricsService.build(TTMLParser.parse(text), source: "Unison", duration: duration) { return r }
                } else if format == "lrc" || text.contains("[0") {
                    if let r = LyricsService.build(LyricsService.parseLRC(text), plain: nil, source: "Unison", duration: duration) { return r }
                } else {
                    return LyricsResult(synced: [], plain: text, source: "Unison")
                }
            }
        }
        return nil
    }

    // MARK: - 5. NetEase

    func fromNetEase(_ song: Song, duration: Double) -> LyricsResult? {
        let title = LyricsService.cleanTitle(song.title), artist = LyricsService.cleanArtist(song.artist)
        let headers = ["Referer": "https://music.163.com/", "Cookie": "appver=2.0.2; os=pc", "Content-Type": "application/x-www-form-urlencoded"]
        guard let search = URL(string: "https://music.163.com/api/search/get/"),
              let json = LyricsHTTP.json(search, method: "POST", headers: headers,
                                          body: LyricsHTTP.form([("s", title + " " + artist), ("type", "1"), ("limit", "8"), ("offset", "0")])) as? [String: Any],
              let songs = (json["result"] as? [String: Any])?["songs"] as? [[String: Any]] else { return nil }
        for item in songs {
            guard let id = item["id"] as? Int, let name = item["name"] as? String, LyricsService.titleLike(name, title) else { continue }
            let ms = LyricsHTTP.number(item["duration"])
            if duration > 0 && ms > 0 && abs(ms / 1000 - duration) > 10 { continue }
            guard let url = LyricsHTTP.url("https://music.163.com/api/song/lyric", [("id", String(id)), ("lv", "-1"), ("kv", "-1"), ("tv", "-1")]),
                  let lyric = LyricsHTTP.json(url, headers: headers) as? [String: Any],
                  let lrc = (lyric["lrc"] as? [String: Any])?["lyric"] as? String, !lrc.isEmpty else { continue }
            let lines = LyricsService.dropCredits(LyricsService.parseLRC(lrc))
            if let r = LyricsService.build(lines, source: "NetEase", duration: duration) { return r }
        }
        return nil
    }

    // MARK: - 7. QQ Music

    func fromQQMusic(_ song: Song, duration: Double) -> LyricsResult? {
        let title = LyricsService.cleanTitle(song.title), artist = LyricsService.cleanArtist(song.artist)
        let headers = ["Referer": "https://y.qq.com/portal/player.html", "Origin": "https://y.qq.com"]
        var candidates: [(mid: String, sid: String?, name: String, seconds: Double)] = []
        // QRC (word-level) cần id số của bài; lấy từ các field id/songid/num tuỳ API trả.
        func numericId(_ s: [String: Any]) -> String? {
            for key in ["id", "songid", "songnum", "num"] {
                if let v = s[key] as? String, !v.isEmpty, v.allSatisfy({ $0.isNumber }) { return v }
                if let v = s[key] as? Int, v > 0 { return String(v) }
                if let v = s[key] as? Double, v > 0, v == v.rounded() { return String(Int(v)) }
            }
            return nil
        }
        let payload: [String: Any] = ["search": ["method": "DoSearchForQQMusicDesktop", "module": "music.search.SearchCgiService",
                                                 "param": ["num_per_page": 8, "page_num": 1, "query": title + " " + artist, "search_type": 0]]]
        if let data = try? JSONSerialization.data(withJSONObject: payload, options: []), let text = String(data: data, encoding: .utf8),
           let url = LyricsHTTP.url("https://u.y.qq.com/cgi-bin/musicu.fcg", [("data", text)]),
           let json = LyricsHTTP.json(url, headers: headers) as? [String: Any],
           let list = ((((json["search"] as? [String: Any])?["data"] as? [String: Any])?["body"] as? [String: Any])?["song"] as? [String: Any])?["list"] as? [[String: Any]] {
            for s in list {
                if let mid = s["mid"] as? String, let name = s["name"] as? String {
                    candidates.append((mid, numericId(s), name, LyricsHTTP.number(s["interval"])))
                }
            }
        }
        if candidates.isEmpty,
           let url = LyricsHTTP.url("https://c.y.qq.com/soso/fcgi-bin/client_search_cp",
                                    [("format", "json"), ("platform", "h5"), ("w", title + " " + artist), ("t", "0"), ("n", "8"), ("p", "1"), ("remoteplace", "txt.mqq.all")]),
           let json = LyricsHTTP.json(url, headers: headers) as? [String: Any],
           let list = ((json["data"] as? [String: Any])?["song"] as? [String: Any])?["list"] as? [[String: Any]] {
            for s in list {
                if let mid = s["songmid"] as? String, let name = s["songname"] as? String {
                    candidates.append((mid, numericId(s), name, LyricsHTTP.number(s["interval"])))
                }
            }
        }
        for c in candidates where LyricsService.titleLike(c.name, title) {
            if duration > 0 && c.seconds > 0 && abs(c.seconds - duration) > 10 { continue }
            // QRC word-level trước (endpoint lyric_download.fcg, body lrctype=4).
            if let sid = c.sid,
               let qrc = fetchQQQRC(songId: sid, headers: headers),
               let r = LyricsService.build(qrc, source: "QQ Music", duration: duration) { return r }
            guard let url = LyricsHTTP.url("https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg",
                                           [("songmid", c.mid), ("format", "json"), ("nobase64", "1"), ("g_tk", "5381")]),
                  let r = Optional(LyricsHTTP.fetch(url, headers: headers)), r.status == 200, var text = r.data.flatMap({ String(data: $0, encoding: .utf8) }),
                  let s = text.firstIndex(of: "{"), let e = text.lastIndex(of: "}") else { continue }
            text = String(text[s...e])
            guard let obj = (try? JSONSerialization.jsonObject(with: Data(text.utf8), options: [])) as? [String: Any],
                  var lrc = obj["lyric"] as? String, !lrc.isEmpty else { continue }
            if !lrc.contains("["), let raw = Data(base64Encoded: lrc), let decoded = String(data: raw, encoding: .utf8) { lrc = decoded }
            lrc = LyricsHTTP.unescape(lrc)
            let lines = LyricsService.dropCredits(LyricsService.parseLRC(lrc))
            if let result = LyricsService.build(lines, source: "QQ Music", duration: duration) { return result }
        }
        return nil
    }

    /// QQ QRC word-level: POST lyric_download.fcg (lrctype=4) → <content>hex</content>
    /// → giải mã DES biến thể + zlib → parse dạng [ms,dur]. nil khi bài VIP/không có.
    private func fetchQQQRC(songId: String, headers: [String: String]) -> [LyricLine]? {
        guard let url = URL(string: "https://c.y.qq.com/qqmusic/fcgi-bin/lyric_download.fcg") else { return nil }
        let body = LyricsHTTP.form([("version", "15"), ("miniversion", "82"), ("lrctype", "4"), ("musicid", songId)])
        let r = LyricsHTTP.fetch(url, method: "POST", headers: headers, body: body)
        guard r.status == 200, let data = r.data, var text = String(data: data, encoding: .utf8) else { return nil }
        text = text.replacingOccurrences(of: "<!--", with: "").replacingOccurrences(of: "-->", with: "")
        guard let s = text.range(of: "<content>"),
              let e = text.range(of: "</content>", range: s.upperBound..<text.endIndex) else { return nil }
        let hex = String(text[s.upperBound..<e.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let decrypted = LyricWordFormats.decryptQRC(hex) else { return nil }
        return LyricWordFormats.parse(decrypted)
    }

    // MARK: - Lyrics+ (aggregator word-level: lyricsplus.binimum.org + mirror)

    /// GET /v2/lyrics/get?title&artist&duration&isrc&source=… → data.lyrics[] có
    /// syllables[] timing từng từ (ms tuyệt đối). Nguồn tổng hợp apple/qq/musixmatch-word.
    func fromLyricsPlus(_ song: Song, duration: Double) -> LyricsResult? {
        let title = LyricsService.cleanTitle(song.title), artist = LyricsService.cleanArtist(song.artist)
        guard !title.isEmpty else { return nil }
        var items: [(String, String)] = [
            ("title", title), ("artist", artist),
            ("source", "lyricsplus,apple,qq,musixmatch,musixmatch-word")
        ]
        if duration > 0 { items.append(("duration", String(format: "%.0f", duration))) }
        if let isrc = LyricsService.isrc(for: song, duration: duration), !isrc.isEmpty {
            items.append(("isrc", isrc))
        }
        for base in ["https://lyricsplus.binimum.org", "https://lyricsplus.prjktla.my.id", "https://lyricsplus.prjktla.workers.dev"] {
            guard let url = LyricsHTTP.url(base + "/v2/lyrics/get", items),
                  let json = LyricsHTTP.json(url) as? [String: Any] else { continue }
            let payload = (json["data"] as? [String: Any]) ?? json
            guard let arr = payload["lyrics"] as? [[String: Any]], !arr.isEmpty else { continue }
            var lines: [LyricLine] = []
            for item in arr {
                let text = (item["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                let lineMs = LyricsHTTP.number(item["time"])
                var words: [LyricWord] = []
                let syl = (item["syllabus"] as? [[String: Any]]) ?? (item["words"] as? [[String: Any]]) ?? []
                for s in syl {
                    guard let st = s["text"] as? String, !st.isEmpty else { continue }
                    // syllable.time đôi khi thiếu → mặc định mốc đầu dòng như parseKpoe gốc.
                    let ws = (s["time"] != nil ? LyricsHTTP.number(s["time"]) : lineMs) / 1000
                    let we = ws + LyricsHTTP.number(s["duration"]) / 1000
                    words.append(LyricWord(text: st, start: ws, end: max(we, ws + 0.05)))
                }
                lines.append(LyricLine(time: lineMs / 1000, text: text, words: words))
            }
            let src = ((payload["metadata"] as? [String: Any])?["source"] as? String) ?? "Lyrics+"
            if let r = LyricsService.build(lines, source: src, duration: duration) { return r }
        }
        return nil
    }

    // MARK: - 9. Genius (lời thường, không đồng bộ)

    func fromGenius(_ song: Song, duration: Double) -> LyricsResult? {
        let title = LyricsService.cleanTitle(song.title), artist = LyricsService.cleanArtist(song.artist)
        guard let search = LyricsHTTP.url("https://genius.com/api/search", [("q", title + " " + artist)]),
              let json = LyricsHTTP.json(search, headers: ["Accept": "application/json"]) as? [String: Any] else { return nil }
        var hits = ((json["response"] as? [String: Any])?["hits"] as? [[String: Any]]) ?? []
        if hits.isEmpty, let sections = (json["response"] as? [String: Any])?["sections"] as? [[String: Any]] {
            hits = sections.flatMap { ($0["hits"] as? [[String: Any]]) ?? [] }
        }
        let wantedArtist = SongMatcher.normalize(artist)
        for hit in hits {
            guard (hit["type"] as? String) == "song", let result = hit["result"] as? [String: Any],
                  let name = result["title"] as? String, let link = result["url"] as? String,
                  LyricsService.titleLike(name, title), !link.lowercased().contains("translation"), !link.lowercased().contains("romanized"),
                  let url = URL(string: link) else { continue }
            let by = SongMatcher.normalize(((result["primary_artist"] as? [String: Any])?["name"] as? String) ?? "")
            if !wantedArtist.isEmpty, !by.isEmpty, !by.contains(wantedArtist), !wantedArtist.contains(by),
               Set(wantedArtist.split(separator: " ")).intersection(Set(by.split(separator: " "))).isEmpty { continue }
            guard let html = LyricsHTTP.text(url, headers: ["Accept": "text/html"]),
                  let plain = LyricsService.geniusLyrics(fromHTML: html) else { continue }
            return LyricsResult(synced: [], plain: plain, source: "Genius")
        }
        return nil
    }

    private static func geniusLyrics(fromHTML html: String) -> String? {
        let ns = html as NSString
        guard let marker = try? NSRegularExpression(pattern: "<div[^>]*data-lyrics-container=\"true\"[^>]*>", options: []) else { return nil }
        var parts: [String] = []
        for m in marker.matches(in: html, options: [], range: NSRange(location: 0, length: ns.length)) {
            var depth = 1
            var cursor = m.range.location + m.range.length
            let start = cursor
            guard let tag = try? NSRegularExpression(pattern: "<(/?)div\\b[^>]*>", options: []) else { return nil }
            let rest = NSRange(location: cursor, length: ns.length - cursor)
            var end = ns.length
            for t in tag.matches(in: html, options: [], range: rest) {
                depth += ns.substring(with: t.range(at: 1)).isEmpty ? 1 : -1
                if depth == 0 { end = t.range.location; break }
                cursor = t.range.location + t.range.length
            }
            var chunk = ns.substring(with: NSRange(location: start, length: max(0, end - start)))
            chunk = chunk.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
            chunk = chunk.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            parts.append(LyricsHTTP.unescape(chunk))
        }
        let text = parts.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}

/// Parser tối giản cho Lyricsfile (.lyricsfile.yaml, github.com/tranxuanthang/lyricsfile)
/// — chỉ đọc cấu trúc `lines:` / `plain:` mà LRCLIB trả về, không phải YAML parser đầy đủ.
enum LyricsFileParser {
    static func parse(_ yaml: String) -> (lines: [LyricLine], plain: String?) {
        let raw = yaml.components(separatedBy: .newlines)
        var lines: [LyricLine] = []
        var plain: String?
        var i = 0
        while i < raw.count {
            if isKey(raw[i], "lines") {
                i = parseLines(raw, from: i + 1, into: &lines)
            } else if isKey(raw[i], "plain") {
                let r = parsePlain(raw, from: i)
                plain = r.text
                i = r.next
            } else {
                i += 1
            }
        }
        return (lines.sorted { $0.time < $1.time }, plain)
    }

    private static func indent(_ s: String) -> Int {
        var n = 0
        for c in s { if c == " " { n += 1 } else { break } }
        return n
    }
    private static func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespaces) }
    private static func isKey(_ s: String, _ key: String) -> Bool {
        indent(s) == 0 && s.hasPrefix(key + ":")
    }
    private static func isDash(_ s: String) -> Bool {
        let t = trimmed(s)
        return t.hasPrefix("- ") || t == "-"
    }
    private static func unquote(_ v: String) -> String {
        var s = v.trimmingCharacters(in: .whitespaces)
        if s.count >= 2, s.hasPrefix("'"), s.hasSuffix("'") {
            s = String(s.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
        } else if s.count >= 2, s.hasPrefix("\""), s.hasSuffix("\"") {
            s = String(s.dropFirst().dropLast())
        }
        return s
    }
    /// Tách "key: value" đầu tiên; value được phép chứa ":".
    private static func field(_ s: String) -> (key: String, value: String)? {
        guard let c = s.firstIndex(of: ":") else { return nil }
        let key = trimmed(String(s[..<c]))
        guard !key.isEmpty, key.allSatisfy({ $0.isLetter || $0 == "_" || $0.isNumber }) else { return nil }
        return (key, unquote(String(s[s.index(after: c)...])))
    }

    private static func parseLines(_ raw: [String], from start: Int, into lines: inout [LyricLine]) -> Int {
        var out: [LyricLine] = []
        var i = start
        var base = -1
        var lineText = ""
        var lineTime = 0.0
        var lineEnd = 0.0
        var started = false
        var words: [LyricWord] = []
        var wText = ""
        var wStart = 0.0
        var wEnd = 0.0
        var hasWord = false
        var inWords = false

        func flushWord() {
            guard hasWord else { return }
            words.append(LyricWord(text: wText, start: wStart, end: wEnd))
            hasWord = false
            wText = ""; wStart = 0; wEnd = 0
        }
        func flushLine() {
            flushWord()
            defer {
                started = false
                words = []
                lineText = ""; lineTime = 0; lineEnd = 0
                inWords = false
            }
            guard started, !lineText.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            var l = LyricLine(time: lineTime, text: lineText)
            let joined = words.map { $0.text }.joined().trimmingCharacters(in: .whitespaces)
            if !words.isEmpty, !joined.isEmpty, joined == lineText.trimmingCharacters(in: .whitespaces) {
                // Từ thiếu end_ms lấy mốc bắt đầu của từ kế, từ cuối lấy cuối dòng.
                l.words = words.enumerated().map { idx, w in
                    guard w.end <= w.start else { return w }
                    let next = idx + 1 < words.count ? words[idx + 1].start : lineEnd
                    return LyricWord(text: w.text, start: w.start,
                                     end: max(next > w.start ? next : w.start + 0.05, w.start + 0.05))
                }
            }
            out.append(l)
        }
        func apply(_ key: String, _ value: String) {
            switch key {
            case "text":
                if inWords { wText = value } else { lineText = value }
            case "start_ms":
                let ms = LyricsHTTP.number(value) / 1000
                if inWords { wStart = ms } else { lineTime = ms }
            case "end_ms":
                let ms = LyricsHTTP.number(value) / 1000
                if inWords { wEnd = ms } else { lineEnd = ms }
            case "words":
                inWords = true
            default:
                break
            }
        }

        while i < raw.count {
            let l = raw[i]
            // Kết thúc section khi gặp key top-level khác (plain:, metadata:...).
            if indent(l) == 0 && !isDash(l) && l.contains(":") { break }
            if isDash(l) {
                let ind = indent(l)
                if base == -1 { base = ind }
                let content = trimmed(String(String(l.dropFirst(ind)).dropFirst(1)))
                if ind == base {
                    flushLine()
                    started = true
                    lineText = ""; lineTime = 0; lineEnd = 0
                    if let f = field(content) { apply(f.key, f.value) }
                } else if inWords {
                    // Dash sâu hơn = một phần tử trong `words:`.
                    flushWord()
                    hasWord = true
                    if let f = field(content) { apply(f.key, f.value) }
                }
            } else if !trimmed(l).isEmpty, let f = field(l), started {
                apply(f.key, f.value)
            }
            i += 1
        }
        flushLine()
        lines.append(contentsOf: out)
        return i
    }

    private static func parsePlain(_ raw: [String], from i: Int) -> (text: String?, next: Int) {
        let rest = trimmed(String(raw[i].dropFirst(6))) // bỏ "plain:"
        var j = i + 1
        var body: String?
        if rest == "|" || rest == "|-" || rest == "|+" || rest == ">" || rest == ">-" || rest == ">+" || rest.isEmpty {
            var buf: [String] = []
            while j < raw.count {
                let s = raw[j]
                if indent(s) == 0 && !trimmed(s).isEmpty { break }
                buf.append(s)
                j += 1
            }
            let nonEmpty = buf.filter { !trimmed($0).isEmpty }
            let minInd = nonEmpty.map { indent($0) }.min() ?? 0
            let joined = buf.map { String($0.dropFirst(min(minInd, $0.count))) }
            let sep = rest.hasPrefix(">") ? " " : "\n"
            body = joined.joined(separator: sep)
        } else {
            body = unquote(rest)
        }
        if let b = body {
            let t = b.trimmingCharacters(in: .whitespacesAndNewlines)
            return (t.isEmpty ? nil : t, j)
        }
        return (nil, j)
    }
}
