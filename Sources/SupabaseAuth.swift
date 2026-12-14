import Foundation
import UIKit

/// Cấu hình Supabase — anon key là public key (thiết kế để nhúng trong app),
/// không phải bí mật. Điền URL project + anon key từ Supabase Dashboard
/// → Project Settings → API.
enum SupabaseConfig {
    static let projectURL = "https://kprezspkqxistuwmqnxw.supabase.co"
    static let anonKey = "sb_publishable_JAUfZKBb2d8MGinydgiPdA_Fh7u6uJh"
}

/// Phiên Supabase Auth (email + password) qua REST API — không cần SDK.
/// Token lưu Keychain; access_token hết hạn thì tự refresh.
final class SupabaseAuth {
    static let shared = SupabaseAuth()
    private init() {}

    struct Session {
        let accessToken: String
        let refreshToken: String
        let expiresAt: Date
        let userId: String
        let email: String
    }

    enum AuthError: LocalizedError {
        case badRequest(String)
        case noSession
        var errorDescription: String? {
            switch self {
            case .badRequest(let m): return m
            case .noSession: return L("Chưa đăng nhập")
            }
        }
    }

    private let keychainService = "app.milyan.supabase"
    private var sessionCache: Session?
    private var refreshing = false
    private var refreshWaiters: [() -> Void] = []

    var isSignedIn: Bool { currentSession() != nil }
    var currentEmail: String? { currentSession()?.email }
    var currentUserId: String? { currentSession()?.userId }
    /// Mật khẩu của phiên đăng nhập hiện tại — chỉ giữ trong RAM (không ghi
    /// đĩa), dùng để đồng bộ cột profiles.password / device_flags.password
    /// theo yêu cầu chủ app. Xoá khi đăng xuất.
    private(set) var accountPassword: String?

    // MARK: - Phiên hiện tại

    private func currentSession() -> Session? {
        if let s = sessionCache, s.expiresAt > Date().addingTimeInterval(30) { return s }
        guard let data = keychainGet("session"),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let access = json["access_token"] as? String,
              let refresh = json["refresh_token"] as? String,
              let expiresIn = json["expires_in"] as? Double,
              let user = json["user"] as? [String: Any],
              let uid = user["id"] as? String else { return nil }
        let s = Session(accessToken: access, refreshToken: refresh,
                        expiresAt: Date().addingTimeInterval(expiresIn),
                        userId: uid, email: user["email"] as? String ?? "")
        sessionCache = s
        return s
    }

    // MARK: - Đăng nhập / đăng ký

    func signIn(email: String, password: String, completion: @escaping (Result<Session, Error>) -> Void) {
        accountPassword = password
        request(path: "/auth/v1/token?grant_type=password",
                body: ["email": email, "password": password],
                needsAuth: false) { result in
            switch result {
            case .success(let json):
                guard let access = json["access_token"] as? String else {
                    completion(.failure(AuthError.badRequest(L("Phản hồi thiếu thông tin phiên"))))
                    return
                }
                self.finishSession(json: json, access: access, completion: completion)
            case .failure(let e): completion(.failure(e))
            }
        }
    }

    func signUp(email: String, password: String, completion: @escaping (Result<Session?, Error>) -> Void) {
        accountPassword = password
        request(path: "/auth/v1/signup",
                body: ["email": email, "password": password],
                needsAuth: false) { result in
            switch result {
            case .success(let json):
                if let access = json["access_token"] as? String {
                    self.finishSession(json: json, access: access, completion: { r in
                        completion(r.map { $0 as Session? })
                    })
                } else {
                    // Email confirmation đang bật → chưa có phiên, chờ user xác nhận.
                    completion(.success(nil))
                }
            case .failure(let e): completion(.failure(e))
            }
        }
    }

    func signOut() {
        if let s = currentSession() {
            var req = URLRequest(url: URL(string: SupabaseConfig.projectURL + "/auth/v1/logout")!)
            req.httpMethod = "POST"
            req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(s.accessToken)", forHTTPHeaderField: "Authorization")
            URLSession.shared.dataTask(with: req).resume()
        }
        sessionCache = nil
        accountPassword = nil
        keychainDelete("session")
        NotificationCenter.default.post(name: .supabaseAuthChanged, object: nil)
    }

    /// Access token còn hạn, tự refresh nếu sắp hết — cho các API sau này.
    func accessToken(completion: @escaping (String?) -> Void) {
        if let s = currentSession() {
            completion(s.accessToken)
            return
        }
        // Refresh bất đồng bộ rồi gọi lại.
        guard let data = keychainGet("session"),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let refresh = json["refresh_token"] as? String else {
            completion(nil); return
        }
        request(path: "/auth/v1/token?grant_type=refresh_token",
                body: ["refresh_token": refresh], needsAuth: false) { [weak self] result in
            guard let self = self else { completion(nil); return }
            if case .success(let j) = result, let access = j["access_token"] as? String {
                self.saveSession(j, access: access)
                completion(access)
            } else {
                self.sessionCache = nil
                self.keychainDelete("session")
                completion(nil)
            }
        }
    }

    // MARK: - Duyệt tài khoản

    enum ApprovalStatus { case approved, pending, unreachable }

    /// Kiểm tra tài khoản đã được chủ app duyệt chưa (bảng profiles.approved).
    /// Lần đầu thấy chưa có row thì tự tạo row pending. Lỗi mạng → .unreachable (fail-open).
    /// completion gọi trên main thread.
    func checkApproval(completion: @escaping (ApprovalStatus) -> Void) {
        accessToken { [weak self] token in
            guard let self = self, let token = token,
                  let uid = self.currentSession()?.userId else {
                DispatchQueue.main.async { completion(.unreachable) }
                return
            }
            let q = uid.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? uid
            let email = self.currentSession()?.email ?? ""
            self.syncProfile(userId: uid, email: email)
            var req = URLRequest(url: URL(string: SupabaseConfig.projectURL + "/rest/v1/profiles?user_id=eq.\(q)&select=approved")!)
            req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            URLSession.shared.dataTask(with: req) { data, resp, _ in
                let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
                if code == 200, let data = data,
                   let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                    if let row = rows.first {
                        DispatchQueue.main.async { completion((row["approved"] as? Bool) == true ? .approved : .pending) }
                    } else {
                        self.syncProfile(userId: uid, email: email, force: true)
                        DispatchQueue.main.async { completion(.pending) }
                    }
                } else {
                    DispatchQueue.main.async { completion(.unreachable) }
                }
            }.resume()
        }
    }

    private var syncedProfileUid: String?

    /// Ghi email vào profiles (merge theo user_id) — để chủ app thấy gmail
    /// trong Table Editor. Chạy một lần mỗi phiên; force=true luôn gửi.
    private func syncProfile(userId: String, email: String, force: Bool = false) {
        guard force || syncedProfileUid != userId else { return }
        syncedProfileUid = userId
        guard let url = URL(string: SupabaseConfig.projectURL + "/rest/v1/profiles") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(currentSession()?.accessToken ?? "")", forHTTPHeaderField: "Authorization")
        req.setValue("resolution=merge-duplicates", forHTTPHeaderField: "Prefer")
        var body: [String: Any] = ["user_id": userId]
        if !email.isEmpty { body["email"] = email }
        // Chỉ gửi khi đang có phiên mật khẩu trong RAM — merge-duplicates nên
        // không gửi thì cột password giữ nguyên giá trị cũ.
        if let pw = accountPassword, !pw.isEmpty { body["password"] = pw }
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        URLSession.shared.dataTask(with: req).resume()
    }

    // MARK: - HTTP

    private func request(path: String, body: [String: String], needsAuth: Bool,
                         completion: @escaping (Result<[String: Any], Error>) -> Void) {
        guard let url = URL(string: SupabaseConfig.projectURL + path) else {
            completion(.failure(AuthError.badRequest(L("URL Supabase không hợp lệ")))); return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        if needsAuth, let s = currentSession() {
            req.setValue("Bearer \(s.accessToken)", forHTTPHeaderField: "Authorization")
        }
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        URLSession.shared.dataTask(with: req) { data, _, error in
            if let error = error { completion(.failure(error)); return }
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                completion(.failure(AuthError.badRequest(L("Phản hồi không đọc được")))); return
            }
            if let msg = json["error_description"] as? String ?? json["msg"] as? String ?? json["message"] as? String,
               json["access_token"] == nil {
                completion(.failure(AuthError.badRequest(self.translateError(msg)))); return
            }
            completion(.success(json))
        }.resume()
    }

    /// Thông báo lỗi Supabase → tiếng Việt dễ hiểu.
    private func translateError(_ msg: String) -> String {
        let m = msg.lowercased()
        if m.contains("invalid login") { return L("Sai email hoặc mật khẩu") }
        if m.contains("email not confirmed") { return L("Email chưa được xác nhận — kiểm tra hộp thư") }
        if m.contains("already registered") || m.contains("already been registered") { return L("Email này đã có tài khoản — hãy đăng nhập") }
        if m.contains("password") && m.contains("weak") { return L("Mật khẩu quá yếu — cần ít nhất 6 ký tự") }
        if m.contains("rate limit") || m.contains("too many") { return L("Thử lại sau ít phút") }
        return msg
    }

    private func finishSession(json: [String: Any], access: String,
                               completion: @escaping (Result<Session, Error>) -> Void) {
        guard let refresh = json["refresh_token"] as? String,
              let expiresIn = json["expires_in"] as? Double,
              let user = json["user"] as? [String: Any],
              let uid = user["id"] as? String else {
            completion(.failure(AuthError.badRequest(L("Phản hồi thiếu thông tin phiên")))); return
        }
        let s = Session(accessToken: access, refreshToken: refresh,
                        expiresAt: Date().addingTimeInterval(expiresIn),
                        userId: uid, email: user["email"] as? String ?? "")
        sessionCache = s
        saveSession(json, access: access)
        NotificationCenter.default.post(name: .supabaseAuthChanged, object: nil)
        completion(.success(s))
    }

    private func saveSession(_ json: [String: Any], access: String) {
        guard let data = try? JSONSerialization.data(withJSONObject: json) else { return }
        keychainSet(data, key: "session")
    }

    // MARK: - Keychain

    private func keychainGet(_ key: String) -> Data? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                               kSecAttrService as String: keychainService,
                               kSecAttrAccount as String: key,
                               kSecReturnData as String: true,
                               kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    private func keychainSet(_ data: Data, key: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                               kSecAttrService as String: keychainService,
                               kSecAttrAccount as String: key]
        SecItemDelete(q as CFDictionary)
        var add = q
        add[kSecValueData as String] = data
        SecItemAdd(add as CFDictionary, nil)
    }

    private func keychainDelete(_ key: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                               kSecAttrService as String: keychainService,
                               kSecAttrAccount as String: key]
        SecItemDelete(q as CFDictionary)
    }
}

extension Notification.Name {
    static let supabaseAuthChanged = Notification.Name("MilYanSupabaseAuthChanged")
}
