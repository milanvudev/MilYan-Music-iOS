import Foundation

/// Cấu hình Supabase — anon key là public key (thiết kế để nhúng trong app).
enum AdminConfig {
    static let projectURL = "https://kprezspkqxistuwmqnxw.supabase.co"
    static let anonKey = "sb_publishable_JAUfZKBb2d8MGinydgiPdA_Fh7u6uJh"
}

/// Phiên Supabase Auth của admin — lưu UserDefaults (app sideload riêng của chủ
/// app, token hết hạn sau ~1h và tự refresh). Đủ dùng, không cần Keychain.
final class AdminAuth {
    static let shared = AdminAuth()
    private init() {}

    struct Session {
        var accessToken: String
        var refreshToken: String
        var expiresAt: Date
        var email: String
    }

    private let defaultsKey = "miladmin.session"
    private(set) var session: Session?

    var isSignedIn: Bool { session != nil }

    init() {
        if let d = UserDefaults.standard.dictionary(forKey: defaultsKey),
           let at = d["access_token"] as? String,
           let rt = d["refresh_token"] as? String,
           let email = d["email"] as? String {
            session = Session(accessToken: at, refreshToken: rt,
                              expiresAt: Date(timeIntervalSince1970: d["expires_at"] as? Double ?? 0),
                              email: email)
        }
    }

    private func save() {
        guard let s = session else { UserDefaults.standard.removeObject(forKey: defaultsKey); return }
        UserDefaults.standard.set([
            "access_token": s.accessToken,
            "refresh_token": s.refreshToken,
            "expires_at": s.expiresAt.timeIntervalSince1970,
            "email": s.email
        ], forKey: defaultsKey)
    }

    func signOut() {
        session = nil
        save()
    }

    // MARK: - Auth REST

    enum AuthError: LocalizedError {
        case message(String)
        var errorDescription: String? {
            if case .message(let m) = self { return m }
            return nil
        }
    }

    /// Đăng nhập email+password → trả session. Ném AuthError.message với mô tả
    /// lỗi thân thiện (sai mật khẩu, chưa confirm email...).
    func signIn(email: String, password: String, done: @escaping (Result<Session, Error>) -> Void) {
        post(path: "/auth/v1/token?grant_type=password", body: ["email": email, "password": password], auth: false) { result in
            switch result {
            case .failure(let e): done(.failure(e)); return
            case .success(let json):
                guard let access = json["access_token"] as? String,
                      let refresh = json["refresh_token"] as? String,
                      let user = json["user"] as? [String: Any] else {
                    done(.failure(AuthError.message("Phản hồi đăng nhập không hợp lệ."))); return
                }
                let s = Session(accessToken: access, refreshToken: refresh,
                                expiresAt: Date().addingTimeInterval(json["expires_in"] as? Double ?? 3600),
                                email: user["email"] as? String ?? email)
                self.session = s
                self.save()
                done(.success(s))
            }
        }
    }

    /// Token sắp hết hạn → refresh 1 lần rồi chạy lại request.
    private func withFreshToken(_ work: @escaping (String) -> Void) {
        if let s = session, s.expiresAt > Date().addingTimeInterval(30) {
            work(s.accessToken); return
        }
        guard let s = session else { work(""); return }
        post(path: "/auth/v1/token?grant_type=refresh_token",
             body: ["refresh_token": s.refreshToken], auth: false) { result in
            if case .success(let json) = result,
               let access = json["access_token"] as? String,
               let refresh = json["refresh_token"] as? String {
                self.session = Session(accessToken: access, refreshToken: refresh,
                                       expiresAt: Date().addingTimeInterval(json["expires_in"] as? Double ?? 3600),
                                       email: s.email)
                self.save()
                work(access)
            } else {
                self.signOut()
                work("")
            }
        }
    }

    /// Request tới Supabase. `auth=false` cho endpoint auth; còn lại gắn Bearer
    /// token (tự refresh). Trả (httpStatus, jsonObject hoặc nil).
    func api(path: String, method: String = "GET", body: [String: Any]? = nil,
             done: @escaping (Int, Any?) -> Void) {
        withFreshToken { token in
            guard !token.isEmpty else { done(401, nil); return }
            self.raw(path: path, method: method, body: body, token: token, done: done)
        }
    }

    private func post(path: String, body: [String: Any], auth: Bool,
                      done: @escaping (Result<[String: Any], Error>) -> Void) {
        raw(path: path, method: "POST", body: body, token: auth ? nil : "", done: { status, obj in
            if (200..<300).contains(status), let dict = obj as? [String: Any] {
                done(.success(dict))
            } else {
                var msg = "HTTP \(status)"
                if let dict = obj as? [String: Any],
                   let m = (dict["msg"] as? String) ?? (dict["message"] as? String)
                       ?? (dict["error_description"] as? String) {
                    msg = m
                } else if status == 400 || status == 401 || status == 403 {
                    msg = "Sai email hoặc mật khẩu."
                }
                done(.failure(AuthError.message(msg)))
            }
        })
    }

    private func raw(path: String, method: String, body: [String: Any]?, token: String?,
                     done: @escaping (Int, Any?) -> Void) {
        guard let url = URL(string: AdminConfig.projectURL + path) else { done(-1, nil); return }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 15
        req.setValue(AdminConfig.anonKey, forHTTPHeaderField: "apikey")
        if let token = token, !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if method != "GET" { req.setValue("return=minimal", forHTTPHeaderField: "Prefer") }
        if let body = body {
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            let status = (resp as? HTTPURLResponse)?.statusCode ?? -1
            var obj: Any?
            if let data = data, !data.isEmpty {
                obj = try? JSONSerialization.jsonObject(with: data)
            }
            done(status, obj)
        }.resume()
    }
}
