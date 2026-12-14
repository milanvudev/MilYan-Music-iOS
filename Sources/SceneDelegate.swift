import UIKit

/// iOS 26+ bắt buộc app adopt UIScene lifecycle (app build bằng SDK mới mà không khai báo
/// scene manifest sẽ bị UIKit kill ngay khi mở). Mọi thiết lập cửa sổ nằm ở đây;
/// AppDelegate chỉ giữ các callback cấp ứng dụng.
@available(iOS 13.0, *)
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        Theme.applyWindowStyle(window)
        // Hiện logo ngay khung hình đầu tiên (khớp màn hình chờ của hệ thống); phần nặng dựng ngay sau đó.
        window.rootViewController = SplashHostController()
        SplashView.landing = true
        window.makeKeyAndVisible()
        self.window = window
        // Toast và các nơi khác vẫn đọc AppDelegate.window.
        (UIApplication.shared.delegate as? AppDelegate)?.window = window
        SplashView.show(on: window)
        DispatchQueue.main.async { [weak window] in
            guard let window = window else { return }
            _ = PlayerEngine.shared
            ScrobbleTracker.shared.start()
            window.rootViewController = RootViewController()
            window.rootViewController?.setNeedsStatusBarAppearanceUpdate()
            SplashView.bringToFront(in: window)
            AppNotice.shared.check()
        }
    }

    /// Chỉ màn hình đang phát được xoay ngang; mọi màn hình khác luôn dọc.
    func windowScene(_ windowScene: UIWindowScene,
                     supportedInterfaceOrientationsFor window: UIWindow) -> UIInterfaceOrientationMask {
        return OrientationPolicy.allowLandscape ? .allButUpsideDown : .portrait
    }
}
