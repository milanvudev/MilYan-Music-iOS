import UIKit

extension Notification.Name {
    /// Trang chủ đã tải xong lần đầu (có hoặc không có dữ liệu).
    static let homeLoaded = Notification.Name("MochyHomeLoaded")
}

/// Khung tạm trong lúc dựng giao diện thật: nền trùng màn hình chờ, thanh trạng thái sáng.
final class SplashHostController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = SplashView.background
    }
    override var preferredStatusBarStyle: UIStatusBarStyle { return .lightContent }
}

/// Màn khởi động kiểu mới: logo nảy to từ nhỏ bằng spring, tên app hiện dần bên dưới;
/// khi Trang chủ tải xong (hoặc quá ~1.4s) cả splash thu nhỏ nhẹ rồi mờ đi —
/// cảm giác "thu vào" thay vì logo bay đi như bản cũ.
final class SplashView: UIView {
    static let background = UIColor(red: 29.0 / 255.0, green: 29.0 / 255.0, blue: 29.0 / 255.0, alpha: 1)   // trùng màn hình chờ
    private static weak var current: SplashView?

    private let logo = UIImageView()
    private let nameLabel = UILabel()
    private var homeReady = false
    private var finishing = false

    static func logoImage() -> UIImage? { return UIImage(named: "MilYanLogo") }

    static func show(on window: UIWindow) {
        let v = SplashView(frame: window.bounds)
        v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.addSubview(v)
        current = v
        v.begin()
    }

    static func bringToFront(in window: UIWindow) {
        if let v = current { window.bringSubviewToFront(v) }
    }

    /// Nếu có lỗi bất ngờ, đảm bảo màn khởi động không kẹt lại.
    static func abort() {
        current?.removeFromSuperview()
    }

    private func begin() {
        backgroundColor = SplashView.background
        let c = CGPoint(x: bounds.midX, y: bounds.midY - 30)

        logo.image = SplashView.logoImage() ?? Icons.music(64)
        logo.contentMode = .scaleAspectFit
        logo.bounds = CGRect(x: 0, y: 0, width: 96, height: 96)
        logo.center = c
        logo.transform = CGAffineTransform(scaleX: 0.3, y: 0.3)
        logo.alpha = 0
        addSubview(logo)

        nameLabel.text = "MilYan"
        nameLabel.font = Theme.bold(20)
        nameLabel.textColor = UIColor(white: 1, alpha: 0.85)
        nameLabel.sizeToFit()
        nameLabel.center = CGPoint(x: bounds.midX, y: c.y + 96)
        nameLabel.alpha = 0
        addSubview(nameLabel)

        NotificationCenter.default.addObserver(self, selector: #selector(homeLoaded), name: .homeLoaded, object: nil)

        // Logo nảy to từ 30% → 100% với độ nảy nhẹ (spring), tên app mờ dần theo sau.
        let spring = CASpringAnimation(keyPath: "transform.scale")
        spring.fromValue = 0.3
        spring.toValue = 1
        spring.mass = 0.9
        spring.stiffness = 220
        spring.damping = 13
        spring.duration = spring.settlingDuration
        logo.layer.add(spring, forKey: "pop")
        UIView.animate(withDuration: 0.5, delay: 0.15, options: [.curveEaseOut]) {
            self.logo.alpha = 1
            self.nameLabel.alpha = 1
        }

        // Chờ Trang chủ sẵn sàng; chậm nhất ~1.4s kể từ lúc hiện.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in self?.tryFinish() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in self?.finish() }   // chờ tối đa 4 giây
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func homeLoaded() {
        homeReady = true
        tryFinish()
    }

    private func tryFinish() {
        guard !finishing, homeReady else { return }
        finish()
    }

    /// Thu nhỏ nhẹ + mờ dần toàn bộ splash → lộ giao diện chính từ từ.
    private func finish() {
        guard !finishing else { return }
        finishing = true
        guard window != nil else { SplashView.abort(); return }
        let shrink = CABasicAnimation(keyPath: "transform.scale")
        shrink.fromValue = 1
        shrink.toValue = 1.06
        shrink.duration = 0.35
        shrink.timingFunction = CAMediaTimingFunction(name: .easeIn)
        layer.add(shrink, forKey: "shrink")
        UIView.animate(withDuration: 0.35, delay: 0.05, options: [.curveEaseIn], animations: {
            self.alpha = 0
        }, completion: { _ in
            self.removeFromSuperview()
        })
    }
}
