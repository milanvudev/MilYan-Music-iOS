import Foundation
import CommonCrypto

/// Một "client" giả danh app YouTube để xin link phát nhạc trực tiếp.
/// Thông số lấy từ providers/innertube của Mochy Music (GPL-3.0) và được viết lại bằng Swift.
struct PlayerClient {
    let name: String
    let clientId: String
    let version: String
    let userAgent: String
    let origin: String
    let osName: String?
    let osVersion: String?
    let deviceMake: String?
    let deviceModel: String?
    let androidSdkVersion: String?
    var clientScreen: String? = nil
    var platform: String? = nil
    var apiFormat: String = "1"
    var ownVisitor: Bool = false
    var hl: String = "en"
    var gl: String = "US"
    /// true = xin visitor id MỚI mỗi request player, không cache — cách
    /// PipePipe/BravePipe giữ client VISIONOS "sạch" trước bot-check.
    var freshVisitor: Bool = false

    var contextClient: [String: Any] {
        var c: [String: Any] = [
            "clientName": name,
            "clientVersion": version,
            "hl": hl,
            "gl": gl
        ]
        if let v = osName { c["osName"] = v }
        if let v = osVersion { c["osVersion"] = v }
        if let v = deviceMake { c["deviceMake"] = v }
        if let v = deviceModel { c["deviceModel"] = v }
        if let v = androidSdkVersion { c["androidSdkVersion"] = v }
        if let v = clientScreen { c["clientScreen"] = v; c["utcOffsetMinutes"] = 0 }
        if let v = platform { c["platform"] = v }
        return c
    }

    static let androidVR161 = PlayerClient(
        name: "ANDROID_VR", clientId: "28", version: "1.61.48",
        userAgent: "com.google.android.apps.youtube.vr.oculus/1.61.48 (Linux; U; Android 12; en_US; Quest 3; Build/SQ3A.220605.009.A1; Cronet/132.0.6808.3)",
        origin: "https://music.youtube.com",
        osName: "Android", osVersion: "12", deviceMake: "Oculus", deviceModel: "Quest 3", androidSdkVersion: "32",
        ownVisitor: true)

    static let androidVR143 = PlayerClient(
        name: "ANDROID_VR", clientId: "28", version: "1.43.32",
        userAgent: "com.google.android.apps.youtube.vr.oculus/1.43.32 (Linux; U; Android 12; en_US; Quest 3; Build/SQ3A.220605.009.A1; Cronet/107.0.5284.2)",
        origin: "https://music.youtube.com",
        osName: "Android", osVersion: "12", deviceMake: "Oculus", deviceModel: "Quest 3", androidSdkVersion: "32",
        ownVisitor: true)

    /// Client "VISIONOS": từ giữa tháng 8/2026 YouTube chỉ còn cho ANDROID_VR tải khoảng 1 MB đầu (bắt buộc token),
    /// nên nhạc dừng ở khoảng 59 giây. VISIONOS vẫn trả link âm thanh AAC đầy đủ, không cần token.
    /// Shape BravePipeExtractor (SimpMusic port): v1.04, RealityDevice17,1, visionOS 26.6, hl en-GB.
    /// Link trả về trực tiếp, KHÔNG signatureCipher, KHÔNG tham số n — khỏi giải mã.
    static func visionOS(origin: String) -> PlayerClient {
        PlayerClient(
            name: "VISIONOS", clientId: "101", version: "1.04",
            userAgent: "com.google.visionos.youtube/1.04(RealityDevice17,1; U; CPU visionOS 26_6_0 like Mac OS X; GB)",
            origin: origin,
            osName: "visionOS", osVersion: "26.6.0.23O770", deviceMake: "Apple", deviceModel: "RealityDevice17,1", androidSdkVersion: nil,
            clientScreen: "WATCH", platform: "MOBILE", apiFormat: "2", ownVisitor: true,
            hl: "en-GB", gl: "GB", freshVisitor: true)
    }

    /// Shape VISIONOS thứ hai (PipePipeExtractor 78e6f0d162): v1.02,
    /// RealityDevice14,1, visionOS 25.6 — đa dạng hoá request để né flag
    /// theo từng cặp client+IP, giống tier dự phòng của SimpMusic.
    static func visionOSPipePipe(origin: String) -> PlayerClient {
        PlayerClient(
            name: "VISIONOS", clientId: "101", version: "1.02",
            userAgent: "com.google.visionos.youtube/1.02(RealityDevice14,1; U; CPU visionOS 25_6_0 like Mac OS X; )",
            origin: origin,
            osName: "visionOS", osVersion: "25.6.0.23O471", deviceMake: "Apple", deviceModel: "RealityDevice14,1", androidSdkVersion: nil,
            clientScreen: "WATCH", platform: "MOBILE", apiFormat: "2", ownVisitor: true,
            hl: "en", gl: "GB", freshVisitor: true)
    }

    static let ios = PlayerClient(
        name: "IOS", clientId: "5", version: "21.03.1",
        userAgent: "com.google.ios.youtube/21.03.1 (iPhone16,2; U; CPU iOS 18_2 like Mac OS X;)",
        origin: "https://music.youtube.com",
        osName: "iPhone", osVersion: "18.2.22C152", deviceMake: "Apple", deviceModel: "iPhone16,2", androidSdkVersion: nil,
        ownVisitor: true)

    /// App YouTube Music Android chính chủ (clientId 21) — client "sạch",
    /// ít bị YouTube flag bot-check hơn các client VR/web.
    static let androidMusic = PlayerClient(
        name: "ANDROID_MUSIC", clientId: "21", version: "7.14.52",
        userAgent: "com.google.android.apps.youtube.music/7.14.52 (Linux; U; Android 11) gzip",
        origin: "https://music.youtube.com",
        osName: "Android", osVersion: "11", deviceMake: nil, deviceModel: nil, androidSdkVersion: "30",
        ownVisitor: true)

    /// App YouTube Android chính chủ (clientId 3): thường ít bị chặn bot-check hơn các client VR,
    /// trả link trực tiếp không cần chữ ký — phương án cuối khi IP bị YouTube nghi ngờ.
    static let android = PlayerClient(
        name: "ANDROID", clientId: "3", version: "20.10.38",
        userAgent: "com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip",
        origin: "https://music.youtube.com",
        osName: "Android", osVersion: "11", deviceMake: nil, deviceModel: nil, androidSdkVersion: "30",
        ownVisitor: true)

    /// Client web YouTube Music chính chủ (clientId 67) — giống nguồn YT Music của
    /// Music Assistant: cần poToken (Proof-of-Origin) từ server riêng, chỉ thử khi
    /// user đã cấu hình PoToken server trong Cài đặt. ownVisitor để visitorData
    /// gắn đúng content binding của token.
    static let webMusic = PlayerClient(
        name: "WEB_REMIX", clientId: "67", version: "1.20261213.16.00",
        userAgent: "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0",
        origin: "https://music.youtube.com",
        osName: nil, osVersion: nil, deviceMake: nil, deviceModel: nil, androidSdkVersion: nil,
        ownVisitor: true)
}

/// Gọi API nội bộ của YouTube Music: tìm bài hát và lấy link âm thanh.
final class InnerTube {
    static let shared = InnerTube()

    private let apiBase = "https://music.youtube.com/youtubei/v1/"
    private let webUserAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0"
    private let webRemixVersion = "1.20261213.16.00"
    private let songFilter = "EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D"
    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        session = URLSession(configuration: config)
    }

    // MARK: - HTTP

    private func postJSON(_ urlString: String,
                          headers: [String: String],
                          body: [String: Any],
                          completion: @escaping (Result<[String: Any], Error>) -> Void) {
        guard let url = URL(string: urlString) else {
            completion(.failure(MochyError.badResponse(L("URL sai"))))
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        if let cookie = GoogleAuth.cookieHeader(for: url) {
            request.setValue(cookie, forHTTPHeaderField: "Cookie")
        }
        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        } catch {
            completion(.failure(error))
            return
        }
        session.dataTask(with: request) { data, response, error in
            if let error = error {
                completion(.failure(error))
                return
            }
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard let data = data else {
                completion(.failure(MochyError.badResponse(L("không có dữ liệu"))))
                return
            }
            if code < 200 || code >= 300 {
                let snippet = String(data: data.prefix(160), encoding: .utf8) ?? ""
                completion(.failure(MochyError.http(code, url.host ?? "", snippet)))
                return
            }
            do {
                let object = try JSONSerialization.jsonObject(with: data, options: [])
                if let dict = object as? [String: Any] {
                    completion(.success(dict))
                } else {
                    completion(.failure(MochyError.badResponse(L("không phải JSON object"))))
                }
            } catch {
                completion(.failure(error))
            }
        }.resume()
    }

    // MARK: - Đăng nhập tài khoản (nếu đã liên kết YouTube Music)

    private static func sha1Hex(_ text: String) -> String {
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA1_DIGEST_LENGTH))
        let data = Data(text.utf8)
        data.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
            _ = CC_SHA1(p.baseAddress, CC_LONG(data.count), &digest)
        }
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Cookie + SAPISIDHASH của phiên đăng nhập. Ưu tiên phiên Google đăng nhập trong app
    /// (GoogleAuth); fallback cookie YouTube Music cũ liên kết từ trước.
    /// YouTube chỉ coi request player/search là "đã đăng nhập" khi có SAPISIDHASH —
    /// chỉ gắn Cookie thì vẫn bị xem là ẩn danh và dễ dính kiểm tra robot.
    fileprivate func authHeaders(origin: String = "https://music.youtube.com") -> [String: String]? {
        if let url = URL(string: origin),
           let cookie = GoogleAuth.cookieHeader(for: url),
           let sapisid = GoogleAuth.sapisid(for: url) {
            let now = Int(Date().timeIntervalSince1970)
            let hash = InnerTube.sha1Hex("\(now) \(sapisid) \(origin)")
            return ["Cookie": cookie, "Authorization": "SAPISIDHASH \(now)_\(hash)", "X-Goog-AuthUser": "0", "Origin": origin]
        }
        guard let cookie = Keychain.get("youtube.cookie") else { return nil }
        // SAPISIDHASH ký bằng cookie SID bất kỳ trong họ (SAPISID, __Secure-1PAPISID,
        // __Secure-3PAPISID) — trình duyệt hiện đại có thể chỉ trả biến thể __Secure-*.
        var sapisid: Substring?
        let parts = cookie.components(separatedBy: "; ")
        for name in ["SAPISID=", "__Secure-1PAPISID=", "__Secure-3PAPISID="] {
            if let part = parts.first(where: { $0.hasPrefix(name) }) {
                sapisid = part.dropFirst(name.count)
                break
            }
        }
        guard let sid = sapisid else { return nil }
        let now = Int(Date().timeIntervalSince1970)
        let hash = InnerTube.sha1Hex("\(now) \(sid) \(origin)")
        return ["Cookie": cookie, "Authorization": "SAPISIDHASH \(now)_\(hash)", "X-Goog-AuthUser": "0", "Origin": origin]
    }

    /// Gọi API web của YouTube Music: có tài khoản đã liên kết thì gửi kèm đăng nhập (YouTube ít hỏi xác minh hơn,
    /// kể cả khi dùng VPN); lỗi thì thử lại không đăng nhập (cookie hết hạn…).
    fileprivate func postWeb(_ urlString: String, headers: [String: String], body: [String: Any],
                             completion: @escaping (Result<[String: Any], Error>) -> Void) {
        guard let auth = authHeaders() else {
            postJSON(urlString, headers: headers, body: body, completion: completion)
            return
        }
        postJSON(urlString, headers: headers.merging(auth) { _, new in new }, body: body) { [weak self] result in
            if case .success = result { completion(result); return }
            self?.postJSON(urlString, headers: headers, body: body, completion: completion)
        }
    }

    // MARK: - Tìm kiếm

    func search(_ query: String, completion: @escaping (Result<[Song], Error>) -> Void) {
        let client: [String: Any] = [
            "clientName": "WEB_REMIX",
            "clientVersion": webRemixVersion,
            "hl": "vi",
            "gl": "VN"
        ]
        let body: [String: Any] = [
            "context": ["client": client],
            "query": query,
            "params": songFilter
        ]
        let headers: [String: String] = [
            "X-Goog-Api-Format-Version": "1",
            "X-YouTube-Client-Name": "67",
            "X-YouTube-Client-Version": webRemixVersion,
            "X-Origin": "https://music.youtube.com",
            "Referer": "https://music.youtube.com/",
            "User-Agent": webUserAgent
        ]
        postWeb(apiBase + "search?prettyPrint=false", headers: headers, body: body) { result in
            DispatchQueue.main.async {
                switch result {
                case .failure(let error):
                    completion(.failure(error))
                case .success(let json):
                    let first = InnerTube.parseSongs(json)
                    guard let token = InnerTube.findToken(json) else {
                        completion(.success(first))
                        return
                    }
                    // Trang 2: search continuation đi qua endpoint "next".
                    self.music("next", extra: ["continuation": token]) { r2 in
                        DispatchQueue.main.async {
                            guard case .success(let j2) = r2 else {
                                completion(.success(first))
                                return
                            }
                            var all = first
                            var seen = Set(first.map { $0.videoId })
                            for s in InnerTube.parseSongs(j2) where seen.insert(s.videoId).inserted { all.append(s) }
                            completion(.success(all))
                        }
                    }
                }
            }
        }
    }

    /// Thẻ nghệ sĩ trong kết quả tìm kiếm (không lọc theo bài hát — search trả mọi loại).
    func searchArtists(_ query: String, completion: @escaping (Result<[BrowseCard], Error>) -> Void) {
        music("search", extra: ["query": query]) { result in
            switch result {
            case .failure(let error): completion(.failure(error))
            case .success(let json): completion(.success(InnerTube.parseArtistCards(json)))
            }
        }
    }

    private static func collectTwoRow(_ node: Any, into out: inout [[String: Any]]) {
        if let dict = node as? [String: Any] {
            if let item = dict["musicTwoRowItemRenderer"] as? [String: Any] {
                out.append(item)
                return
            }
            for (_, value) in dict { collectTwoRow(value, into: &out) }
        } else if let array = node as? [Any] {
            for value in array { collectTwoRow(value, into: &out) }
        }
    }

    /// Các thẻ nghệ sĩ (browseId kênh "UC…") trong response search — tối đa 5.
    static func parseArtistCards(_ json: [String: Any]) -> [BrowseCard] {
        var items: [[String: Any]] = []
        collectTwoRow(json, into: &items)
        var out: [BrowseCard] = []
        var seen = Set<String>()
        for item in items {
            guard let card = makeCard(item), card.browseId.hasPrefix("UC"), seen.insert(card.browseId).inserted else { continue }
            out.append(card)
            if out.count >= 5 { break }
        }
        return out
    }

    // MARK: - Khám phá (browse)

    func browse(_ browseId: String, formData: [String: Any]? = nil,
                completion: @escaping (Result<[Shelf], Error>) -> Void) {
        let client: [String: Any] = [
            "clientName": "WEB_REMIX",
            "clientVersion": webRemixVersion,
            "hl": "vi",
            "gl": "VN"
        ]
        var body: [String: Any] = [
            "context": ["client": client],
            "browseId": browseId
        ]
        if let formData = formData { body["formData"] = formData }
        let headers: [String: String] = [
            "X-Goog-Api-Format-Version": "1",
            "X-YouTube-Client-Name": "67",
            "X-YouTube-Client-Version": webRemixVersion,
            "X-Origin": "https://music.youtube.com",
            "Referer": "https://music.youtube.com/",
            "User-Agent": webUserAgent
        ]
        postWeb(apiBase + "browse?prettyPrint=false", headers: headers, body: body) { result in
            DispatchQueue.main.async {
                switch result {
                case .failure(let error):
                    completion(.failure(error))
                case .success(let json):
                    completion(.success(InnerTube.parseShelves(json)))
                }
            }
        }
    }

    // MARK: - Lấy link phát

    func resolveStream(videoId: String, retried: Bool = false, rotate: Int = 0, completion: @escaping (Result<StreamInfo, Error>) -> Void) {
        // Mỗi link được kiểm tra bằng cách xin byte cuối tệp (giống Mochy Music): link bị cắt sẽ bị từ chối ở đó,
        // khi đó chuyển sang client kế tiếp. Nếu không client nào qua kiểm tra, dùng link đầu tiên lấy được.
        var clients: [PlayerClient] = [PlayerClient.visionOS(origin: "https://www.youtube.com"),
                                       PlayerClient.visionOSPipePipe(origin: "https://www.youtube.com"),
                                       PlayerClient.androidMusic, PlayerClient.androidVR161,
                                       PlayerClient.androidVR143, PlayerClient.ios, PlayerClient.android]
        // Xáo trộn thứ tự mỗi lần resolve — không luôn đập request vào cùng một client
        // (YouTube flag theo từng client+IP, đổi thứ tự giúp request "né" điểm bị để mắt).
        clients.shuffle()
        // Link bị 403 thì lần thử sau đổi sang client khác (đưa client đã bị chặn xuống cuối).
        if rotate > 0 { let r = rotate % clients.count; clients = Array(clients[r...] + clients[..<r]) }
        attempt(videoId: videoId, clients: clients, index: 0, notes: [], fallback: nil, poToken: nil) { [weak self] result in
            guard let self = self else { return }
            if case .failure(let error) = result, InnerTube.isBotCheck(error.localizedDescription) {
                if !retried {
                    // YouTube đang hỏi xác minh (thường do IP của VPN): xin visitor id mới rồi thử lại một lần.
                    self.visitorLock.lock(); self.visitorCache.removeAll(); self.visitorLock.unlock()
                    self.resolveStream(videoId: videoId, retried: true, rotate: rotate, completion: completion)
                    return
                }
                completion(.failure(MochyError.noStream(L("YouTube đang yêu cầu xác minh \"không phải robot\" (thường do IP của VPN bị nghi ngờ). Hãy đổi máy chủ VPN khác hoặc tắt VPN rồi thử lại.") + "\n\n" + error.localizedDescription)))
                return
            }
            // Hết client mobile → thử client web YouTube Music với poToken
            // (giống nguồn MA), nếu user đã cấu hình PoToken server.
            if case .failure = result, PoToken.server != nil {
                self.tryWebMusic(videoId: videoId, onFailure: result, completion: completion)
                return
            }
            completion(result)
        }
    }

    /// Phương án cuối: client WEB_REMIX + visitorData + poToken từ server cấu hình.
    /// Token bind theo visitorData nên phải xin visitor trước rồi mới xin token.
    private func tryWebMusic(videoId: String,
                             onFailure original: Result<StreamInfo, Error>,
                             completion: @escaping (Result<StreamInfo, Error>) -> Void) {
        visitorId(for: .webMusic) { [weak self] visitor in
            guard let self = self else { return }
            PoToken.fetch(binding: visitor ?? "") { pot in
                guard let pot = pot else { completion(original); return }
                self.attempt(videoId: videoId, clients: [.webMusic], index: 0,
                             notes: [], fallback: nil, poToken: pot) { webResult in
                    if case .success = webResult { completion(webResult) } else { completion(original) }
                }
            }
        }
    }

    static func isBotCheck(_ text: String) -> Bool {
        let t = text.lowercased()
        return t.contains("not a bot") || t.contains("confirm you") || t.contains("login_required")
            || t.contains("xác minh") || t.contains("robot")
    }

    private func attempt(videoId: String,
                         clients: [PlayerClient],
                         index: Int,
                         notes: [String],
                         fallback: StreamInfo?,
                         poToken: String?,
                         completion: @escaping (Result<StreamInfo, Error>) -> Void) {
        if index >= clients.count {
            if var fb = fallback {
                fb.unverified = true
                DispatchQueue.main.async { completion(.success(fb)) }
                return
            }
            let message = L("Không lấy được link nhạc:\n") + notes.joined(separator: "\n")
            DispatchQueue.main.async { completion(.failure(MochyError.noStream(message))) }
            return
        }
        let client = clients[index]
        if client.ownVisitor {
            visitorId(for: client) { [weak self] visitor in
                self?.send(videoId: videoId, client: client, visitor: visitor, clients: clients, index: index, notes: notes, fallback: fallback, poToken: poToken, completion: completion)
            }
        } else {
            send(videoId: videoId, client: client, visitor: nil, clients: clients, index: index, notes: notes, fallback: fallback, poToken: poToken, completion: completion)
        }
    }

    private var visitorCache: [String: String] = [:]
    private let visitorLock = NSLock()

    /// Xin visitor id riêng cho client (giống mintVisitorId của Mochy), lưu lại dùng tiếp.
    /// Client freshVisitor (VISIONOS) luôn xin id mới mỗi request — giống extractor
    /// PipePipe/BravePipe, tránh visitor id cũ bị YouTube flag theo IP.
    private func visitorId(for client: PlayerClient, completion: @escaping (String?) -> Void) {
        if !client.freshVisitor {
            visitorLock.lock(); let cached = visitorCache[client.name]; visitorLock.unlock()
            if let cached = cached { completion(cached); return }
        }
        let body: [String: Any] = ["context": ["client": client.contextClient]]
        let headers: [String: String] = [
            "X-Goog-Api-Format-Version": client.apiFormat,
            "X-YouTube-Client-Name": client.clientId,
            "X-YouTube-Client-Version": client.version,
            "User-Agent": client.userAgent
        ]
        postJSON(client.origin + "/youtubei/v1/visitor_id?prettyPrint=false", headers: headers, body: body) { [weak self] result in
            var found: String?
            if case .success(let json) = result {
                found = InnerTube.dig(json, ["responseContext", "visitorData"]) as? String
            }
            if let v = found, !client.freshVisitor, let self = self {
                self.visitorLock.lock(); self.visitorCache[client.name] = v; self.visitorLock.unlock()
            }
            completion(found)
        }
    }

    private func send(videoId: String, client: PlayerClient, visitor: String?,
                      clients: [PlayerClient], index: Int, notes: [String], fallback: StreamInfo?,
                      poToken: String?,
                      completion: @escaping (Result<StreamInfo, Error>) -> Void,
                      authed: Bool = true) {
        var ctx = client.contextClient
        if let v = visitor { ctx["visitorData"] = v }
        // cpn (client playback nonce) — app YouTube thật luôn gửi kèm và gắn
        // vào link googlevideo; PipePipe/SimpMusic cũng làm vậy.
        let nonceAlphabet = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        let cpn = String((0..<16).map { _ in nonceAlphabet[Int.random(in: 0..<nonceAlphabet.count)] })
        var body: [String: Any] = [
            "context": ["client": ctx],
            "videoId": videoId,
            "cpn": cpn,
            "contentCheckOk": true,
            "racyCheckOk": true
        ]
        // poToken (Proof-of-Origin) — YouTube đòi với client web; token phải
        // bind đúng visitorData đang gửi (PoToken.fetch đã dùng chung visitor).
        if let pot = poToken {
            body["serviceIntegrityDimensions"] = ["poToken": pot]
        }
        var headers: [String: String] = [
            "X-Goog-Api-Format-Version": client.apiFormat,
            "X-YouTube-Client-Name": client.clientId,
            "X-YouTube-Client-Version": client.version,
            "User-Agent": client.userAgent
        ]
        // Gắn phiên đăng nhập Google (SAPISIDHASH) — request "đã đăng nhập" ít bị
        // YouTube nghi ngờ robot hơn hẳn request ẩn danh.
        let auth = authed ? authHeaders(origin: client.origin) : nil
        if let auth = auth {
            for (k, v) in auth { headers[k] = v }
            // Endpoint /player trả HTTP 400 nếu kèm Origin (đã verify bằng request
            // thật) — chỉ client web (WEB_REMIX) mới cần Origin.
            if client.name != "WEB_REMIX" { headers.removeValue(forKey: "Origin") }
        }
        if let v = visitor { headers["X-Goog-Visitor-Id"] = v }
        var url = client.origin + "/youtubei/v1/player?prettyPrint=false"
        if client.name == "VISIONOS" {
            // Shape y hệt extractor PipePipe/BravePipe: query t=<nonce>&id=<videoId>.
            let t = String((0..<12).map { _ in nonceAlphabet[Int.random(in: 0..<nonceAlphabet.count)] })
            url += "&t=\(t)&id=\(videoId)"
        }
        postJSON(url, headers: headers, body: body) { result in
            var next = notes
            switch result {
            case .failure(let error):
                if auth != nil {
                    // Phiên có thể hết hạn → thử lại ẩn danh một lần trước khi đổi client.
                    self.send(videoId: videoId, client: client, visitor: visitor, clients: clients,
                              index: index, notes: notes, fallback: fallback, poToken: poToken,
                              completion: completion, authed: false)
                    return
                }
                next.append("• \(client.name): \(error.localizedDescription)")
            case .success(let json):
                // Phản hồi phải đúng video đã xin: client nào trả video khác thì bỏ, thử client kế tiếp.
                if let got = InnerTube.dig(json, ["videoDetails", "videoId"]) as? String, got != videoId {
                    next.append("• \(client.name): trả về video khác (\(got))")
                    self.attempt(videoId: videoId, clients: clients, index: index + 1, notes: next,
                                 fallback: fallback, poToken: poToken, completion: completion)
                    return
                }
                // Đường chung sau khi có StreamInfo: kiểm byte cuối → probe video → trả kết quả.
                let proceed: (StreamInfo?) -> Void = { info in
                    guard let info = info else {
                        next.append("• \(client.name): \(InnerTube.describePlayability(json))")
                        self.attempt(videoId: videoId, clients: clients, index: index + 1, notes: next,
                                     fallback: fallback, poToken: poToken, completion: completion)
                        return
                    }
                    self.verifyFullLength(info) { ok in
                        guard ok else {
                            var cut = next
                            cut.append(Lf("• %@: link bị cắt giữa chừng", client.name))
                            self.attempt(videoId: videoId, clients: clients, index: index + 1, notes: cut,
                                         fallback: fallback ?? info, poToken: poToken, completion: completion)
                            return
                        }
                        self.verifyVideo(info) { verified in
                            DispatchQueue.main.async { completion(.success(verified)) }
                        }
                    }
                }
                if var info = InnerTube.pickStream(json, client: client) {
                    // Gắn cpn vào mọi link (audio + video) như request gốc.
                    info.url = InnerTube.withQuery(info.url, [("cpn", cpn)])
                    info.videoCandidates = info.videoCandidates?.map { InnerTube.withQuery($0, [("cpn", cpn)]) }
                    info.videoURL = info.videoURL.map { InnerTube.withQuery($0, [("cpn", cpn)]) }
                    proceed(info)
                    return
                }
                // Player trả format mã hoá (signatureCipher): giải sig/n qua
                // decoder công khai api.pipepipe.dev rồi thử lại — cứu được mọi
                // client mà không cần chạy base.js hay poToken.
                self.tryPipePipeDecode(json: json, client: client, cpn: cpn, completion: proceed)
                return
            }
            self.attempt(videoId: videoId, clients: clients, index: index + 1, notes: next, fallback: fallback, poToken: poToken, completion: completion)
        }
    }

    /// Xin đúng byte cuối của tệp: link đầy đủ trả 206/200, link bị cắt trả 403. Không biết dung lượng thì coi như đạt.
    /// Async — trước đây block bằng semaphore, làm nghẽn hàng đợi URLSession của mọi request khác.
    func verifyFullLength(_ info: StreamInfo, completion: @escaping (Bool) -> Void) {
        guard info.contentLength > 1 else { completion(true); return }
        var req = URLRequest(url: info.url)
        req.timeoutInterval = 8
        req.setValue(info.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("bytes=\(info.contentLength - 1)-\(info.contentLength - 1)", forHTTPHeaderField: "Range")
        URLSession.shared.dataTask(with: req) { _, response, error in
            var ok = true
            if let http = response as? HTTPURLResponse {
                ok = (200..<300).contains(http.statusCode)
            }
            completion(ok)
        }.resume()
    }

    /// YouTube đôi khi trả 403 cho một số định dạng video (throttle theo itag) dù link phát được.
    /// Probe TẤT CẢ link dự phòng song song, lấy link đầu tiên trả 206/200 — trước đây thử tuần tự
    /// nên bài xui phải chờ tới ~48s; giờ chậm nhất ~8s (timeout 1 probe).
    private func verifyVideo(_ info: StreamInfo, completion: @escaping (StreamInfo) -> Void) {
        var candidates = info.videoCandidates ?? []
        if candidates.isEmpty, let v = info.videoURL { candidates = [v] }
        guard !candidates.isEmpty else { completion(info); return }
        let group = DispatchGroup()
        let lock = NSLock()
        var succeeded = false
        for url in candidates {
            group.enter()
            var req = URLRequest(url: url)
            req.timeoutInterval = 8
            req.setValue(info.userAgent, forHTTPHeaderField: "User-Agent")
            req.setValue("bytes=0-0", forHTTPHeaderField: "Range")
            URLSession.shared.dataTask(with: req) { _, response, error in
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                let good = status == 200 || status == 206 || (status == 0 && error != nil)
                lock.lock()
                let first = good && !succeeded
                if first { succeeded = true }
                lock.unlock()
                if first {
                    var ok = info
                    ok.videoURL = url
                    ok.videoCandidates = nil
                    DispatchQueue.main.async { completion(ok) }
                }
                group.leave()
            }.resume()
        }
        group.notify(queue: .main) {
            lock.lock()
            let ok = succeeded
            lock.unlock()
            guard !ok else { return }
            var failed = info
            failed.videoURL = nil
            failed.videoCandidates = nil
            completion(failed)
        }
    }

    /// Thêm hoặc thay query param lên URL (URLComponents encode đúng chuẩn).
    static func withQuery(_ url: URL, _ items: [(String, String)]) -> URL {
        guard var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        var query = comps.queryItems ?? []
        for (name, value) in items {
            if let i = query.firstIndex(where: { $0.name == name }) {
                query[i].value = value
            } else {
                query.append(URLQueryItem(name: name, value: value))
            }
        }
        comps.queryItems = query
        return comps.url ?? url
    }

    // MARK: - Decoder pipepipe.dev (giải signatureCipher / tham số n)

    /// Player id hiện tại do api.pipepipe.dev phục vụ (thay cho base.js local
    /// mà SimpMusic chạy bằng QuickJS). Cache 1 giờ — player version đổi theo ngày.
    private var pipePipePlayerId: String?
    private var pipePipePlayerIdAt = Date.distantPast
    private let pipePipeLock = NSLock()

    private func pipePipePlayer(completion: @escaping (String?) -> Void) {
        pipePipeLock.lock()
        let cached = pipePipePlayerId
        let fresh = Date().timeIntervalSince(pipePipePlayerIdAt) < 3600
        pipePipeLock.unlock()
        if let cached = cached, fresh { completion(cached); return }
        guard let url = URL(string: "https://api.pipepipe.dev/decoder/latest-player") else {
            completion(nil); return
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue("PipePipe/4.9.0", forHTTPHeaderField: "User-Agent")
        request.setValue("en-GB, en;q=0.9", forHTTPHeaderField: "Accept-Language")
        session.dataTask(with: request) { [weak self] data, response, error in
            var pid: String?
            if error == nil, let data = data,
               (response as? HTTPURLResponse)?.statusCode == 200,
               let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
               let p = json["player"] as? String, !p.isEmpty {
                pid = p
            }
            if let pid = pid, let self = self {
                self.pipePipeLock.lock()
                self.pipePipePlayerId = pid
                self.pipePipePlayerIdAt = Date()
                self.pipePipeLock.unlock()
            }
            completion(pid)
        }.resume()
    }

    /// Giải chữ ký `s` (signatureCipher) và tham số `n` (chống throttle) qua
    /// api.pipepipe.dev — decoder công khai do PipePipeExtractor host, không cần
    /// server riêng. Trả (sigMap, nMap); phần nào API không trả thì nil.
    private func pipePipeDecode(playerId: String, sigs: [String], ns: [String],
                                completion: @escaping ([String: String]?, [String: String]?) -> Void) {
        guard !sigs.isEmpty || !ns.isEmpty,
              var comps = URLComponents(string: "https://api.pipepipe.dev/decoder/decode") else {
            completion(nil, nil); return
        }
        var items = [URLQueryItem(name: "player", value: playerId)]
        if !ns.isEmpty { items.append(URLQueryItem(name: "n", value: ns.joined(separator: ","))) }
        if !sigs.isEmpty { items.append(URLQueryItem(name: "sig", value: sigs.joined(separator: ","))) }
        comps.queryItems = items
        guard let url = comps.url else { completion(nil, nil); return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue("PipePipe/5.6.1", forHTTPHeaderField: "User-Agent")
        request.setValue("en-GB, en;q=0.9", forHTTPHeaderField: "Accept-Language")
        session.dataTask(with: request) { data, response, error in
            guard error == nil, let data = data,
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
                  json["type"] as? String == "result",
                  let responses = json["responses"] as? [[String: Any]] else {
                completion(nil, nil); return
            }
            // Response items theo đúng thứ tự request (n trước, sig sau); mỗi
            // item.data map giá-trị-gốc → giá-trị-đã-giải.
            var index = 0
            func answers(_ wanted: [String]) -> [String: String]? {
                guard !wanted.isEmpty else { return [:] }
                guard index < responses.count,
                      let item = responses[index] as? [String: Any],
                      item["type"] as? String == "result",
                      let data = item["data"] as? [String: Any] else { return nil }
                index += 1
                var out: [String: String] = [:]
                for w in wanted {
                    guard let v = data[w] as? String, !v.isEmpty else { return nil }
                    out[w] = v
                }
                return out
            }
            // Phải consume đúng thứ tự request (n trước, sig sau) — thứ tự
            // tham số quyết định thứ tự response items.
            let nMap = answers(ns)
            let sigMap = answers(sigs)
            completion(sigMap, nMap)
        }.resume()
    }

    /// Khi player trả format mã hoá (signatureCipher, không có url trực tiếp)
    /// thay vì link sẵn — gom mọi challenge sig/n, giải một lần qua
    /// api.pipepipe.dev, vá url vào JSON rồi chạy lại pickStream.
    /// Cứu được mọi client (WEB_REMIX không poToken, ANDROID…) không cần base.js.
    private func tryPipePipeDecode(json: [String: Any], client: PlayerClient, cpn: String,
                                   completion: @escaping (StreamInfo?) -> Void) {
        guard let streaming = json["streamingData"] as? [String: Any] else { completion(nil); return }
        var all: [[String: Any]] = []
        if let a = streaming["adaptiveFormats"] as? [[String: Any]] { all.append(contentsOf: a) }
        if let f = streaming["formats"] as? [[String: Any]] { all.append(contentsOf: f) }
        guard !all.isEmpty else { completion(nil); return }

        struct Pending {
            var format: [String: Any]
            var base: String
            var sigParam: String?
            var sig: String?
            var n: String?
        }
        var pendings: [Pending] = []
        var sigs = Set<String>()
        var ns = Set<String>()
        for format in all {
            var base: String?
            var sigParam: String?, sig: String?, nValue: String?
            if let cipher = format["signatureCipher"] as? String {
                // Dạng "s=..&sp=..&url=..": url bên trong đã percent-encode.
                var s: String?, sp = "signature", u: String?
                for pair in cipher.components(separatedBy: "&") {
                    let kv = pair.components(separatedBy: "=")
                    guard kv.count >= 2 else { continue }
                    let value = kv.dropFirst().joined(separator: "=")
                    switch kv[0] {
                    case "s": s = value
                    case "sp": sp = value
                    case "url": u = value
                    default: break
                    }
                }
                if let raw = u, let decoded = raw.removingPercentEncoding {
                    base = decoded
                    sigParam = sp
                    sig = s
                }
            } else if let u = format["url"] as? String {
                base = u
            }
            guard let b = base else { continue }
            if let query = URLComponents(string: b)?.queryItems,
               let n = query.first(where: { $0.name == "n" })?.value, !n.isEmpty {
                nValue = n
                ns.insert(n)
            }
            if let sg = sig, !sg.isEmpty { sigs.insert(sg) }
            pendings.append(Pending(format: format, base: b, sigParam: sigParam, sig: sig, n: nValue))
        }
        guard !pendings.isEmpty, !sigs.isEmpty || !ns.isEmpty else { completion(nil); return }

        pipePipePlayer { [weak self] playerId in
            guard let self = self, let playerId = playerId else { completion(nil); return }
            self.pipePipeDecode(playerId: playerId, sigs: Array(sigs), ns: Array(ns)) { sigMap, nMap in
                var rebuilt: [[String: Any]] = []
                for p in pendings {
                    guard var comps = URLComponents(string: p.base) else { continue }
                    var query = comps.queryItems ?? []
                    func upsert(_ name: String, _ value: String) {
                        if let i = query.firstIndex(where: { $0.name == name }) {
                            query[i].value = value
                        } else {
                            query.append(URLQueryItem(name: name, value: value))
                        }
                    }
                    // Thiếu chữ ký đã giải → format này không chơi được, bỏ qua.
                    if let sp = p.sigParam, let sg = p.sig {
                        guard let dec = sigMap?[sg], !dec.isEmpty else { continue }
                        upsert(sp, dec)
                    }
                    // Thiếu n đã giải → giữ n gốc (vẫn phát, có thể bị throttle nhẹ).
                    if let n = p.n, let dec = nMap?[n], !dec.isEmpty {
                        upsert("n", dec)
                    }
                    upsert("cpn", cpn)
                    comps.queryItems = query
                    guard let final = comps.url?.absoluteString else { continue }
                    var f = p.format
                    f["url"] = final
                    f.removeValue(forKey: "signatureCipher")
                    rebuilt.append(f)
                }
                guard !rebuilt.isEmpty else { completion(nil); return }
                var patched = json
                var sd = streaming
                sd["adaptiveFormats"] = rebuilt
                sd.removeValue(forKey: "formats")
                patched["streamingData"] = sd
                completion(InnerTube.pickStream(patched, client: client))
            }
        }
    }

    // MARK: - Phân tích JSON

    /// Đi theo đường dẫn khoá/chỉ số trong JSON, an toàn với dữ liệu thiếu.
    static func dig(_ root: Any?, _ path: [Any]) -> Any? {
        var current = root
        for step in path {
            if let key = step as? String {
                current = (current as? [String: Any])?[key]
            } else if let idx = step as? Int {
                if let array = current as? [Any], idx >= 0, idx < array.count {
                    current = array[idx]
                } else {
                    return nil
                }
            }
        }
        return current
    }

    /// Gom mọi node dict có chứa khoá "gridRenderer" (trang mood & genres — path
    /// sectionListRenderer đổi theo client/version nên duyệt cả cây).
    static func collectGrids(_ node: Any, into out: inout [[String: Any]]) {
        if let dict = node as? [String: Any] {
            if let grid = dict["gridRenderer"] as? [String: Any] {
                out.append(grid)
            }
            for (_, value) in dict {
                collectGrids(value, into: &out)
            }
        } else if let array = node as? [Any] {
            for value in array {
                collectGrids(value, into: &out)
            }
        }
    }

    private static func collectItems(_ node: Any, into out: inout [[String: Any]]) {
        if let dict = node as? [String: Any] {
            if let item = dict["musicResponsiveListItemRenderer"] as? [String: Any] {
                out.append(item)
                return
            }
            for (_, value) in dict {
                collectItems(value, into: &out)
            }
        } else if let array = node as? [Any] {
            for value in array {
                collectItems(value, into: &out)
            }
        }
    }

    private static func findString(_ node: Any, key: String) -> String? {
        if let dict = node as? [String: Any] {
            if let s = dict[key] as? String { return s }
            for (_, value) in dict {
                if let found = findString(value, key: key) { return found }
            }
        } else if let array = node as? [Any] {
            for value in array {
                if let found = findString(value, key: key) { return found }
            }
        }
        return nil
    }

    /// Gom mọi videoId nằm trong watchEndpoint của cây JSON (fallback cuối).
    private static func findWatchIds(_ node: Any, into out: inout [String]) {
        if let dict = node as? [String: Any] {
            for key in ["watchEndpoint", "watchPlaylistEndpoint"] {
                if let watch = dict[key] as? [String: Any],
                   let vid = watch["videoId"] as? String { out.append(vid) }
            }
            for (_, value) in dict {
                findWatchIds(value, into: &out)
            }
        } else if let array = node as? [Any] {
            for value in array {
                findWatchIds(value, into: &out)
            }
        }
    }

    /// videoId YouTube thật luôn đúng 11 ký tự [A-Za-z0-9_-].
    /// Id dài hơn (RDAMVM…, VL…, OLAK…) là mix/playlist tự sinh — player API sẽ trả
    /// về một bài BẤT KỲ trong mix (mỗi lần phát một khác) nên không được coi là bài hát.
    static func isPlayableVideoId(_ s: String) -> Bool {
        guard s.count == 11 else { return false }
        return s.unicodeScalars.allSatisfy {
            ($0 >= "a" && $0 <= "z") || ($0 >= "A" && $0 <= "Z")
                || ($0 >= "0" && $0 <= "9") || $0 == "-" || $0 == "_"
        }
    }

    private static func runs(_ item: [String: Any], column: Int) -> [String] {
        let path: [Any] = ["flexColumns", column, "musicResponsiveListItemFlexColumnRenderer", "text", "runs"]
        guard let list = dig(item, path) as? [[String: Any]] else { return [] }
        return list.compactMap { $0["text"] as? String }
    }

    private static func sizedThumbnail(_ thumbs: [[String: Any]]?) -> URL? {
        guard let raw = thumbs?.last?["url"] as? String else { return nil }
        let sized = raw.replacingOccurrences(of: "=w\\d+-h\\d+", with: "=w226-h226", options: .regularExpression)
        return URL(string: sized)
    }

    private static let typeWords: Set<String> = ["Song", "Video", "Single", "EP", "Album", "Bài hát", "Đĩa đơn", "Băng đĩa"]

    /// Tìm browseId của nghệ sĩ trong một dãy "runs" (chữ có kèm liên kết).
    static func artistId(in runs: [[String: Any]]) -> String? {
        for run in runs {
            let endpoint = dig(run, ["navigationEndpoint", "browseEndpoint"]) as? [String: Any]
            guard let id = endpoint?["browseId"] as? String, id.hasPrefix("UC") else { continue }
            let page = dig(endpoint, ["browseEndpointContextSupportedConfigs", "browseEndpointContextMusicConfig", "pageType"]) as? String
            if page == nil || page == "MUSIC_PAGE_TYPE_ARTIST" || page == "MUSIC_PAGE_TYPE_USER_CHANNEL" { return id }
        }
        return nil
    }

    /// videoId nằm trong endpoint của một run chữ (watchEndpoint / watchPlaylistEndpoint).
    private static func runVideoId(_ runs: [[String: Any]]) -> String? {
        for run in runs {
            guard let nav = dig(run, ["navigationEndpoint"]) as? [String: Any] else { continue }
            for key in ["watchEndpoint", "watchPlaylistEndpoint"] {
                if let vid = (nav[key] as? [String: Any])?["videoId"] as? String,
                   isPlayableVideoId(vid) { return vid }
            }
        }
        return nil
    }

    fileprivate static func makeSong(fromListItem item: [String: Any]) -> Song? {
        // videoId đúng là link watchEndpoint của chính item (run tiêu đề → phụ đề).
        // Item còn chứa videoId của bài/playlist khác lồng bên trong (mix, mục liên quan);
        // gom "bất kỳ videoId nào" rồi chọn bừa → thẻ hiện bài A nhưng phát bài B.
        let colRuns0 = (dig(item, ["flexColumns", 0, "musicResponsiveListItemFlexColumnRenderer", "text", "runs"]) as? [[String: Any]]) ?? []
        let colRuns1 = (dig(item, ["flexColumns", 1, "musicResponsiveListItemFlexColumnRenderer", "text", "runs"]) as? [[String: Any]]) ?? []
        var videoId = runVideoId(colRuns0) ?? runVideoId(colRuns1)
        if videoId == nil, let nav = dig(item, ["navigationEndpoint"]) as? [String: Any] {
            for key in ["watchEndpoint", "watchPlaylistEndpoint"] {
                if let vid = (nav[key] as? [String: Any])?["videoId"] as? String, isPlayableVideoId(vid) {
                    videoId = vid
                    break
                }
            }
        }
        if videoId == nil {
            // Fallback cho layout lạ: vẫn phải là watchEndpoint chứ không phải videoId trần.
            var ids: [String] = []
            findWatchIds(item, into: &ids)
            videoId = ids.first(where: isPlayableVideoId)
        }
        guard let videoId = videoId else { return nil }
        let title = runs(item, column: 0).joined()
        if title.isEmpty { return nil }
        var parts = runs(item, column: 1).filter { $0.trimmingCharacters(in: .whitespaces) != "•" }
        if let first = parts.first, typeWords.contains(first) {
            parts.removeFirst()
        }
        let artist = parts.first ?? ""
        let duration: String? = (parts.last != nil && parts.last!.contains(":")) ? parts.last : nil
        let subtitle = parts.joined(separator: " · ")
        let thumbPath: [Any] = ["thumbnail", "musicThumbnailRenderer", "thumbnail", "thumbnails"]
        let thumb = sizedThumbnail(dig(item, thumbPath) as? [[String: Any]])
        var song = Song(videoId: videoId, title: title, artist: artist, subtitle: subtitle, duration: duration, thumbnailURL: thumb)
        song.explicit = String(describing: item).contains("MUSIC_EXPLICIT_BADGE")
        let columnRuns = (dig(item, ["flexColumns", 1, "musicResponsiveListItemFlexColumnRenderer", "text", "runs"]) as? [[String: Any]]) ?? []
        song.artistId = artistId(in: columnRuns)
        return song
    }

    private static func makeSong(fromTwoRow item: [String: Any]) -> Song? {
        guard let nav = dig(item, ["navigationEndpoint"]) as? [String: Any] else { return nil }
        var videoId: String?
        for key in ["watchEndpoint", "watchPlaylistEndpoint"] {
            if let vid = (nav[key] as? [String: Any])?["videoId"] as? String, isPlayableVideoId(vid) {
                videoId = vid
                break
            }
        }
        guard let videoId = videoId else { return nil }
        let titleRuns = (dig(item, ["title", "runs"]) as? [[String: Any]]) ?? []
        let title = titleRuns.compactMap { $0["text"] as? String }.joined()
        if title.isEmpty { return nil }
        let subRuns = (dig(item, ["subtitle", "runs"]) as? [[String: Any]]) ?? []
        var parts = subRuns.compactMap { $0["text"] as? String }.filter { $0.trimmingCharacters(in: .whitespaces) != "•" }
        if let first = parts.first, typeWords.contains(first) {
            parts.removeFirst()
        }
        let artist = parts.first ?? ""
        let thumbPath: [Any] = ["thumbnailRenderer", "musicThumbnailRenderer", "thumbnail", "thumbnails"]
        let thumb = sizedThumbnail(dig(item, thumbPath) as? [[String: Any]])
        var song = Song(videoId: videoId, title: title, artist: artist, subtitle: parts.joined(separator: " · "),
                        duration: nil, thumbnailURL: thumb)
        song.artistId = artistId(in: subRuns)
        return song
    }

    static func parseSongs(_ json: [String: Any]) -> [Song] {
        var items: [[String: Any]] = []
        collectItems(json, into: &items)
        var songs: [Song] = []
        var seen = Set<String>()
        for item in items {
            guard let song = makeSong(fromListItem: item), !seen.contains(song.videoId) else { continue }
            seen.insert(song.videoId)
            songs.append(song)
        }
        return songs
    }

    // MARK: - Các hàng (shelf) trên trang Khám phá / Bảng xếp hạng

    fileprivate static func collectShelves(_ node: Any, into out: inout [[String: Any]]) {
        if let dict = node as? [String: Any] {
            for key in ["musicCarouselShelfRenderer", "musicShelfRenderer", "musicPlaylistShelfRenderer", "musicImmersiveCarouselShelfRenderer"] {
                if let shelf = dict[key] as? [String: Any] {
                    out.append(shelf)
                    return
                }
            }
            for (_, value) in dict {
                collectShelves(value, into: &out)
            }
        } else if let array = node as? [Any] {
            for value in array {
                collectShelves(value, into: &out)
            }
        }
    }

    fileprivate static func shelfTitle(_ shelf: [String: Any]) -> String {
        let paths: [[Any]] = [
            ["header", "musicCarouselShelfBasicHeaderRenderer", "title", "runs", 0, "text"],
            ["header", "musicImmersiveCarouselShelfBasicHeaderRenderer", "title", "runs", 0, "text"],
            ["title", "runs", 0, "text"]
        ]
        for path in paths {
            if let text = dig(shelf, path) as? String, !text.isEmpty { return text }
        }
        return ""
    }

    static func parseShelves(_ json: [String: Any]) -> [Shelf] {
        var rendered: [[String: Any]] = []
        collectShelves(json, into: &rendered)
        var shelves: [Shelf] = []
        for shelf in rendered {
            guard let contents = shelf["contents"] as? [Any] else { continue }
            var songs: [Song] = []
            var seen = Set<String>()
            for element in contents {
                guard let dict = element as? [String: Any] else { continue }
                var found: Song? = nil
                if let item = dict["musicResponsiveListItemRenderer"] as? [String: Any] {
                    found = makeSong(fromListItem: item)
                } else if let item = dict["musicTwoRowItemRenderer"] as? [String: Any] {
                    found = makeSong(fromTwoRow: item)
                }
                if let song = found, !seen.contains(song.videoId) {
                    seen.insert(song.videoId)
                    songs.append(song)
                }
            }
            if songs.count >= 3 {
                shelves.append(Shelf(title: shelfTitle(shelf), songs: songs))
            }
        }
        return shelves
    }

    static func pickStream(_ json: [String: Any], client: PlayerClient) -> StreamInfo? {
        guard let streaming = json["streamingData"] as? [String: Any] else { return nil }
        var all: [[String: Any]] = []
        if let adaptive = streaming["adaptiveFormats"] as? [[String: Any]] { all.append(contentsOf: adaptive) }
        if let muxed = streaming["formats"] as? [[String: Any]] { all.append(contentsOf: muxed) }

        func bitrate(_ f: [String: Any]) -> Int {
            return (f["averageBitrate"] as? Int) ?? (f["bitrate"] as? Int) ?? 0
        }
        func make(_ f: [String: Any], _ urlString: String, _ defaultMime: String) -> StreamInfo? {
            guard let url = URL(string: urlString) else { return nil }
            let rate = Int((f["audioSampleRate"] as? String) ?? "") ?? 0
            var info = StreamInfo(url: url, userAgent: client.userAgent,
                                  mimeType: (f["mimeType"] as? String) ?? defaultMime,
                                  clientName: client.name, bitrate: bitrate(f), sampleRate: rate)
            info.contentLength = Int64((f["contentLength"] as? String) ?? "") ?? 0
            if let ms = Double((f["approxDurationMs"] as? String) ?? "") {
                info.durationSeconds = ms / 1000
            } else if let len = Double((dig(json, ["videoDetails", "lengthSeconds"]) as? String) ?? "") {
                info.durationSeconds = len
            }
            return info
        }

        // 1) Âm thanh AAC (audio/mp4) có link trực tiếp: AVPlayer trên iOS 12 phát được.
        let audio = all.filter { format in
            guard let mime = format["mimeType"] as? String else { return false }
            return mime.hasPrefix("audio/mp4") && (format["url"] as? String) != nil
        }
        // YouTube Music chỉ có âm thanh nén: mọi mức chất lượng quy về bitrate cao nhất, trừ "tiết kiệm".
        let chosen: [String: Any]?
        switch AppSettings.audioQuality {
        case .saver:
            chosen = audio.min(by: { bitrate($0) < bitrate($1) })
        default:
            chosen = audio.max(by: { bitrate($0) < bitrate($1) })
        }
        if let best = chosen, let urlString = best["url"] as? String,
           var info = make(best, urlString, "audio/mp4") {
            info.videoCandidates = pickVideos(json, all)
            info.videoURL = info.videoCandidates?.first
            return info
        }

        // 2) Dự phòng: luồng ghép hình + tiếng (itag 18) nếu không có âm thanh riêng.
        let muxedOnly = all.filter { format in
            guard let mime = format["mimeType"] as? String else { return false }
            return mime.hasPrefix("video/mp4") && (format["url"] as? String) != nil && format["audioQuality"] != nil
        }
        if let low = muxedOnly.min(by: { bitrate($0) < bitrate($1) }),
           let urlString = low["url"] as? String, let info = make(low, urlString, "video/mp4") {
            return info
        }
        return nil
    }

    /// Các luồng video-only làm nền, xếp theo độ ưu tiên: H.264 ≤480p trước, rồi H.264 cao hơn,
    /// cuối cùng codec khác (AV1/VP9-trong-MP4, iOS 16+ phát được). Bỏ qua nhạc chỉ có ảnh tĩnh (ATV).
    static func pickVideos(_ json: [String: Any], _ all: [[String: Any]]) -> [URL] {
        let type = (dig(json, ["videoDetails", "musicVideoType"]) as? String) ?? ""
        if type == "MUSIC_VIDEO_TYPE_ATV" || type == "MUSIC_VIDEO_TYPE_PODCAST_EPISODE" { return [] }
        // YouTube không còn trả musicVideoType: entry Topic (chỉ là ảnh tĩnh) nhận biết qua author "… - Topic".
        let author = (dig(json, ["videoDetails", "author"]) as? String) ?? ""
        if author.hasSuffix(" - Topic") { return [] }
        let candidates = all.filter { f in
            guard let mime = f["mimeType"] as? String, (f["url"] as? String) != nil else { return false }
            let h = (f["height"] as? Int) ?? 0
            return mime.hasPrefix("video/mp4") && f["audioQuality"] == nil && h > 0 && h <= 1080
        }
        func height(_ f: [String: Any]) -> Int { (f["height"] as? Int) ?? 0 }
        func isH264(_ f: [String: Any]) -> Bool { (f["mimeType"] as? String)?.contains("avc1") == true }
        let h264 = candidates.filter(isH264)
        let rest = candidates.filter { !isH264($0) }
        // Nét nhất trước: video nền chiếm full màn hình, 480p nhìn rất mờ trên máy hiện đại.
        // Thứ tự dự phòng vẫn giữ các bản thấp hơn nếu bản cao bị YouTube chặn (403).
        var ordered: [[String: Any]] = []
        for group in [h264, rest] {
            ordered.append(contentsOf: group.sorted { height($0) > height($1) })
        }
        var seen = Set<String>()
        return ordered.compactMap { f in
            guard let s = f["url"] as? String, seen.insert(s).inserted else { return nil }
            return URL(string: s)
        }.prefix(8).map { $0 }
    }

    static func describePlayability(_ json: [String: Any]) -> String {
        let status = (dig(json, ["playabilityStatus", "status"]) as? String) ?? "?"
        let reason = (dig(json, ["playabilityStatus", "reason"]) as? String) ?? ""
        if json["streamingData"] == nil {
            return reason.isEmpty ? Lf("trạng thái %@, không có luồng", status) : "\(status): \(reason)"
        }
        return L("có luồng nhưng không có link trực tiếp (cần giải mã chữ ký)")
    }
}

// MARK: - Playlist, nghệ sĩ, album (YouTube Music)

/// Một thẻ (album, đĩa đơn, nghệ sĩ liên quan…) trên trang nghệ sĩ.
struct BrowseCard {
    let title: String
    let subtitle: String
    let thumbnail: URL?
    let browseId: String
    var params: String? = nil
}

struct ArtistSection {
    let title: String
    let cards: [BrowseCard]
    var moreBrowseId: String? = nil
    var moreParams: String? = nil
}

struct ArtistPage {
    var name: String
    var thumbnail: URL?
    var songs: [Song]
    var sections: [ArtistSection]
    var subtitle: String = ""
    var moreSongsId: String? = nil
}

struct AlbumPage {
    var title: String
    var artist: String
    var thumbnail: URL?
    var songs: [Song]
}

extension InnerTube {
    /// Gọi một endpoint YouTube Music (browse, search…) bằng client WEB_REMIX; kết quả trả về trên main.
    func music(_ endpoint: String, extra: [String: Any], completion: @escaping (Result<[String: Any], Error>) -> Void) {
        let client: [String: Any] = ["clientName": "WEB_REMIX", "clientVersion": webRemixVersion, "hl": "vi", "gl": "VN"]
        var body: [String: Any] = ["context": ["client": client]]
        for (key, value) in extra { body[key] = value }
        let headers: [String: String] = [
            "X-Goog-Api-Format-Version": "1", "X-YouTube-Client-Name": "67", "X-YouTube-Client-Version": webRemixVersion,
            "X-Origin": "https://music.youtube.com", "Referer": "https://music.youtube.com/", "User-Agent": webUserAgent
        ]
        postWeb(apiBase + endpoint + "?prettyPrint=false", headers: headers, body: body) { result in
            DispatchQueue.main.async { completion(result) }
        }
    }

    private static func findToken(_ node: Any) -> String? {
        if let dict = node as? [String: Any] {
            if let command = dict["continuationCommand"] as? [String: Any], let token = command["token"] as? String { return token }
            for (_, value) in dict { if let found = findToken(value) { return found } }
        } else if let array = node as? [Any] {
            for value in array { if let found = findToken(value) { return found } }
        }
        return nil
    }

    private static func firstThumbnail(_ node: Any) -> URL? {
        if let dict = node as? [String: Any] {
            if let thumbs = dict["thumbnails"] as? [[String: Any]], let raw = thumbs.last?["url"] as? String {
                let sized = raw.replacingOccurrences(of: "=w\\d+-h\\d+[^&]*", with: "=w544-h544", options: .regularExpression)
                return URL(string: sized)
            }
            for (_, value) in dict { if let found = firstThumbnail(value) { return found } }
        } else if let array = node as? [Any] {
            for value in array { if let found = firstThumbnail(value) { return found } }
        }
        return nil
    }

    /// Tìm phần đầu trang ở mọi dạng YouTube Music đang dùng (cũ: "header"; mới: nằm trong nội dung trang).
    static func findHeader(_ json: [String: Any]) -> [String: Any]? {
        if let h = headerDict(json) { return h }
        let keys = ["musicResponsiveHeaderRenderer", "musicDetailHeaderRenderer", "musicImmersiveHeaderRenderer", "musicVisualHeaderRenderer"]
        func walk(_ node: Any) -> [String: Any]? {
            if let d = node as? [String: Any] {
                for k in keys { if let h = d[k] as? [String: Any] { return h } }
                for (_, v) in d { if let f = walk(v) { return f } }
            } else if let a = node as? [Any] {
                for v in a { if let f = walk(v) { return f } }
            }
            return nil
        }
        return walk(json)
    }

    /// Thẻ album / nghệ sĩ / playlist / video từ một phần tử "musicTwoRowItemRenderer".
    fileprivate static func makeCard(_ item: [String: Any]) -> BrowseCard? {
        let thumbs = dig(item, ["thumbnailRenderer", "musicThumbnailRenderer", "thumbnail"]).flatMap { firstThumbnail($0) }
        let title = runsText(item["title"])
        if title.isEmpty { return nil }
        if let id = dig(item, ["navigationEndpoint", "browseEndpoint", "browseId"]) as? String {
            return BrowseCard(title: title, subtitle: runsText(item["subtitle"]), thumbnail: thumbs, browseId: id,
                              params: dig(item, ["navigationEndpoint", "browseEndpoint", "params"]) as? String)
        }
        if let vid = dig(item, ["navigationEndpoint", "watchEndpoint", "videoId"]) as? String,
           isPlayableVideoId(vid) {
            return BrowseCard(title: title, subtitle: runsText(item["subtitle"]), thumbnail: thumbs, browseId: "video:" + vid)
        }
        return nil
    }

    private static func headerDict(_ json: [String: Any]) -> [String: Any]? {
        guard let header = json["header"] as? [String: Any] else { return nil }
        for (_, value) in header { if let dict = value as? [String: Any] { return dict } }
        return nil
    }

    static func runsText(_ node: Any?) -> String {
        let runs = (dig(node, ["runs"]) as? [[String: Any]]) ?? []
        return runs.compactMap { $0["text"] as? String }.joined()
    }

    /// Tất cả bài của một playlist YouTube / YouTube Music (đi theo trang tiếp theo, tối đa ~1000 bài).
    func playlistSongs(listId: String, completion: @escaping (Result<(name: String, songs: [Song]), Error>) -> Void) {
        let browseId = listId.hasPrefix("VL") ? listId : "VL" + listId
        music("browse", extra: ["browseId": browseId]) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let json):
                var name = ""
                if let header = InnerTube.headerDict(json) { name = InnerTube.runsText(header["title"]) }
                if name.isEmpty { name = "Playlist YouTube" }
                var songs = InnerTube.parseSongs(json)
                if songs.isEmpty { completion(.failure(MochyError.badResponse(L("Playlist trống hoặc ở chế độ riêng tư")))); return }
                self.continuePlaylist(token: InnerTube.findToken(json), songs: songs, pages: 0) { all in
                    songs = all
                    completion(.success((name, songs)))
                }
            }
        }
    }

    private func continuePlaylist(token: String?, songs: [Song], pages: Int, done: @escaping ([Song]) -> Void) {
        guard let token = token, pages < 9 else { done(songs); return }
        music("browse", extra: ["continuation": token]) { [weak self] result in
            guard let self = self, case .success(let json) = result else { done(songs); return }
            var all = songs
            let known = Set(songs.map { $0.videoId })
            for song in InnerTube.parseSongs(json) where !known.contains(song.videoId) { all.append(song) }
            self.continuePlaylist(token: InnerTube.findToken(json), songs: all, pages: pages + 1, done: done)
        }
    }

    /// Tìm browseId nghệ sĩ theo tên (lấy liên kết nghệ sĩ có tên trùng nhất trong kết quả tìm kiếm).
    func findArtistId(name: String, completion: @escaping (String?) -> Void) {
        music("search", extra: ["query": name]) { result in
            guard case .success(let json) = result else { completion(nil); return }
            var pairs: [(String, String)] = []
            func walk(_ node: Any) {
                if let dict = node as? [String: Any] {
                    if let text = dict["text"] as? String, let id = InnerTube.artistId(in: [dict]) { pairs.append((text, id)) }
                    for (_, value) in dict { walk(value) }
                } else if let array = node as? [Any] {
                    array.forEach(walk)
                }
            }
            walk(json)
            let wanted = SongMatcher.normalize(name)
            let exact = pairs.first { SongMatcher.normalize($0.0) == wanted }
            completion((exact ?? pairs.first)?.1)
        }
    }

    func artistPage(id: String, completion: @escaping (Result<ArtistPage, Error>) -> Void) {
        music("browse", extra: ["browseId": id]) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let json):
                var page = ArtistPage(name: "", thumbnail: nil, songs: [], sections: [])
                if let header = InnerTube.findHeader(json) {
                    page.name = InnerTube.runsText(header["title"])
                    page.thumbnail = InnerTube.firstThumbnail(header)
                    let listeners = InnerTube.runsText(header["monthlyListenerCount"])
                    let subs = InnerTube.runsText(InnerTube.dig(header, ["subscriptionButton", "subscribeButtonRenderer", "subscriberCountText"]))
                    page.subtitle = !listeners.isEmpty ? listeners : subs
                }
                var shelves: [[String: Any]] = []
                InnerTube.collectShelves(json, into: &shelves)
                for shelf in shelves {
                    guard let contents = shelf["contents"] as? [Any] else { continue }
                    var songs: [Song] = []
                    var cards: [BrowseCard] = []
                    for element in contents {
                        guard let dict = element as? [String: Any] else { continue }
                        if let item = dict["musicResponsiveListItemRenderer"] as? [String: Any], let song = InnerTube.makeSong(fromListItem: item) {
                            songs.append(song)
                        } else if let item = dict["musicTwoRowItemRenderer"] as? [String: Any], let card = InnerTube.makeCard(item) {
                            cards.append(card)
                        }
                    }
                    if page.songs.isEmpty && !songs.isEmpty {
                        let artistName = page.name
                        page.songs = songs.map { s in
                            s.artist.isEmpty
                                ? Song(videoId: s.videoId, title: s.title, artist: artistName, subtitle: s.subtitle, duration: s.duration, thumbnailURL: s.thumbnailURL)
                                : s
                        }
                        // Đường dẫn tới danh sách đầy đủ các bài của nghệ sĩ.
                        if let more = InnerTube.dig(shelf, ["bottomEndpoint", "browseEndpoint", "browseId"]) as? String
                            ?? InnerTube.dig(shelf, ["title", "runs", 0, "navigationEndpoint", "browseEndpoint", "browseId"]) as? String {
                            page.moreSongsId = more
                        }
                    } else if !cards.isEmpty {
                        var section = ArtistSection(title: InnerTube.shelfTitle(shelf), cards: cards)
                        let headerPaths: [[Any]] = [
                            ["header", "musicCarouselShelfBasicHeaderRenderer", "moreContentButton", "buttonRenderer", "navigationEndpoint", "browseEndpoint"],
                            ["header", "musicCarouselShelfBasicHeaderRenderer", "title", "runs", 0, "navigationEndpoint", "browseEndpoint"]
                        ]
                        for path in headerPaths {
                            if let end = InnerTube.dig(shelf, path) as? [String: Any], let bid = end["browseId"] as? String {
                                section.moreBrowseId = bid
                                section.moreParams = end["params"] as? String
                                break
                            }
                        }
                        page.sections.append(section)
                    }
                }
                if page.name.isEmpty && page.songs.isEmpty && page.sections.isEmpty {
                    completion(.failure(MochyError.badResponse(L("Không đọc được trang nghệ sĩ"))))
                } else {
                    completion(.success(page))
                }
            }
        }
    }

    /// Toàn bộ đĩa của một mục (album, đĩa đơn, video…) khi bấm "Xem tất cả".
    func discography(browseId: String, params: String?, completion: @escaping (Result<(title: String, cards: [BrowseCard]), Error>) -> Void) {
        var extra: [String: Any] = ["browseId": browseId]
        if let params = params { extra["params"] = params }
        music("browse", extra: extra) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let json):
                var cards: [BrowseCard] = []
                var seen = Set<String>()
                func walk(_ node: Any) {
                    if let d = node as? [String: Any] {
                        if let item = d["musicTwoRowItemRenderer"] as? [String: Any], let card = InnerTube.makeCard(item), !seen.contains(card.browseId) {
                            seen.insert(card.browseId)
                            cards.append(card)
                            return
                        }
                        for (_, v) in d { walk(v) }
                    } else if let a = node as? [Any] {
                        a.forEach(walk)
                    }
                }
                walk(json)
                var title = ""
                if let header = InnerTube.findHeader(json) { title = InnerTube.runsText(header["title"]) }
                if cards.isEmpty {
                    completion(.failure(MochyError.badResponse(L("Không có mục nào để hiện"))))
                } else {
                    completion(.success((title.isEmpty ? L("Tất cả") : title, cards)))
                }
            }
        }
    }

    func albumPage(id: String, completion: @escaping (Result<AlbumPage, Error>) -> Void) {
        music("browse", extra: ["browseId": id]) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let json):
                var title = "", artist = ""
                var thumb: URL?
                if let header = InnerTube.findHeader(json) {
                    title = InnerTube.runsText(header["title"])
                    let strap = InnerTube.runsText(header["straplineTextOne"])
                    let parts = InnerTube.runsText(header["subtitle"]).components(separatedBy: " • ")
                    if !strap.isEmpty {
                        artist = strap
                    } else {
                        artist = parts.count > 1 ? parts[1] : (parts.first ?? "")
                    }
                    thumb = InnerTube.firstThumbnail(header)
                }
                if title.isEmpty, let t = InnerTube.dig(json, ["microformat", "microformatDataRenderer", "title"]) as? String { title = t }
                if thumb == nil, let t = InnerTube.dig(json, ["microformat", "microformatDataRenderer", "thumbnail"]) { thumb = InnerTube.firstThumbnail(t) }
                let songs = InnerTube.parseSongs(json).map { s in
                    Song(videoId: s.videoId, title: s.title, artist: s.artist.isEmpty ? artist : s.artist, subtitle: title,
                         duration: s.duration, thumbnailURL: s.thumbnailURL ?? thumb)
                }
                if songs.isEmpty {
                    completion(.failure(MochyError.badResponse(L("Không đọc được album"))))
                } else {
                    completion(.success(AlbumPage(title: title, artist: artist, thumbnail: thumb, songs: songs)))
                }
            }
        }
    }
}

extension InnerTube {
    /// Gợi ý tìm kiếm khi đang gõ (YouTube Music).
    func suggestions(_ input: String, completion: @escaping ([String]) -> Void) {
        music("music/get_search_suggestions", extra: ["input": input]) { result in
            guard case .success(let json) = result else { completion([]); return }
            var out: [String] = []
            func walk(_ node: Any) {
                if let d = node as? [String: Any] {
                    for key in ["searchSuggestionRenderer", "historySuggestionRenderer"] {
                        if let r = d[key] as? [String: Any] {
                            let q = (InnerTube.dig(r, ["navigationEndpoint", "searchEndpoint", "query"]) as? String)
                                ?? InnerTube.runsText(r["suggestion"])
                            if !q.isEmpty && !out.contains(q) { out.append(q) }
                            return
                        }
                    }
                    for (_, v) in d { walk(v) }
                } else if let a = node as? [Any] {
                    a.forEach(walk)
                }
            }
            walk(json)
            completion(Array(out.prefix(8)))
        }
    }
}

extension InnerTube {
    /// Lời đồng bộ chính thức của YouTube Music cho đúng videoId (timedLyricsModel);
    /// fallback lời thường từ musicDescriptionShelfRenderer.
    func lyrics(videoID: String, completion: @escaping (Result<LyricsResult?, Error>) -> Void) {
        music("next", extra: ["videoId": videoID]) { result in
            switch result {
            case .failure(let error): completion(.failure(error))
            case .success(let json):
                guard let id = InnerTube.tabBrowseID(kind: "MUSIC_PAGE_TYPE_TRACK_LYRICS", json: json) else {
                    completion(.success(nil))
                    return
                }
                self.music("browse", extra: ["browseId": id]) { response in
                    completion(response.map { json in
                        if let timed = InnerTube.firstRenderer("timedLyricsModel", in: json),
                           let rows = InnerTube.dig(timed, ["lyricsData", "timedLyricsData"]) as? [[String: Any]] {
                            let lines = rows.compactMap { row -> LyricLine? in
                                guard let text = row["lyricLine"] as? String,
                                      let raw = InnerTube.dig(row, ["cueRange", "startTimeMilliseconds"]) as? String,
                                      let ms = Double(raw), ms.isFinite, ms >= 0 else { return nil }
                                return LyricLine(time: ms / 1000, text: text)
                            }
                            if !lines.isEmpty, lines.count == rows.count {
                                return LyricsResult(synced: lines, plain: nil, source: "YouTube Music")
                            }
                        }
                        guard let shelf = InnerTube.firstRenderer("musicDescriptionShelfRenderer", in: json) else { return nil }
                        let text = InnerTube.runsText(shelf["description"]).trimmingCharacters(in: .whitespacesAndNewlines)
                        return text.isEmpty ? nil : LyricsResult(synced: [], plain: text, source: "YouTube Music")
                    })
                }
            }
        }
    }

    private static func firstRenderer(_ key: String, in node: Any) -> [String: Any]? {
        if let dictionary = node as? [String: Any] {
            if let renderer = dictionary[key] as? [String: Any] { return renderer }
            for value in dictionary.values {
                if let result = firstRenderer(key, in: value) { return result }
            }
        } else if let items = node as? [Any] {
            for value in items {
                if let result = firstRenderer(key, in: value) { return result }
            }
        }
        return nil
    }

    private static func tabBrowseID(kind: String, json: [String: Any]) -> String? {
        let tabs = firstRenderer("watchNextTabbedResultsRenderer", in: json)?["tabs"] as? [[String: Any]] ?? []
        for tab in tabs {
            guard let browse = dig(tab, ["tabRenderer", "endpoint", "browseEndpoint"]) as? [String: Any],
                  dig(browse, ["browseEndpointContextSupportedConfigs", "browseEndpointContextMusicConfig", "pageType"]) as? String == kind
            else { continue }
            return browse["browseId"] as? String
        }
        return nil
    }
}
