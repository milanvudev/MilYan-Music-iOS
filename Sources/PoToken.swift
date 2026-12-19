import Foundation

/// Proof-of-Origin token cho InnerTube — YouTube ngày càng bắt buộc token này
/// với client web (giống Music Assistant: app chính chỉ là client, token do một
/// "PO Token server" riêng sinh ra vì BotGuard attestation không chạy được trên iOS).
///
/// Token GẮN VỚI IP công khai của máy sinh ra nó — server phải chạy cùng mạng
/// với iPhone (vd self-host trong nhà, phone cùng Wi-Fi). Server trên internet
/// công cộng không dùng được vì IP khác nhau.
///
/// Hỗ trợ 2 dạng server phổ biến:
///  - webpo-generator (ashton045):  POST {server}/generate  {"content_binding": "..."} → {"poToken": "..."}
///  - bgutil-ytdlp-pot-provider:   POST {server}/get_pot    {"content_binding": "..."} → {"poToken": "..."}
enum PoToken {
    private static let serverKey = "yt.poTokenServer"

    /// URL server do user nhập trong Cài đặt (rỗng = tính năng tắt).
    static var server: String? {
        get {
            guard let raw = UserDefaults.standard.string(forKey: serverKey) else { return nil }
            var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !s.isEmpty else { return nil }
            if !s.lowercased().hasPrefix("http") { s = "https://" + s }
            while s.hasSuffix("/") { s.removeLast() }
            return s
        }
        set { UserDefaults.standard.set(newValue, forKey: serverKey) }
    }

    /// Token sống ~10 phút; cache 8 phút cho đỡ gọi server liên tục.
    private static var cache: [String: (token: String, expiry: Date)] = [:]
    private static let lock = NSLock()

    /// Lấy poToken cho một content binding (thường là visitorData).
    /// completion gọi trên background queue; nil = không lấy được (server chết/sai URL).
    static func fetch(binding: String, completion: @escaping (String?) -> Void) {
        guard let base = server else { completion(nil); return }
        lock.lock()
        if let hit = cache[binding], hit.expiry > Date() {
            lock.unlock()
            completion(hit.token)
            return
        }
        lock.unlock()

        post(base + "/generate", binding: binding) { [weak self] token in
            if let token = token {
                self?.store(token, binding: binding)
                completion(token)
                return
            }
            // Thử API của bgutil-ytdlp-pot-provider.
            self?.post(base + "/get_pot", binding: binding) { token2 in
                if let token2 = token2 { self?.store(token2, binding: binding) }
                completion(token2)
            }
        }
    }

    private static func store(_ token: String, binding: String) {
        lock.lock()
        cache[binding] = (token, Date().addingTimeInterval(8 * 60))
        // Dọn entry cũ để cache không phình.
        cache = cache.filter { $0.value.expiry > Date() }
        lock.unlock()
    }

    private static func post(_ urlString: String, binding: String,
                             completion: @escaping (String?) -> Void) {
        guard let url = URL(string: urlString) else { completion(nil); return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 10
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["content_binding": binding])
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            guard (resp as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? false,
                  let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let token = json["poToken"] as? String, !token.isEmpty else {
                completion(nil); return
            }
            completion(token)
        }.resume()
    }
}
