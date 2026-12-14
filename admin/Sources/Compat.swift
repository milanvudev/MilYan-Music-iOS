import UIKit

/// iOS 12 không có màu dynamic của iOS 13 — shim tối giản cho admin app.
extension UIColor {
    static var milBackground: UIColor {
        if #available(iOS 13.0, *) { return .systemBackground }
        return .white
    }
    static var milLabel: UIColor {
        if #available(iOS 13.0, *) { return .label }
        return .black
    }
    static var milSecondaryLabel: UIColor {
        if #available(iOS 13.0, *) { return .secondaryLabel }
        return .gray
    }
    static var milRed: UIColor {
        if #available(iOS 13.0, *) { return .systemRed }
        return UIColor(red: 1.0, green: 0.23, blue: 0.19, alpha: 1)
    }
}
