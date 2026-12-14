import UIKit

/// Thông báo từ chủ app: mỗi lần mở app đọc notice mới nhất (bật) từ Supabase,
/// hiện alert 1 lần cho mỗi nội dung mới. Chủ app đổi chữ trong dashboard là
/// mọi máy hiện lại ở lần mở app kế tiếp. Cài đặt → "Thông báo từ nhà phát
/// triển" cho phép xem lại bất cứ lúc nào.
final class AppNotice {
    static let shared = AppNotice()
    private let seenKey = "appNotice.seenBody"
    private var checked = false

    /// Gọi 1 lần sau khi UI sẵn sàng — chỉ hiện alert khi nội dung chưa từng thấy.
    func check() {
        guard !checked else { return }
        checked = true
        fetchLatest { row in
            guard let row, let body = Self.body(of: row),
                  body != UserDefaults.standard.string(forKey: self.seenKey) else { return }
            self.present(row: row, body: body, delay: 1.2)
            UserDefaults.standard.set(body, forKey: self.seenKey)
        }
    }

    /// Cài đặt → Thông báo: luôn hiện notice mới nhất, kể cả đã xem rồi.
    func showLatest() {
        fetchLatest { row in
            guard let row, let body = Self.body(of: row) else {
                self.alert(title: "Thông báo", body: "Hiện chưa có thông báo nào.")
                return
            }
            self.present(row: row, body: body, delay: 0)
            UserDefaults.standard.set(body, forKey: self.seenKey)
        }
    }

    // MARK: - Fetch

    private func fetchLatest(_ done: @escaping ([String: Any]?) -> Void) {
        guard let url = URL(string: SupabaseConfig.projectURL
            + "/rest/v1/app_notices?enabled=eq.true&order=created_at.desc&limit=1") else {
            done(nil); return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            guard (resp as? HTTPURLResponse)?.statusCode == 200, let data = data,
                  let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
                done(nil); return
            }
            done(rows.first)
        }.resume()
    }

    private static func body(of row: [String: Any]) -> String? {
        (row["body"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Hiển thị

    private func present(row: [String: Any], body: String, delay: TimeInterval) {
        // Delay nhẹ để alert không đè lên splash / màn hình vừa dựng.
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            let title = (row["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Thông báo"
            self.alert(title: title, body: body)
        }
    }

    private func alert(title: String, body: String) {
        guard let top = Self.topViewController() else { return }
        let alert = UIAlertController(title: title, message: body, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Đã hiểu", style: .default))
        top.present(alert, animated: true)
    }

    private static func topViewController() -> UIViewController? {
        var window: UIWindow?
        if #available(iOS 13.0, *) {
            for scene in UIApplication.shared.connectedScenes {
                guard let ws = scene as? UIWindowScene else { continue }
                if let w = ws.windows.first(where: { $0.isKeyWindow }) { window = w; break }
            }
        }
        window = window ?? UIApplication.shared.windows.first { $0.isKeyWindow }
        var top = window?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}
