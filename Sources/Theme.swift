import UIKit

/// Chế độ giao diện: theo hệ thống (iOS 13+; iOS 12 mặc định tối), sáng hoặc tối.
enum ThemeMode: Int {
    case system = 0
    case light = 1
    case dark = 2

    var title: String {
        switch self {
        case .system: return L("Tự động")
        case .light: return L("Sáng")
        case .dark: return L("Tối")
        }
    }
}

extension Notification.Name {
    static let themeChanged = Notification.Name("MochyiOSThemeChanged")
    static let accentChanged = Notification.Name("MochyiOSAccentChanged")
    static let lyricGlowChanged = Notification.Name("MochyiOSLyricGlowChanged")
}

/// Màu sắc và kiểu chữ. Màu đổi theo chế độ sáng/tối; khi đổi chế độ cả app được dựng lại (xem AppDelegate).
enum Theme {
    static let fallbackAccent = UIColor(red: 250.0 / 255.0, green: 45.0 / 255.0, blue: 72.0 / 255.0, alpha: 1)
    private(set) static var songAccent: UIColor?

    /// Bảng màu nhấn chọn trong Cài đặt — tương đương "custom theme" của Spicetify nhưng là màu đặc cho giao diện native.
    static let accentPalette: [(name: String, hex: String)] = [
        ("Mặc định", "FA2D48"),
        ("Xanh lá", "1DB954"),
        ("Tím", "8E24AA"),
        ("Cam", "FF6D00"),
        ("Hồng", "E91E63"),
        ("Xanh dương", "1E88E5"),
        ("Vàng", "F9A825"),
        ("Ngọc lam", "00ACC1"),
        ("Chàm", "3949AB")
    ]

    static func color(hex: String) -> UIColor? {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        return UIColor(red: CGFloat((v >> 16) & 0xFF) / 255.0,
                       green: CGFloat((v >> 8) & 0xFF) / 255.0,
                       blue: CGFloat(v & 0xFF) / 255.0, alpha: 1)
    }

    /// Màu nhấn nền: kiểu Apple Music/Airy thì đỏ #FA2D48 của mockup, không thì màu tự chọn trong Cài đặt/mặc định.
    static var defaultAccent: UIColor {
        if UIStyle.appleMusic {
            return fallbackAccent   // #FA2D48 — accent của Airy Glass
        }
        let hex = AppSettings.customAccentHex
        if !hex.isEmpty, let c = color(hex: hex) { return c }
        return fallbackAccent
    }

    /// Màu nhấn: theo ảnh bìa bài đang phát (nếu bật trong Cài đặt), không thì màu đã chọn/mặc định.
    static var accent: UIColor {
        if AppSettings.dynamicAccent, let c = songAccent { return c }
        return defaultAccent
    }

    /// Lấy tông màu của bìa nhưng giữ đủ đậm và sáng để không bị chìm (bìa xám/đen trắng thì dùng màu mặc định).
    static func updateSongAccent(from image: UIImage?) {
        var color: UIColor?
        if let image = image, let avg = image.averageColor() {
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            avg.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            if s >= 0.14 {
                let sat = max(0.62, min(1, s * 1.15))
                let bright: CGFloat = isDark ? 0.96 : 0.78
                color = UIColor(hue: h, saturation: sat, brightness: bright, alpha: 1)
            }
        }
        songAccent = color
        NotificationCenter.default.post(name: .accentChanged, object: nil)
    }

    static var mode: ThemeMode {
        get { return ThemeMode(rawValue: UserDefaults.standard.integer(forKey: "ui.theme")) ?? .system }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "ui.theme") }
    }

    static var systemIsDark: Bool {
        if #available(iOS 13.0, *) {
            return UIScreen.main.traitCollection.userInterfaceStyle == .dark
        }
        return true
    }

    static var isDark: Bool {
        switch mode {
        case .light: return false
        case .dark: return true
        case .system: return systemIsDark
        }
    }

    private static func pick(_ dark: UIColor, _ light: UIColor) -> UIColor {
        return isDark ? dark : light
    }

    // Bảng màu "Airy Glass": sáng theo đúng mockup (#F1F2F6 / #FAFAFC / #16161A / #777781),
    // tối là bản airy-dark cùng tông (navy-đen thay vì đen tuyền).
    static var background: UIColor { return pick(UIColor(red: 0x0F/255, green: 0x0F/255, blue: 0x14/255, alpha: 1), UIColor(red: 0xF1/255, green: 0xF2/255, blue: 0xF6/255, alpha: 1)) }
    static var groupedBackground: UIColor { return pick(UIColor(red: 0x0F/255, green: 0x0F/255, blue: 0x14/255, alpha: 1), UIColor(red: 0xE9/255, green: 0xEA/255, blue: 0xF0/255, alpha: 1)) }
    static var cellBackground: UIColor { return pick(UIColor(red: 0x16/255, green: 0x16/255, blue: 0x1D/255, alpha: 1), UIColor(red: 0xFA/255, green: 0xFA/255, blue: 0xFC/255, alpha: 1)) }
    static var card: UIColor { return pick(UIColor(red: 0x1C/255, green: 0x1C/255, blue: 0x24/255, alpha: 1), UIColor(red: 0xFA/255, green: 0xFA/255, blue: 0xFC/255, alpha: 1)) }
    static var primaryText: UIColor { return pick(UIColor(red: 0xF4/255, green: 0xF4/255, blue: 0xF7/255, alpha: 1), UIColor(red: 0x16/255, green: 0x16/255, blue: 0x1A/255, alpha: 1)) }
    static var secondaryText: UIColor { return pick(UIColor(red: 0x9C/255, green: 0x9C/255, blue: 0xA8/255, alpha: 1), UIColor(red: 0x77/255, green: 0x77/255, blue: 0x81/255, alpha: 1)) }
    static var separator: UIColor { return pick(UIColor(white: 1.0, alpha: 0.10), UIColor(white: 0.0, alpha: 0.10)) }
    static var placeholder: UIColor { return pick(UIColor(red: 0x23/255, green: 0x23/255, blue: 0x2C/255, alpha: 1), UIColor(red: 0xE3/255, green: 0xE4/255, blue: 0xEA/255, alpha: 1)) }
    static var chip: UIColor { return pick(UIColor(white: 1.0, alpha: 0.08), UIColor(white: 0.0, alpha: 0.06)) }
    /// Mảng chọn hàng phẳng kiểu Apple Music (nhạt hơn `chip`).
    static var selectionFill: UIColor { return pick(UIColor(white: 1.0, alpha: 0.06), UIColor(white: 0.0, alpha: 0.05)) }
    static var blurStyle: UIBlurEffect.Style { return isDark ? .dark : .extraLight }
    static var statusBarStyle: UIStatusBarStyle {
        if isDark { return .lightContent }
        if #available(iOS 13.0, *) { return .darkContent }
        return .default
    }

    // MARK: - Tokens bố cục (thang 4pt, bo góc theo kiểu Apple Music)

    enum Space {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }

    enum Radius {
        /// Bo góc ảnh bìa nhỏ trong danh sách bài hát.
        static let artwork: CGFloat = 6
        /// Bo góc thẻ/nút nổi.
        static let card: CGFloat = 12
        /// Bo góc màn hình phụ (sheet, now playing).
        static let sheet: CGFloat = 20
        /// Nút tròn (play, quay lại…).
        static let circle: CGFloat = 999
    }

    /// Chiều cao hàng bài hát chuẩn Apple Music.
    static let rowHeight: CGFloat = 56
    /// Cỡ ảnh bìa trong hàng bài hát.
    static let rowArtwork: CGFloat = 46

    /// Kiểu Apple Music dùng SF Bold cho tiêu đề lớn (không dùng Black như kiểu MilYan).
    static func heavy(_ size: CGFloat) -> UIFont {
        return UIFont.systemFont(ofSize: size, weight: UIStyle.appleMusic ? .bold : .heavy)
    }
    static func bold(_ size: CGFloat) -> UIFont { return UIFont.systemFont(ofSize: size, weight: .bold) }
    static func semibold(_ size: CGFloat) -> UIFont { return UIFont.systemFont(ofSize: size, weight: .semibold) }
    static func regular(_ size: CGFloat) -> UIFont { return UIFont.systemFont(ofSize: size, weight: .regular) }
    static func medium(_ size: CGFloat) -> UIFont { return UIFont.systemFont(ofSize: size, weight: .medium) }

    // MARK: - Áp dụng cho các thành phần hệ thống

    static func applyWindowStyle(_ window: UIWindow?) {
        guard let window = window else { return }
        if #available(iOS 13.0, *) {
            switch mode {
            case .system: window.overrideUserInterfaceStyle = .unspecified
            case .light: window.overrideUserInterfaceStyle = .light
            case .dark: window.overrideUserInterfaceStyle = .dark
            }
        }
        window.backgroundColor = background
    }

    static func style(navigationBar bar: UINavigationBar) {
        bar.barStyle = isDark ? .black : .default
        bar.isTranslucent = true
        bar.setBackgroundImage(UIImage(), for: .default)
        bar.shadowImage = UIImage()
        bar.backgroundColor = UIColor.clear
        bar.barTintColor = nil
        bar.tintColor = accent
        bar.titleTextAttributes = [.foregroundColor: primaryText]
        bar.largeTitleTextAttributes = [.foregroundColor: primaryText, .font: heavy(34)]
        if #available(iOS 13.0, *) {
            let a = UINavigationBarAppearance()
            a.configureWithTransparentBackground()
            a.titleTextAttributes = [.foregroundColor: primaryText]
            a.largeTitleTextAttributes = [.foregroundColor: primaryText, .font: heavy(34)]
            bar.standardAppearance = a
            bar.scrollEdgeAppearance = a
            bar.compactAppearance = a
        }
    }

    static func style(searchBar bar: UISearchBar) {
        bar.barStyle = isDark ? .black : .default
        bar.keyboardAppearance = isDark ? .dark : .light
        bar.tintColor = accent
    }

    static func style(cell: UITableViewCell, grouped: Bool) {
        cell.backgroundColor = grouped ? cellBackground : background
        cell.textLabel?.textColor = primaryText
        cell.detailTextLabel?.textColor = secondaryText
        cell.selectedBackgroundView = selectionView()
    }

    static func spinnerStyle() -> UIActivityIndicatorView.Style {
        return isDark ? .white : .gray
    }
}

/// Định dạng giây thành "m:ss".
func formatTime(_ seconds: Double) -> String {
    guard seconds.isFinite && seconds >= 0 else { return "0:00" }
    let total = Int(seconds)
    return String(format: "%d:%02d", total / 60, total % 60)
}
