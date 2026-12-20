// MilYan — trình nghe nhạc cho iOS 12 trở lên (jailbreak rootful hoặc sideload).
//
// Nguồn gốc: đây là bản viết lại bằng Swift/UIKit, dựa trên ý tưởng, luồng gọi YouTube Music và
// bộ thông số client của Mochy Music (https://github.com/realidkroo/mochy-music, GPL-3.0) do realidkroo làm.
// Mochy Music lại phát triển từ ViviMusic và Metrolist. Dự án này giữ nguyên giấy phép GPL-3.0
// và tri ân các tác giả đó; xem thêm NOTICE ở thư mục gốc.

import UIKit
import AVFAudio

@UIApplicationMain
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        PressFX.install()
        AppleHaptics.start()
        Haptics.prepare()
        // Dọn Live Activity cũ sót trên Dynamic Island — app giờ chỉ dùng
        // Now Playing của hệ thống, không còn Live Activity riêng.
        LiveActivity.sync(song: nil, isPlaying: false, elapsed: 0, duration: 0)
        if #unavailable(iOS 13.0) {
            // iOS 12 không có scene lifecycle: tự tạo window như cũ.
            let window = UIWindow(frame: UIScreen.main.bounds)
            Theme.applyWindowStyle(window)
            window.rootViewController = SplashHostController()
            window.makeKeyAndVisible()
            self.window = window
            SplashView.show(on: window)
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self = self, let window = window else { return }
                _ = PlayerEngine.shared
                ScrobbleTracker.shared.start()
                window.rootViewController = RootViewController()
                window.rootViewController?.setNeedsStatusBarAppearanceUpdate()
                SplashView.bringToFront(in: window)
                _ = self
            }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(themeChanged),
                                               name: .themeChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(audioRouteChanged(_:)),
                                               name: AVAudioSession.routeChangeNotification, object: nil)
        return true
    }

    /// Rung nhẹ khi cắm/rút tai nghe hoặc Bluetooth kết nối/ngắt — phản hồi xúc giác kiểu munim-haptics.
    @objc private func audioRouteChanged(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else { return }
        switch reason {
        case .newDeviceAvailable, .oldDeviceUnavailable:
            break
        default:
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            Haptics.medium()
            Haptics.success()
        }
    }

    /// Chỉ màn hình đang phát được xoay ngang; mọi màn hình khác luôn dọc.
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        return OrientationPolicy.allowLandscape ? .allButUpsideDown : .portrait
    }

    /// Đổi sáng/tối: giao diện mới "phóng" từ giữa màn hình ra bốn phía (vòng tròn mở dần),
    /// giữ nguyên tab đang mở. Nếu không chụp được ảnh thì lùi về mờ dần như cũ.
    @objc private func themeChanged() {
        guard let window = window else { return }
        let index = (window.rootViewController as? RootViewController)?.selectedIndex ?? 0
        Theme.applyWindowStyle(window)
        guard let snapshot = window.snapshotView(afterScreenUpdates: false) else {
            UIView.transition(with: window, duration: 0.45, options: [.transitionCrossDissolve, .allowAnimatedContent], animations: {
                window.rootViewController = RootViewController(selectedIndex: index)
            }, completion: nil)
            return
        }
        window.addSubview(snapshot)
        window.rootViewController = RootViewController(selectedIndex: index)
        window.rootViewController?.setNeedsStatusBarAppearanceUpdate()

        // Mặt nạ "even-odd": toàn màn hình trừ một lỗ tròn ở giữa; lỗ lớn dần → giao diện mới lộ ra từ tâm.
        let bounds = window.bounds
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let maxRadius = hypot(bounds.width, bounds.height) * 0.75
        func maskPath(_ radius: CGFloat) -> CGPath {
            let path = UIBezierPath(rect: bounds)
            path.append(UIBezierPath(ovalIn: CGRect(x: center.x - radius, y: center.y - radius,
                                                    width: radius * 2, height: radius * 2)))
            path.usesEvenOddFillRule = true
            return path.cgPath
        }
        let mask = CAShapeLayer()
        mask.fillRule = .evenOdd
        mask.path = maskPath(2)
        snapshot.layer.mask = mask
        let grow = CABasicAnimation(keyPath: "path")
        grow.fromValue = maskPath(2)
        grow.toValue = maskPath(maxRadius)
        grow.duration = 0.55
        grow.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        grow.fillMode = .forwards
        grow.isRemovedOnCompletion = false
        mask.add(grow, forKey: "grow")
        // Thêm hiệu ứng mờ dần để mượt hơn
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1.0
        fade.toValue = 0.0
        fade.duration = 0.55
        fade.beginTime = CACurrentMediaTime() + 0.1
        fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        snapshot.layer.add(fade, forKey: "fade")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            snapshot.layer.mask = nil
            snapshot.removeFromSuperview()
        }
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        PlayerEngine.shared.persistQueue()
        PlayLog.shared.flush()
    }

    func applicationDidBecomeActive(_ application: UIApplication) {
        Haptics.prepare()
        MusicHapticsSettings.refresh()   // engine rung có thể đã bị hệ thống dừng lúc xuống nền
        BackupManager.autoBackupIfNeeded()
        // App vừa cài lại: UserDefaults trống → lấy bookmark sao lưu từ Keychain về
        // (và chép bookmark cũ sang Keychain một lần cho bản chưa từng lưu ở đó).
        AutoBackup.recoverBookmarkIfNeeded()
        // Khôi phục một lần sau khi cài lại app từ bản sao lưu trong Tệp (nếu có).
        AutoBackup.restoreIfNeeded()
        // Đẩy bản sao lưu mới nhất ra file trong Tệp (tự throttle 60s).
        AutoBackup.sync()
    }
}

enum OrientationPolicy {
    /// Bật khi màn hình đang phát hiện ra.
    static var allowLandscape = false
}
