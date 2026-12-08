import UIKit

/// Bốn nút tab tròn kính nổi rời nhau (không thanh liền): icon tự đổi màu theo nền phía sau,
/// tab đang chọn là vòng tròn đặc màu accent. Khi cuộn xuống các nút co lại thành một vòng tròn
/// duy nhất chỉ còn icon tab đang chọn; chạm vào để mở rộng lại.
final class FloatingTabBar: UIView {
    static let height: CGFloat = 58
    /// Đường kính mỗi nút tròn khi đang mở rộng.
    private static let circle: CGFloat = 52

    var onSelect: ((Int) -> Void)?
    var onTapWhileCollapsed: (() -> Void)?
    /// View nằm phía sau thanh, dùng để đo độ sáng nền.
    weak var backdrop: UIView?
    private(set) var selectedIndex = 0
    private(set) var collapsed = false

    private var circles: [UIView] = []       // nút tròn (UIControl) chứa kính + icon
    private var glims: [UIVisualEffectView] = []
    private var iconViews: [UIImageView] = []
    private var tints: [UIView] = []
    /// Báo khi giao diện đổi sáng/tối để nút tròn bên cạnh (Tìm kiếm) đổi theo.
    var onLookChanged: ((Bool) -> Void)?
    private let badge = UIView()
    private var lightBackdrop: Bool?

    init(icons: [UIImage], titles: [String] = []) {
        super.init(frame: .zero)
        for (i, icon) in icons.enumerated() {
            let button = UIControl()
            button.tag = i
            button.layer.shadowColor = UIColor.black.cgColor
            button.layer.shadowOpacity = 0.3
            button.layer.shadowRadius = 10
            button.layer.shadowOffset = CGSize(width: 0, height: 4)

            let glass = UIVisualEffectView(effect: GlassFX.initial)
            glass.clipsToBounds = true
            glass.isUserInteractionEnabled = false
            button.addSubview(glass)

            let tintView = UIView()
            tintView.isUserInteractionEnabled = false
            glass.contentView.addSubview(tintView)
            tints.append(tintView)

            let iv = UIImageView(image: icon.withRenderingMode(.alwaysTemplate))
            iv.contentMode = .center
            iv.isUserInteractionEnabled = false
            button.addSubview(iv)
            iconViews.append(iv)

            button.addTarget(self, action: #selector(tapped(_:)), for: .touchUpInside)
            button.addTarget(self, action: #selector(touchDown(_:)), for: .touchDown)
            addSubview(button)
            circles.append(button)
            glims.append(glass)
        }
        badge.backgroundColor = Theme.accent
        badge.layer.cornerRadius = 4.5
        badge.isHidden = true
        addSubview(badge)

        applyLook(light: !Theme.isDark, animated: false)
        NotificationCenter.default.addObserver(self, selector: #selector(accentChanged), name: .accentChanged, object: nil)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func accentChanged() {
        UIView.animate(withDuration: 0.5) {
            self.badge.backgroundColor = Theme.accent
            self.updateTints()
        }
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Bố cục

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutItems()
    }

    private func circleCenter(_ index: Int) -> CGPoint {
        let count = max(1, circles.count)
        if collapsed {
            return CGPoint(x: bounds.midX, y: bounds.midY)
        }
        let width = bounds.width / CGFloat(count)
        return CGPoint(x: width * CGFloat(index) + width / 2, y: bounds.midY)
    }

    private func layoutItems() {
        for (i, button) in circles.enumerated() {
            let d = collapsed ? bounds.height - 6 : FloatingTabBar.circle
            let size = CGSize(width: d, height: d)
            button.bounds = CGRect(origin: .zero, size: size)
            button.center = circleCenter(i)
            // Thu gọn: các nút chồng lên nhau, chỉ nút đang chọn còn hiện.
            button.alpha = collapsed && i != selectedIndex ? 0 : 1
            glims[i].frame = button.bounds
            glims[i].layer.cornerRadius = d / 2
            button.layer.shadowPath = UIBezierPath(ovalIn: button.bounds).cgPath
            tints[i].frame = glims[i].bounds
            iconViews[i].frame = button.bounds.insetBy(dx: d * 0.22, dy: d * 0.22)
            button.isUserInteractionEnabled = !collapsed || i == selectedIndex
        }
        if let last = circles.last {
            let d = collapsed ? bounds.height - 6 : FloatingTabBar.circle
            badge.frame = CGRect(x: last.center.x + d * 0.32, y: last.center.y - d * 0.36, width: 9, height: 9)
            badge.alpha = collapsed ? 0 : 1
        }
    }

    // MARK: - Giao diện sáng/tối theo nền

    private var inkColor: UIColor { return lightBackdrop == true ? UIColor(white: 0.08, alpha: 1) : UIColor.white }

    private func applyLook(light: Bool, animated: Bool) {
        lightBackdrop = light
        onLookChanged?(light)
        let changes = {
            for (i, glass) in self.glims.enumerated() {
                glass.effect = GlassFX.effect(light: light)
                glass.stripTint()
                // Bản tối: vòng kính xám nhẹ; bản sáng: trắng mờ.
                self.tints[i].backgroundColor = light ? UIColor(white: 1, alpha: 0.25) : UIColor(white: 0.04, alpha: 0.25)
            }
            self.updateTints()
        }
        if animated { UIView.animate(withDuration: 0.35, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState], animations: changes, completion: nil) } else { changes() }
    }

    private func updateTints() {
        for (i, button) in circles.enumerated() {
            let selected = i == selectedIndex
            // Tab đang chọn: vòng tròn đặc màu accent, icon trắng — khác hẳn kiểu "lens" của iOS.
            tints[i].backgroundColor = selected ? Theme.accent : (lightBackdrop == true ? UIColor(white: 1, alpha: 0.25) : UIColor(white: 0.04, alpha: 0.25))
            iconViews[i].tintColor = selected ? .white : inkColor.withAlphaComponent(0.85)
        }
    }

    /// Đo độ sáng phần nền ngay phía sau thanh; gọi định kỳ khi nội dung cuộn hoặc đổi tab.
    func adaptToBackdrop() {
        guard let host = backdrop, host.bounds.width > 0, bounds.width > 0, window != nil else { return }
        let rect = host.convert(bounds, from: self).intersection(host.bounds)
        guard rect.width > 1, rect.height > 1,
              let snap = host.resizableSnapshotView(from: rect, afterScreenUpdates: false, withCapInsets: .zero) else { return }
        let w = 24, h = 6
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        // Chỉ chụp đúng dải nằm sau thanh (bằng GPU) rồi thu nhỏ, thay vì vẽ lại cả màn hình.
        snap.frame = CGRect(origin: .zero, size: rect.size)
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: CGFloat(w) / rect.width, y: -CGFloat(h) / rect.height)
        UIGraphicsPushContext(ctx)
        snap.drawHierarchy(in: snap.bounds, afterScreenUpdates: false)
        UIGraphicsPopContext()
        var total: CGFloat = 0
        var alphaSum: CGFloat = 0
        for i in 0..<(w * h) {
            total += 0.299 * CGFloat(pixels[i * 4]) + 0.587 * CGFloat(pixels[i * 4 + 1]) + 0.114 * CGFloat(pixels[i * 4 + 2])
            alphaSum += CGFloat(pixels[i * 4 + 3])
        }
        // Chụp không được (ảnh trong suốt) thì đừng coi là "đen"; dùng chế độ giao diện của app.
        let luminance: CGFloat = alphaSum / CGFloat(w * h) / 255 < 0.5 ? (Theme.isDark ? 0 : 1) : total / CGFloat(w * h) / 255
        // Có độ trễ để không nhấp nháy quanh ngưỡng.
        let wantLight = lightBackdrop == true ? luminance > 0.52 : luminance > 0.64
        if wantLight != lightBackdrop { applyLook(light: wantLight, animated: true) }
    }

    func setBadge(visible: Bool) {
        if badge.isHidden == !visible { return }
        if visible {
            badge.isHidden = false
            badge.pop()
        } else {
            badge.isHidden = true
        }
    }

    // MARK: - Thu gọn khi cuộn

    func setCollapsed(_ value: Bool, animated: Bool) {
        guard value != collapsed else { return }
        collapsed = value
        let changes = { self.layoutItems() }
        if animated {
            // Chạy cùng nhịp với thay đổi bề rộng do ràng buộc ở bên ngoài.
            UIView.animate(withDuration: 0.38, delay: 0, usingSpringWithDamping: 0.92, initialSpringVelocity: 0.2,
                           options: [.allowUserInteraction, .beginFromCurrentState], animations: changes, completion: nil)
        } else {
            changes()
        }
    }

    // MARK: - Chọn tab

    func select(_ index: Int, animated: Bool) {
        guard index >= 0 && index < circles.count else { return }
        let changed = index != selectedIndex
        selectedIndex = index
        if collapsed {
            for (i, b) in circles.enumerated() { b.alpha = i == index ? 1 : 0 }
            circles[index].isUserInteractionEnabled = true
            updateTints()
            return
        }
        if animated {
            // Nảy nhẹ vòng tròn vừa chọn.
            if changed {
                let circle = circles[index]
                UIView.animate(withDuration: 0.4, delay: 0, usingSpringWithDamping: 0.55, initialSpringVelocity: 5,
                               options: [.allowUserInteraction, .beginFromCurrentState], animations: {
                    circle.transform = CGAffineTransform(scaleX: 1.12, y: 1.12)
                }, completion: { _ in
                    UIView.animate(withDuration: 0.4, delay: 0, usingSpringWithDamping: 0.6, initialSpringVelocity: 2,
                                   options: [.allowUserInteraction, .beginFromCurrentState], animations: {
                        circle.transform = .identity
                    }, completion: nil)
                })
            }
            UIView.animate(withDuration: 0.3) { self.updateTints() }
        } else {
            updateTints()
        }
    }

    @objc private func touchDown(_ sender: UIControl) {
        guard !collapsed else { return }
        UIView.animate(withDuration: 0.25, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState], animations: {
            sender.transform = CGAffineTransform(scaleX: 1.08, y: 1.08)
        }, completion: nil)
    }

    @objc private func tapped(_ sender: UIControl) {
        Haptics.tap()
        UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.6, initialSpringVelocity: 3,
                       options: [.allowUserInteraction, .beginFromCurrentState], animations: {
            sender.transform = .identity
        }, completion: nil)
        if collapsed {
            onTapWhileCollapsed?()
            return
        }
        if sender.tag == selectedIndex {
            // Chạm lại tab đang chọn: nảy mạnh hơn.
            UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.5, initialSpringVelocity: 6,
                           options: [.allowUserInteraction, .beginFromCurrentState], animations: {
                sender.transform = CGAffineTransform(scaleX: 1.15, y: 1.15)
            }, completion: { _ in
                UIView.animate(withDuration: 0.4, delay: 0, usingSpringWithDamping: 0.55, initialSpringVelocity: 3,
                               options: [.allowUserInteraction, .beginFromCurrentState], animations: {
                    sender.transform = .identity
                }, completion: nil)
            })
        }
        onSelect?(sender.tag)
    }
}
