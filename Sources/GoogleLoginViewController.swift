import UIKit
import WebKit

/// Cổng đăng nhập: màn chào MilYan + nút "Tiếp tục với Google" (đúng kiểu Google).
/// Chạm nút mới mở trang đăng nhập Google trong WKWebView — app thu cookie phiên
/// (.youtube.com/.google.com) lưu Keychain rồi InnerTube gắn vào mọi request —
/// YouTube thấy request "đã đăng nhập" nên không còn bắt xác minh robot.
final class GoogleLoginViewController: UIViewController, WKNavigationDelegate {
    private let webView = WKWebView()
    private let statusLabel = UILabel()
    private var pollTimer: Timer?
    private var finished = false
    private let gateView = UIView()
    private var webStarted = false

    /// Trang đăng nhập Google trần — user chỉ thấy Google, không thấy YouTube.
    /// Sau khi đăng nhập xong app TỰ load youtube.com một nhịp trong nền để YouTube
    /// đặt cookie phiên (SAPISID…) rồi thu lại — user không phải làm gì với YouTube.
    private static let loginURL = "https://accounts.google.com/"
    private static let youtubeURL = "https://www.youtube.com/"
    /// Đã thấy cookie phiên Google → đang chờ YouTube đặt cookie của nó.
    private var googlePhase = false
    private var phaseStart = Date()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background

        let bar = UIView()
        bar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bar)

        let titleLabel = UILabel()
        titleLabel.text = GoogleAuth.hasCookies ? L("Tài khoản Google") : L("Đăng nhập")
        titleLabel.font = .systemFont(ofSize: 20, weight: .bold)
        titleLabel.textColor = Theme.primaryText
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(titleLabel)

        let close = UIButton(type: .system)
        close.setTitle(L("Đóng"), for: .normal)
        close.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        close.tintColor = Theme.accent
        close.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        close.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(close)

        titleLabel.centerYAnchor.constraint(equalTo: bar.centerYAnchor).isActive = true
        titleLabel.leadingAnchor.constraint(equalTo: bar.leadingAnchor).isActive = true
        close.trailingAnchor.constraint(equalTo: bar.trailingAnchor)
        close.centerYAnchor.constraint(equalTo: bar.centerYAnchor).isActive = true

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
        webView.isHidden = true
        view.addSubview(webView)

        // Màn chào: logo + tên app + nút Google. Chỉ ẩn khi bắt đầu flow đăng nhập.
        gateView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(gateView)
        buildGate()

        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            bar.heightAnchor.constraint(equalToConstant: 40),
            statusLabel.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 8),
            statusLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            statusLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            webView.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 10),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            webView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12),
            gateView.topAnchor.constraint(equalTo: bar.bottomAnchor),
            gateView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            gateView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            gateView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        statusLabel.text = L("Đăng nhập Google để YouTube nhận diện phiên — hết bị yêu cầu xác minh robot.")
    }

    deinit { pollTimer?.invalidate() }

    // MARK: - Màn chào

    /// Logo "G" 4 màu của Google vẽ bằng bezier — nhận diện ngay, đúng brand.
    private static func googleLogo() -> UIImage {
        let size: CGFloat = 24
        return UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { ctx in
            let c = CGPoint(x: size / 2, y: size / 2)
            let r: CGFloat = 9.2
            func arc(_ color: UIColor, _ start: CGFloat, _ end: CGFloat, _ clockwise: Bool) {
                color.setStroke()
                let p = UIBezierPath()
                p.lineWidth = 2.6
                p.lineCapStyle = .butt
                p.addArc(withCenter: c, radius: r, startAngle: start, endAngle: end, clockwise: clockwise)
                p.stroke()
            }
            // Xanh dương: cung lớn bên trái (từ trên qua trái xuống dưới-phải).
            arc(UIColor(red: 0.26, green: 0.52, blue: 0.96, alpha: 1), 4.4, 0.9, false)
            // Xanh lá: cung dưới-phải.
            arc(UIColor(red: 0.20, green: 0.66, blue: 0.33, alpha: 1), 0.9, 1.9, true)
            // Vàng: cung nhỏ trên-phải.
            arc(UIColor(red: 0.98, green: 0.74, blue: 0.02, alpha: 1), 5.3, 6.0, true)
            // Đỏ: thanh ngang bên phải.
            UIColor(red: 0.92, green: 0.26, blue: 0.21, alpha: 1).setFill()
            UIBezierPath(roundedRect: CGRect(x: 15.5, y: 10.4, width: 6.5, height: 3.2), cornerRadius: 1.6).fill()
        }
    }

    private func buildGate() {
        gateView.backgroundColor = Theme.background

        let logo = UIImageView(image: UIImage(named: "MilYanLogo"))
        logo.contentMode = .scaleAspectFit
        logo.layer.cornerRadius = 26
        logo.clipsToBounds = true
        logo.translatesAutoresizingMaskIntoConstraints = false
        gateView.addSubview(logo)

        let appName = UILabel()
        appName.text = "MilYan"
        appName.font = Theme.heavy(34)
        appName.textColor = Theme.primaryText
        appName.textAlignment = .center
        appName.translatesAutoresizingMaskIntoConstraints = false
        gateView.addSubview(appName)

        let tagline = UILabel()
        tagline.text = L("Nghe nhạc YouTube Music")
        tagline.font = Theme.regular(16)
        tagline.textColor = Theme.secondaryText
        tagline.textAlignment = .center
        tagline.translatesAutoresizingMaskIntoConstraints = false
        gateView.addSubview(tagline)

        // Nút "Tiếp tục với Google" đúng brand: nền trắng, logo G 4 màu, chữ xám đậm.
        // Nền trắng cố định ở cả dark mode — đúng guideline của Google.
        let googleButton = UIButton(type: .system)
        googleButton.backgroundColor = .white
        googleButton.layer.cornerRadius = 10
        googleButton.layer.borderWidth = 0.5
        googleButton.layer.borderColor = UIColor(white: 0, alpha: 0.12).cgColor
        googleButton.addTarget(self, action: #selector(googleTapped), for: .touchUpInside)
        googleButton.translatesAutoresizingMaskIntoConstraints = false

        let gImage = UIImageView(image: Self.googleLogo())
        gImage.translatesAutoresizingMaskIntoConstraints = false
        googleButton.addSubview(gImage)

        let gText = UILabel()
        gText.text = L("Tiếp tục với Google")
        gText.font = .systemFont(ofSize: 16, weight: .medium)
        gText.textColor = UIColor(white: 0.24, alpha: 1) // #3C4043 của Google
        gText.translatesAutoresizingMaskIntoConstraints = false
        googleButton.addSubview(gText)
        gateView.addSubview(googleButton)

        let caption = UILabel()
        caption.text = L("Đăng nhập để YouTube nhận diện phiên — hết bị yêu cầu xác minh robot.")
        caption.font = Theme.regular(13)
        caption.textColor = Theme.secondaryText
        caption.textAlignment = .center
        caption.numberOfLines = 0
        caption.translatesAutoresizingMaskIntoConstraints = false
        gateView.addSubview(caption)

        let later = UIButton(type: .system)
        if GoogleAuth.hasCookies {
            later.setTitle(L("Đổi tài khoản Google"), for: .normal)
            later.addTarget(self, action: #selector(googleTapped), for: .touchUpInside)
        } else {
            later.setTitle(L("Để sau"), for: .normal)
            later.addTarget(self, action: #selector(laterTapped), for: .touchUpInside)
        }
        later.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        later.tintColor = Theme.accent
        later.translatesAutoresizingMaskIntoConstraints = false
        gateView.addSubview(later)

        NSLayoutConstraint.activate([
            logo.centerXAnchor.constraint(equalTo: gateView.centerXAnchor),
            logo.centerYAnchor.constraint(equalTo: gateView.centerYAnchor, constant: -190),
            logo.widthAnchor.constraint(equalToConstant: 96),
            logo.heightAnchor.constraint(equalToConstant: 96),
            appName.topAnchor.constraint(equalTo: logo.bottomAnchor, constant: 20),
            appName.centerXAnchor.constraint(equalTo: gateView.centerXAnchor),
            tagline.topAnchor.constraint(equalTo: appName.bottomAnchor, constant: 6),
            tagline.centerXAnchor.constraint(equalTo: gateView.centerXAnchor),
            googleButton.topAnchor.constraint(equalTo: tagline.bottomAnchor, constant: 48),
            googleButton.centerXAnchor.constraint(equalTo: gateView.centerXAnchor),
            googleButton.widthAnchor.constraint(equalToConstant: 300),
            googleButton.heightAnchor.constraint(equalToConstant: 52),
            gImage.leadingAnchor.constraint(equalTo: googleButton.leadingAnchor, constant: 16),
            gImage.centerYAnchor.constraint(equalTo: googleButton.centerYAnchor),
            gImage.widthAnchor.constraint(equalToConstant: 22),
            gImage.heightAnchor.constraint(equalToConstant: 22),
            gText.leadingAnchor.constraint(equalTo: gImage.trailingAnchor, constant: 12),
            gText.centerYAnchor.constraint(equalTo: googleButton.centerYAnchor),
            caption.topAnchor.constraint(equalTo: googleButton.bottomAnchor, constant: 14),
            caption.centerXAnchor.constraint(equalTo: gateView.centerXAnchor),
            caption.widthAnchor.constraint(equalTo: gateView.widthAnchor, constant: -64),
            later.topAnchor.constraint(equalTo: caption.bottomAnchor, constant: 24),
            later.centerXAnchor.constraint(equalTo: gateView.centerXAnchor)
        ])

        if GoogleAuth.hasCookies {
            let done = UILabel()
            done.text = L("Đã đăng nhập — YouTube sẽ không còn bắt xác minh robot.")
            done.font = Theme.semibold(14)
            done.textColor = Theme.accent
            done.textAlignment = .center
            done.numberOfLines = 0
            done.translatesAutoresizingMaskIntoConstraints = false
            gateView.addSubview(done)
            NSLayoutConstraint.activate([
                done.topAnchor.constraint(equalTo: later.bottomAnchor, constant: 16),
                done.centerXAnchor.constraint(equalTo: gateView.centerXAnchor),
                done.widthAnchor.constraint(equalTo: gateView.widthAnchor, constant: -48)
            ])

            let logout = UIButton(type: .system)
            logout.setTitle(L("Đăng xuất"), for: .normal)
            logout.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
            logout.tintColor = .systemRed
            logout.addTarget(self, action: #selector(logoutTapped), for: .touchUpInside)
            logout.translatesAutoresizingMaskIntoConstraints = false
            gateView.addSubview(logout)
            NSLayoutConstraint.activate([
                logout.topAnchor.constraint(equalTo: done.bottomAnchor, constant: 14),
                logout.centerXAnchor.constraint(equalTo: gateView.centerXAnchor)
            ])
        }
    }

    // MARK: - Flow đăng nhập

    /// Bấm "Tiếp tục với Google": ẩn màn chào, mở trang đăng nhập Google trong webview.
    @objc private func googleTapped() {
        webStarted = true
        gateView.isHidden = true
        webView.isHidden = false
        statusLabel.text = L("Đang mở trang đăng nhập Google…")
        webView.load(URLRequest(url: URL(string: Self.loginURL)!))
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.harvest() }
    }

    /// Hai giai đoạn: (1) thấy cookie phiên Google (SID trên .google.com) → tự load
    /// youtube.com nền để YouTube cấp cookie phiên; (2) thấy SAPISID/__Secure-PSID
    /// trên .youtube.com → lưu toàn bộ cookie rồi đóng.
    private func harvest() {
        webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
            guard let self = self, !self.finished, self.webStarted else { return }
            if !self.googlePhase {
                let googleIn = cookies.contains { c in
                    c.domain.contains("google.com") && (c.name == "SID" || c.name == "HSID" || c.name == "SSID")
                }
                guard googleIn else { return }
                self.googlePhase = true
                self.phaseStart = Date()
                self.statusLabel.text = L("Đang hoàn tất đăng nhập…")
                // YouTube phải "thấy" trình duyệt một lần để cấp cookie phiên —
                // load nền, user không cần đọc/làm gì trên trang này.
                self.webView.load(URLRequest(url: URL(string: Self.youtubeURL)!))
                return
            }
            let loggedIn = cookies.contains { c in
                c.domain.contains("youtube.com") &&
                (c.name == "SAPISID" || c.name == "__Secure-3PSID" || c.name == "__Secure-1PSID")
            }
            // Chờ YouTube cấp cookie; quá 15s vẫn chưa có thì đóng luôn (đã có phiên Google).
            if !loggedIn && Date().timeIntervalSince(self.phaseStart) < 15 { return }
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
        if GoogleAuth.hasCookies {
            // Đang đăng nhập: quay lại màn chào (trạng thái đã đăng nhập) thay vì đánh dấu bỏ qua.
            webView.isHidden = true
            webStarted = false
            pollTimer?.invalidate()
            gateView.isHidden = false
            statusLabel.text = L("Đăng nhập Google để YouTube nhận diện phiên — hết bị yêu cầu xác minh robot.")
            return
        }
        GoogleAuth.skipped = true
        dismiss(animated: true)
    }

    @objc private func closeTapped() {
        if webStarted && !GoogleAuth.hasCookies {
            // Đang giữa flow đăng nhập → quay lại màn chào.
            webView.isHidden = true
            webStarted = false
            pollTimer?.invalidate()
            gateView.isHidden = false
            statusLabel.text = L("Đăng nhập Google để YouTube nhận diện phiên — hết bị yêu cầu xác minh robot.")
        } else {
            dismiss(animated: true)
        }
    }

    @objc private func logoutTapped() {
        GoogleAuth.clear()
        webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
            for c in cookies { self.webView.configuration.websiteDataStore.httpCookieStore.delete(c) }
        }
        // Quay lại trạng thái khách: ẩn webview, hiện lại màn chào.
        webView.isHidden = true
        webStarted = false
        pollTimer?.invalidate()
        gateView.isHidden = false
        // Dựng lại màn chào cho trạng thái chưa đăng nhập.
        gateView.subviews.forEach { $0.removeFromSuperview() }
        buildGate()
        statusLabel.text = L("Đăng nhập Google để YouTube nhận diện phiên — hết bị yêu cầu xác minh robot.")
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { harvest() }
}
