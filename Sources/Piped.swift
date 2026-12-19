import Foundation

/// Nguồn dự phòng: Piped — các instance công khai gọi YouTube hộ rồi trả link
/// phát qua proxy của họ, nên IP người dùng không bị YouTube kiểm tra robot
/// (khác với gọi InnerTube trực tiếp). Instance sống chết liên tục nên bắn
/// song song tất cả, instance nào trả link phát được trước thì dùng.
final class Piped {
    static let shared = Piped()
    private init() {}

    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 8
        return URLSession(configuration: c)
    }()

    /// Instance Piped công khai — list từ tài liệu chính thức
    /// (github.com/TeamPiped/documentation). Instance chết chỉ tốn một
    /// request song song timeout 8s — không làm chậm kết quả.
    private static let instances = [
        "https://pipedapi.kavin.rocks",
        "https://pipedapi-libre.kavin.rocks",
        "https://pipedapi.leptons.xyz",
        "https://pipedapi.nosebs.ru",
        "https://piped-api.privacy.com.de",
        "https://pipedapi.adminforge.de",
        "https://api.piped.yt",
        "https://pipedapi.drgns.space",
        "https://pipedapi.owo.si",
        "https://pipedapi.ducks.party",
        "https://piped-api.codespace.cz",
        "https://pipedapi.reallyaweso.me",
        "https://api.piped.private.coffee",
        "https://pipedapi.darkness.services",
        "https://pipedapi.orangenet.cc",
    ]

    func resolve(videoId: String, completion: @escaping (Result<StreamInfo, Error>) -> Void) {
        let lock = NSLock()
        var done = false
        var fired = 0
        for base in Self.instances {
            guard let url = URL(string: "\(base)/streams/\(videoId)") else { continue }
            fired += 1
            var request = URLRequest(url: url)
            request.setValue(Web.desktopUA, forHTTPHeaderField: "User-Agent")
            session.dataTask(with: request) { [weak self] data, response, error in
                guard error == nil, let data = data,
                      (response as? HTTPURLResponse)?.statusCode == 200,
                      let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
                      let self = self,
                      let info = self.streamInfo(from: json, instance: base) else { return }
                lock.lock()
                let first = !done
                done = true
                lock.unlock()
                guard first else { return }
                // Kiểm tra link sống (byte cuối) giống luồng InnerTube; hỏng thì
                // vẫn trả về với cờ unverified thay vì bỏ cuộc — proxy có thể
                // không hỗ trợ Range nhưng vẫn phát được.
                InnerTube.shared.verifyFullLength(info) { ok in
                    var final = info
                    final.unverified = !ok
                    DispatchQueue.main.async { completion(.success(final)) }
                }
            }.resume()
        }
        guard fired > 0 else {
            DispatchQueue.main.async {
                completion(.failure(MochyError.noStream(L("Không có instance Piped nào khả dụng."))))
            }
            return
        }
        // Hết giờ chờ: mọi instance đều im lặng → báo lỗi. Chiếm cờ `done`
        // dưới lock để không báo lỗi đè lên kết quả đến muộn.
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
            lock.lock()
            let first = !done
            done = true
            lock.unlock()
            if first {
                completion(.failure(MochyError.noStream(L("Các instance Piped đều không phản hồi."))))
            }
        }
    }

    /// Chọn luồng phát được bằng AVPlayer. Ưu tiên audio-only mp4/m4a/mp3
    /// (webm/opus thì AVPlayer không đọc được); instance nào không trả
    /// audioStreams thì lấy stream mp4 muxed (có cả tiếng) làm phương án cuối.
    /// Link googlevideo trực tiếp bị gắn IP của server Piped nên bắt buộc
    /// viết lại qua /proxy của instance.
    private func streamInfo(from json: [String: Any], instance base: String) -> StreamInfo? {
        func playable(_ s: [String: Any]) -> Bool {
            guard let mime = (s["mimeType"] as? String)?.lowercased() else { return false }
            return mime.contains("mp4") || mime.contains("mpeg") || mime.contains("mp3") || mime.contains("aac")
        }
        var best = (json["audioStreams"] as? [[String: Any]] ?? []).filter(playable)
            .max { (($0["bitrate"] as? Int) ?? 0) < (($1["bitrate"] as? Int) ?? 0) }
        if best == nil {
            // Stream muxed (video+audio): chỉ lấy cái không videoOnly, ưu tiên
            // bitrate cao rồi độ phân giải cao.
            best = (json["videoStreams"] as? [[String: Any]] ?? []).filter {
                playable($0) && ($0["videoOnly"] as? Bool) != true
            }.max {
                let a = (($0["bitrate"] as? Int) ?? 0, $0["height"] as? Int ?? 0)
                let b = (($1["bitrate"] as? Int) ?? 0, $1["height"] as? Int ?? 0)
                return a.0 != b.0 ? a.0 < b.0 : a.1 < b.1
            }
        }
        guard var urlString = best?["url"] as? String, !urlString.isEmpty else { return nil }

        let baseHost = URL(string: base)?.host ?? ""
        if let host = URL(string: urlString)?.host, !host.isEmpty, host != baseHost,
           !host.hasSuffix("." + baseHost) {
            // URL ngoài (googlevideo…) → đi qua proxy của instance để đúng IP.
            var allowed = CharacterSet.urlQueryAllowed
            allowed.remove(charactersIn: "&=+?#")
            if let encoded = urlString.addingPercentEncoding(withAllowedCharacters: allowed) {
                urlString = "\(base)/proxy?url=\(encoded)"
            }
        }
        guard let url = URL(string: urlString) else { return nil }

        let rawMime = (best?["mimeType"] as? String ?? "audio/mp4")
        let mime = rawMime.components(separatedBy: ";").first?.trimmingCharacters(in: .whitespaces) ?? "audio/mp4"
        var info = StreamInfo(url: url,
                              userAgent: Web.desktopUA,
                              mimeType: mime,
                              clientName: "Piped",
                              bitrate: best?["bitrate"] as? Int ?? 0,
                              sampleRate: 0)
        if let len = best?["contentLength"] as? Int64, len > 1 {
            info.contentLength = len
        } else if let len = best?["contentLength"] as? Int, len > 1 {
            info.contentLength = Int64(len)
        }
        if let seconds = json["duration"] as? Int, seconds > 0 {
            info.durationSeconds = Double(seconds)
        } else if let seconds = json["duration"] as? Double {
            info.durationSeconds = seconds
        }
        return info
    }
}
