import UIKit
import WebKit

/// Màn đăng nhập Google: mở trang YouTube trong WKWebView, người dùng đăng nhập như trên web.
/// App thu cookie phiên (.youtube.com/.google.com) lưu Keychain rồi InnerTube gắn vào mọi request —
/// YouTube thấy request "đã đăng nhập" nên không còn bắt xác minh robot.
final class GoogleLoginViewController: UIViewController, WKNavigationDelegate {
    private let webView = WKWebView()
    private let statusLabel = UILabel()
    private var pollTimer: Timer?
    private var finished = false

    /// Trang đăng nhập Google → tự chuyển sang youtube.com sau khi đăng nhập.
    private static let loginURL = "https://accounts.google.com/ServiceLogin?service=youtube&continue=" +
        "https%3A%2F%2Fwww.youtube.com%2F"

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background

        let bar = UIView()
        bar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bar)

        let titleLabel = UILabel()
        titleLabel.text = L("Đăng nhập Google")
        titleLabel.font = .systemFont(ofSize: 20, weight: .bold)
        titleLabel.textColor = Theme.primaryText
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(titleLabel)

        let later = UIButton(type: .system)
        later.setTitle(L("Để sau"), for: .normal)
        later.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        later.tintColor = Theme.accent
        later.addTarget(self, action: #selector(laterTapped), for: .touchUpInside)
        later.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(later)

        if GoogleAuth.hasCookies {
            let logout = UIButton(type: .system)
            logout.setTitle(L("Đăng xuất"), for: .normal)
            logout.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
            logout.tintColor = .systemRed
            logout.addTarget(self, action: #selector(logoutTapped), for: .touchUpInside)
            logout.translatesAutoresizingMaskIntoConstraints = false
            bar.addSubview(logout)
            NSLayoutConstraint.activate([
                logout.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
                logout.centerYAnchor.constraint(equalTo: bar.centerYAnchor)
            ])
            titleLabel.leadingAnchor.constraint(equalTo: logout.trailingAnchor, constant: 8).isActive = true
        } else {
            titleLabel.leadingAnchor.constraint(equalTo: bar.leadingAnchor).isActive = true
        }
        titleLabel.centerYAnchor.constraint(equalTo: bar.centerYAnchor).isActive = true

        statusLabel.font = .systemFont(ofSize: 13)
        statusLabel.textColor = Theme.secondaryText
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statusLabel)

        webView.navigationDelegate = self
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.layer.cornerRadius = 14
        webView.clipsToBounds = true
        view.addSubview(webView)

        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            bar.heightAnchor.constraint(equalToConstant: 40),
            later.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            later.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            statusLabel.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 8),
            statusLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            statusLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            webView.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 10),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            webView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12)
        ])

        if GoogleAuth.hasCookies {
            statusLabel.text = L("Đã đăng nhập — có thể đổi tài khoản hoặc đăng xuất ở Cài đặt.")
        } else {
            statusLabel.text = L("Đăng nhập tài khoản Google trên trang YouTube bên dưới. App chỉ lưu cookie phiên để YouTube nhận diện — không thấy mật khẩu của bạn.")
        }
        // Mở thẳng trang đăng nhập Google; sau khi đăng nhập Google chuyển tiếp sang
        // youtube.com để YouTube đặt cookie phiên (SAPISID...) cho app thu lại.
        webView.load(URLRequest(url: URL(string: Self.loginURL)!))
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.harvest() }
    }

    deinit { pollTimer?.invalidate() }

    /// Lấy toàn bộ cookie youtube.com/google.com trong data store; coi như đăng nhập khi có
    /// cookie phiên YouTube (SAPISID / __Secure-3PSID / __Secure-1PSID).
    private func harvest() {
        webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
            guard let self = self, !self.finished else { return }
            let loggedIn = cookies.contains { c in
                c.domain.contains("youtube.com") &&
                (c.name == "SAPISID" || c.name == "__Secure-3PSID" || c.name == "__Secure-1PSID")
            }
            guard loggedIn else { return }
            let ours = cookies.compactMap { c -> GoogleAuth.Cookie? in
                let d = c.domain.lowercased()
                guard d.contains("youtube.com") || d.contains("google.com") else { return nil }
                return GoogleAuth.Cookie(name: c.name, value: c.value, domain: c.domain)
            }
            GoogleAuth.save(ours)
            self.finish()
        }
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        statusLabel.text = L("Đăng nhập thành công!")
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { self.dismiss(animated: true) }
    }

    @objc private func laterTapped() {
        GoogleAuth.skipped = true
        dismiss(animated: true)
    }

    @objc private func logoutTapped() {
        GoogleAuth.clear()
        statusLabel.text = L("Đã đăng xuất. Đăng nhập lại bên dưới nếu muốn.")
        webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
            for c in cookies { self.webView.configuration.websiteDataStore.httpCookieStore.delete(c) }
        }
        webView.load(URLRequest(url: URL(string: Self.loginURL)!))
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { harvest() }
}
