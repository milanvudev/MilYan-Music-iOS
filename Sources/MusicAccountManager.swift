import Foundation
import UIKit
import WebKit

/// Quản lý tài khoản nghe nhạc: capture token từ web player và gọi API trực tiếp.
/// Hỗ trợ: Spotify, Apple Music, Tidal, Deezer (YouTube Music dùng InnerTube sẵn có).
enum MusicAccountService: String, CaseIterable {
    case spotify = "spotify"
    case appleMusic = "apple_music"
    case tidal = "tidal"
    case deezer = "deezer"
    case youtubeMusic = "youtube_music"
    
    var title: String {
        switch self {
        case .spotify: return "Spotify"
        case .appleMusic: return "Apple Music"
        case .tidal: return "Tidal"
        case .deezer: return "Deezer"
        case .youtubeMusic: return "YouTube Music"
        }
    }
    
    var loginURL: String? {
        switch self {
        case .spotify: return "https://accounts.spotify.com/login?continue=https%3A%2F%2Fopen.spotify.com%2F"
        case .appleMusic: return "https://music.apple.com/us/library/playlists"
        case .tidal: return "https://listen.tidal.com/login"
        case .deezer: return "https://www.deezer.com/login"
        case .youtubeMusic: return nil // dùng InnerTube sẵn có
        }
    }
    
    var apiBaseURL: String {
        switch self {
        case .spotify: return "https://api.spotify.com/v1"
        case .appleMusic: return "https://amp-api.music.apple.com"
        case .tidal: return "https://api.tidal.com/v1"
        case .deezer: return "https://api.deezer.com"
        case .youtubeMusic: return "" // không dùng
        }
    }
}

/// Lưu trữ credentials của từng dịch vụ.
final class MusicAccountManager {
    static let shared = MusicAccountManager()
    private init() {}
    
    private let keychain = MusicAccountKeychain()
    private let session = URLSession(configuration: .ephemeral)
    
    // MARK: - Trạng thái đăng nhập
    
    func isLinked(_ service: MusicAccountService) -> Bool {
        return keychain.get("account.\(service.rawValue).token") != nil
    }
    
    func unlink(_ service: MusicAccountService) {
        keychain.delete("account.\(service.rawValue).token")
        keychain.delete("account.\(service.rawValue).user")
        keychain.delete("account.\(service.rawValue).headers")
    }
    
    // MARK: - Capture token từ web player
    
    /// Mở web player để user đăng nhập, capture token khi đăng nhập thành công.
    func linkAccount(_ service: MusicAccountService, from presenter: UIViewController,
                    completion: @escaping (Result<String, Error>) -> Void) {
        guard let loginURL = service.loginURL, let url = URL(string: loginURL) else {
            completion(.failure(NSError(domain: "MusicAccount", code: -1, userInfo: [NSLocalizedDescriptionKey: "Dịch vụ này không hỗ trợ liên kết"])))
            return
        }
        
        let webVC = WKWebViewController(url: url, service: service)
        webVC.onTokenCaptured = { [weak self] token, user in
            guard let self = self else { return }
            self.keychain.set(token, forKey: "account.\(service.rawValue).token")
            self.keychain.set(user, forKey: "account.\(service.rawValue).user")
            presenter.dismiss(animated: true) {
                completion(.success(user))
            }
        }
        webVC.onCancel = {
            presenter.dismiss(animated: true) {
                completion(.failure(NSError(domain: "MusicAccount", code: -2, userInfo: [NSLocalizedDescriptionKey: "Đã hủy liên kết"])))
            }
        }
        presenter.present(webVC, animated: true)
    }
    
    // MARK: - API calls
    
    /// Lấy danh sách playlist từ tài khoản.
    func playlists(for service: MusicAccountService, completion: @escaping (Result<[RemotePlaylist], Error>) -> Void) {
        guard isLinked(service) else {
            completion(.failure(NSError(domain: "MusicAccount", code: -3, userInfo: [NSLocalizedDescriptionKey: "Chưa liên kết tài khoản"])))
            return
        }
        
        let token = keychain.get("account.\(service.rawValue).token") ?? ""
        let urlString: String
        
        switch service {
        case .spotify:
            urlString = "\(service.apiBaseURL)/me/playlists?limit=50"
        case .appleMusic:
            urlString = "\(service.apiBaseURL)/v1/me/library/playlists?limit=50"
        case .tidal:
            urlString = "\(service.apiBaseURL)/users/me/playlists?limit=50"
        case .deezer:
            urlString = "\(service.apiBaseURL)/user/me/playlists?limit=50"
        case .youtubeMusic:
            completion(.failure(NSError(domain: "MusicAccount", code: -4, userInfo: [NSLocalizedDescriptionKey: "YouTube Music dùng InnerTube sẵn có"])))
            return
        }
        
        guard let url = URL(string: urlString) else {
            completion(.failure(NSError(domain: "MusicAccount", code: -5, userInfo: [NSLocalizedDescriptionKey: "URL không hợp lệ"])))
            return
        }
        
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("MilYan/0.18", forHTTPHeaderField: "User-Agent")
        
        session.dataTask(with: request) { data, response, error in
            if let error = error {
                completion(.failure(error))
                return
            }
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] else {
                completion(.failure(NSError(domain: "MusicAccount", code: -6, userInfo: [NSLocalizedDescriptionKey: "Dữ liệu không đọc được"])))
                return
            }
            
            let playlists = self.parsePlaylists(service: service, json: json)
            completion(.success(playlists))
        }.resume()
    }
    
    private func parsePlaylists(service: MusicAccountService, json: [String: Any]) -> [RemotePlaylist] {
        var result: [RemotePlaylist] = []
        
        switch service {
        case .spotify:
            if let items = json["items"] as? [[String: Any]] {
                for item in items {
                    let id = item["id"] as? String ?? ""
                    let name = item["name"] as? String ?? ""
                    let count = item["tracks"] as? [String: Any]
                    let trackCount = count?["total"] as? Int
                    let images = item["images"] as? [[String: Any]]
                    let coverUrl = images?.first?["url"] as? String
                    result.append(RemotePlaylist(id: id, name: name, trackCount: trackCount, coverUrl: coverUrl))
                }
            }
        case .appleMusic:
            if let data = json["data"] as? [[String: Any]] {
                for item in data {
                    let id = item["id"] as? String ?? ""
                    let attributes = item["attributes"] as? [String: Any]
                    let name = attributes?["name"] as? String ?? ""
                    let trackCount = attributes?["trackCount"] as? Int
                    result.append(RemotePlaylist(id: id, name: name, trackCount: trackCount))
                }
            }
        case .tidal:
            if let items = json["items"] as? [[String: Any]] {
                for item in items {
                    let id = item["uuid"] as? String ?? ""
                    let name = item["title"] as? String ?? ""
                    let trackCount = item["numberOfTracks"] as? Int
                    result.append(RemotePlaylist(id: id, name: name, trackCount: trackCount))
                }
            }
        case .deezer:
            if let data = json["data"] as? [[String: Any]] {
                for item in data {
                    let id = item["id"] as? Int
                    let name = item["title"] as? String ?? ""
                    let trackCount = item["nb_tracks"] as? Int
                    result.append(RemotePlaylist(id: "\(id ?? 0)", name: name, trackCount: trackCount))
                }
            }
        case .youtubeMusic:
            break
        }
        
        return result
    }
}

/// Playlist từ tài khoản.
struct RemotePlaylist {
    let id: String
    let name: String
    let trackCount: Int?
    var coverUrl: String? = nil
}

/// WebView controller để capture token.
private final class WKWebViewController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    let url: URL
    let service: MusicAccountService
    var onTokenCaptured: ((String, String) -> Void)?
    var onCancel: (() -> Void)?
    
    private var webView: WKWebView!
    private var capturedToken = false
    
    init(url: URL, service: MusicAccountService) {
        self.url = url
        self.service = service
        super.init(nibName: nil, bundle: nil)
    }
    
    required init?(coder: NSCoder) { fatalError() }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .white
        
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        webView = WKWebView(frame: view.bounds, configuration: config)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.configuration.userContentController.add(self, name: "tokenHandler")
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(webView)
        
        // Nút đóng
        let closeButton = UIButton(type: .system)
        closeButton.setTitle("Đóng", for: .normal)
        closeButton.titleLabel?.font = Theme.bold(17)
        closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(closeButton)
        NSLayoutConstraint.activate([
            closeButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            closeButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 10)
        ])
        
        webView.load(URLRequest(url: url))
    }
    
    @objc private func closeTapped() {
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "tokenHandler")
        onCancel?()
    }
    
    // MARK: - WKNavigationDelegate
    
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // Inject script để capture token từ headers/cookies
        let script = """
        (function() {
            // Lắng nghe fetch/XHR để capture Authorization header
            const originalFetch = window.fetch;
            window.fetch = function(...args) {
                const [url, options] = args;
                if (options && options.headers) {
                    const auth = options.headers['Authorization'] || options.headers['authorization'];
                    if (auth && auth.startsWith('Bearer ') && window.webkit.messageHandlers.tokenHandler) {
                        window.webkit.messageHandlers.tokenHandler.postMessage({
                            type: 'token',
                            token: auth.substring(7),
                            url: url
                        });
                    }
                }
                return originalFetch.apply(this, args);
            };
            
            // Lắng nghe XMLHttpRequest
            const originalOpen = XMLHttpRequest.prototype.open;
            const originalSetRequestHeader = XMLHttpRequest.prototype.setRequestHeader;
            XMLHttpRequest.prototype.open = function(method, url) {
                this._url = url;
                return originalOpen.apply(this, arguments);
            };
            XMLHttpRequest.prototype.setRequestHeader = function(name, value) {
                if (name.toLowerCase() === 'authorization' && value.startsWith('Bearer ') && window.webkit.messageHandlers.tokenHandler) {
                    window.webkit.messageHandlers.tokenHandler.postMessage({
                        type: 'token',
                        token: value.substring(7),
                        url: this._url
                    });
                }
                return originalSetRequestHeader.apply(this, arguments);
            };
        })();
        """
        webView.evaluateJavaScript(script, completionHandler: nil)
    }
    
    // MARK: - WKScriptMessageHandler
    
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "tokenHandler",
              let body = message.body as? [String: Any],
              let token = body["token"] as? String,
              !capturedToken else { return }
        
        capturedToken = true
        // Lấy user info từ localStorage hoặc cookies
        webView.evaluateJavaScript("localStorage.getItem('user') || localStorage.getItem('username') || 'user'", completionHandler: { [weak self] result, _ in
            let user = result as? String ?? "user"
            self?.onTokenCaptured?(token, user)
        })
    }
}

/// Keychain wrapper đơn giản cho tài khoản nhạc.
private final class MusicAccountKeychain {
    func get(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    
    func set(_ value: String, forKey key: String) {
        let data = value.data(using: .utf8)!
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecValueData as String: data
        ]
        SecItemDelete(query as CFDictionary)
        SecItemAdd(query as CFDictionary, nil)
    }
    
    func delete(_ key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
    }
}
