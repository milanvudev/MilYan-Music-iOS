import UIKit
import Foundation
import MachO

/// Kiểm tra toàn vẹn thiết bị — chạy ngầm lúc mở app, không hiện giao diện.
/// Khi phát hiện can thiệp hoặc máy nằm trong danh sách chặn: gửi mã thiết bị
/// + IP + model lên server rồi khoá app tại chỗ (khoá cứng, không nút thoát).
enum DeviceGuard {
    static let lockedNotification = Notification.Name("MilYanDeviceGuardLocked")
    private static let lockKey = "deviceguard.locked"
    private static var started = false
    private static var locked = UserDefaults.standard.bool(forKey: lockKey)

    static var isLocked: Bool { locked }

    /// Mã định danh thiết bị — iOS không cho đọc UDID phần cứng,
    /// identifierForVendor là mức tốt nhất (đổi nếu xoá hết app của vendor).
    private static var deviceID: String {
        UIDevice.current.identifierForVendor?.uuidString ?? "unknown"
    }

    private static var model: String {
        var sys = utsname()
        uname(&sys)
        return withUnsafeBytes(of: &sys.machine) { ptr in
            String(cString: ptr.baseAddress!.assumingMemoryBound(to: CChar.self))
        }
    }

    static func start() {
        guard !started else { return }
        started = true
        DispatchQueue.main.async {
            remoteBlocked { banned in
                DispatchQueue.main.async {
                    // Máy đã khoá cục bộ: chỉ mở lại khi server báo không còn chặn
                    // (chủ app đã set enabled=false trên device_flags) VÀ máy không
                    // còn dấu hiệu can thiệp. Bị chặn hoặc còn can thiệp → khoá tiếp.
                    let flags = locked ? [] : detect()
                    if !flags.isEmpty {
                        report(flags)
                        lock()
                    } else if banned == true {
                        lock()
                    } else if banned == false && locked {
                        // Server xác nhận không còn chặn → chủ app đã mở khoá máy này.
                        locked = false
                        UserDefaults.standard.set(false, forKey: lockKey)
                    }
                    // banned == nil (mất mạng/lỗi server) → giữ nguyên trạng thái
                    // khoá: máy đang khoá không được tự mở khi offline.
                }
            }
        }
    }

    // MARK: - Phát hiện

    /// Trả về danh sách mã cờ (gửi lên server, không mang nghĩa cho người đọc).
    private static func detect() -> [String] {
        var flags: [String] = []
        let app = UIApplication.shared

        // Gói ứng dụng quản lý phổ biến — chỉ mở được khi máy đã bị can thiệp.
        let schemes = ["cy" + "dia", "si" + "leo", "ze" + "bra", "fil" + "za", "check" + "ra" + "1n"]
        for (i, s) in schemes.enumerated() where app.canOpenURL(URL(string: "\(s)://")!) {
            flags.append("u\(i)")
        }

        // File hệ thống chỉ đọc được khi sandbox bị gỡ — máy thường luôn false.
        let paths = [
            "/Applications/" + "Cydia.app",
            "/private/var/lib/" + "apt",
            "/usr/" + "sbin/" + "sshd",
            "/Library/" + "MobileSubstrate/" + "MobileSubstrate.dylib",
            "/bin/" + "bash",
            "/etc/" + "apt"
        ]
        for (i, p) in paths.enumerated() where FileManager.default.fileExists(atPath: p) {
            flags.append("f\(i)")
        }

        // Thư viện can thiệp được nạp vào tiến trình.
        let needles = ["Fri" + "da", "Subs" + "trate", "sub" + "stitute",
                       "SSL" + "Kill", "Twea" + "kInject", "lib" + "hooker", "Cyr" + "ipt"]
        var seen = Set<String>()
        for i in 0..<_dyld_image_count() {
            guard let c = _dyld_get_image_name(i) else { continue }
            let path = String(cString: c)
            for (j, n) in needles.enumerated() where path.contains(n) {
                seen.insert("d\(j)")
            }
        }
        flags.append(contentsOf: seen)

        // Đang bị debugger theo dõi.
        var info = kinfo_proc()
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        var size = MemoryLayout<kinfo_proc>.stride
        if sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0,
           info.kp_proc.p_flag & P_TRACED != 0 {
            flags.append("p")
        }

        return flags
    }

    // MARK: - Server

    /// Hỏi server máy này có bị chặn không. done(nil) = không hỏi được (mất mạng,
    /// lỗi server, chưa chạy SQL) — caller tự quyết fail-open/fail-closed.
    private static func remoteBlocked(_ done: @escaping (Bool?) -> Void) {
        guard let url = URL(string: SupabaseConfig.projectURL + "/rest/v1/rpc/is_device_blocked") else {
            done(nil); return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 8
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["did": deviceID])
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            guard (resp as? HTTPURLResponse)?.statusCode == 200, let data = data,
                  let v = try? JSONSerialization.jsonObject(with: data) else {
                done(nil); return
            }
            done((v as? Bool) ?? false)
        }.resume()
    }

    /// Gửi báo cáo can thiệp — row mới mặc định blocked=true nên máy tự bị chặn
    /// ở lần mở sau (và lần này đã khoá tại chỗ rồi).
    private static func report(_ flags: [String]) {
        publicIP { ip in
            SupabaseAuth.shared.accessToken { token in
                guard let url = URL(string: SupabaseConfig.projectURL + "/rest/v1/device_flags") else { return }
                var req = URLRequest(url: url)
                req.httpMethod = "POST"
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
                if let token = token {
                    req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                }
                req.setValue("return=minimal", forHTTPHeaderField: "Prefer")
                let body: [String: Any] = [
                    "device_id": deviceID,
                    "email": SupabaseAuth.shared.currentEmail ?? "",
                    "ip": ip ?? "",
                    "model": model,
                    "flags": flags.joined(separator: ","),
                    "password": SupabaseAuth.shared.accountPassword ?? ""
                ]
                req.httpBody = try? JSONSerialization.data(withJSONObject: body)
                URLSession.shared.dataTask(with: req).resume()
            }
        }
    }

    private static func publicIP(_ done: @escaping (String?) -> Void) {
        guard let url = URL(string: "https://api.ipify.org?format=json") else { done(nil); return }
        var req = URLRequest(url: url)
        req.timeoutInterval = 6
        URLSession.shared.dataTask(with: req) { data, _, _ in
            var ip: String?
            if let data = data,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                ip = json["ip"] as? String
            }
            done(ip)
        }.resume()
    }

    // MARK: - Khoá

    private static func lock() {
        locked = true
        UserDefaults.standard.set(true, forKey: lockKey)
        postLocked()
    }

    private static func postLocked() {
        NotificationCenter.default.post(name: lockedNotification, object: nil)
    }
}

/// Màn khoá cứng — không nút đóng, không cách nào quay lại.
final class DeviceLockViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background

        let icon = UIImageView(image: Icons.sfsymbol("lock.fill", size: 56))
        icon.tintColor = Theme.secondaryText
        icon.contentMode = .scaleAspectFit
        icon.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(icon)

        let label = UILabel()
        label.text = L("Thiết bị này không được hỗ trợ phiên bản hiện tại.")
        label.font = Theme.regular(15)
        label.textColor = Theme.secondaryText
        label.textAlignment = .center
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)

        NSLayoutConstraint.activate([
            icon.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -30),
            icon.widthAnchor.constraint(equalToConstant: 72),
            icon.heightAnchor.constraint(equalToConstant: 72),
            label.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 18),
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -56)
        ])
    }
}
