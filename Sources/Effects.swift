import UIKit
import AVFoundation

// MARK: - Hiệu ứng nhấn bật toàn cục
//
// Mọi UIControl (nút, biểu tượng bấm được…) khi chạm xuống sẽ co lại rồi nảy về bằng lò xo.
// Các nút đã có hiệu ứng riêng (nút kính, nút phát, ô danh sách…) được loại trừ để không giằng transform.

enum PressFX {
    private static var installed = false
    private static var originalKey: UInt8 = 0

    private final class WeakRef {
        weak var view: UIView?
        init(_ view: UIView) { self.view = view }
    }
    private static var pressed: [ObjectIdentifier: WeakRef] = [:]

    static func install() {
        guard !installed else { return }
        installed = true
        let cls: AnyClass = UIWindow.self
        guard let original = class_getInstanceMethod(cls, #selector(UIWindow.sendEvent(_:))),
              let swizzled = class_getInstanceMethod(cls, #selector(UIWindow.pressfx_sendEvent(_:))) else { return }
        method_exchangeImplementations(original, swizzled)
    }

    /// View gần nhất có thể nhận hiệu ứng nhấn: leo lên chuỗi superview để bắt cả icon nằm trong nút.
    private static func eligible(_ view: UIView?) -> UIView? {
        var current = view
        var hops = 0
        while let v = current, hops < 6 {
            if v is UITableViewCell || v is UICollectionViewCell { return nil }
            if v is UIControl {
                if v is UISlider || v is UISwitch || v is UISegmentedControl || v is UITextField
                    || v is UIStepper || v is UIPageControl || v is M3Switch { return nil }
                // Các nút đã tự quản transform (hiệu ứng kính / elastic) thì bỏ qua.
                if v is PressableButton || v is ControlButton || v is GlassCircleButton || v is GlassPillButton { return nil }
                if v.pressFXDisabled { return nil }
                return v
            }
            current = v.superview
            hops += 1
        }
        return nil
    }

    static func bounce(_ view: UIView?) {
        guard let target = eligible(view) else { return }
        let id = ObjectIdentifier(target)
        if pressed[id]?.view === target { return }
        pressed[id] = WeakRef(target)
        let original = target.transform
        objc_setAssociatedObject(target, &originalKey, NSValue(cgAffineTransform: original), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        let scaled = original.concatenating(CGAffineTransform(scaleX: 0.9, y: 0.9))
        UIView.animate(withDuration: 0.16, delay: 0, usingSpringWithDamping: 0.55, initialSpringVelocity: 8,
                       options: [.allowUserInteraction, .beginFromCurrentState], animations: {
            target.transform = scaled
        }, completion: nil)
    }

    /// Trả tất cả view đang giữ về transform ban đầu (khi ngón tay nhấc lên / huỷ).
    static func releaseAll() {
        let items = pressed
        pressed.removeAll()
        for (_, ref) in items {
            guard let v = ref.view else { continue }
            let stored = objc_getAssociatedObject(v, &originalKey) as? NSValue
            let original = stored?.cgAffineTransformValue ?? .identity
            objc_setAssociatedObject(v, &originalKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            UIView.animate(withDuration: 0.4, delay: 0, usingSpringWithDamping: 0.5, initialSpringVelocity: 7,
                           options: [.allowUserInteraction, .beginFromCurrentState], animations: {
                v.transform = original
            }, completion: nil)
        }
    }
}

extension UIWindow {
    @objc func pressfx_sendEvent(_ event: UIEvent) {
        pressfx_sendEvent(event)
        guard let touches = event.allTouches else { return }
        for touch in touches {
            switch touch.phase {
            case .began:
                PressFX.bounce(touch.view)
            case .ended, .cancelled:
                PressFX.releaseAll()
            default:
                break
            }
        }
    }
}

/// Key cho cờ opt-out của hiệu ứng nhấn (địa chỉ hằng định suốt vòng đời app).
private var pressFXDisabledKey: UInt8 = 0

extension UIView {
    /// Đánh dấu view (và các control con) không nhận hiệu ứng nhấn bật toàn cục.
    var pressFXDisabled: Bool {
        get {
            return objc_getAssociatedObject(self, &pressFXDisabledKey) as? Bool ?? false
        }
        set {
            objc_setAssociatedObject(self, &pressFXDisabledKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
    }
}

// MARK: - Panel kính chữ nhật (liquid glass)

/// Khung kính mờ hình chữ nhật: blur + lớp phủ + viền kính, tự đổi theo sáng/tối.
/// Dùng cho các tấm/bảng trượt (danh mục, credit…) — khác GlassBackdrop vốn chỉ làm viên thuốc bo tròn.
final class GlassPanel: UIView {
    var cornerRadius: CGFloat = 26 {
        didSet { setNeedsLayout() }
    }
    /// Chỉ bo một số góc (ví dụ tấm trượt chỉ bo hai góc trên).
    var maskedCorners: CACornerMask = [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner] {
        didSet { setNeedsLayout() }
    }

    private let blur = UIVisualEffectView(effect: GlassFX.initial)
    private let tint = UIView()
    private let rim = CAGradientLayer()
    private let rimMask = CAShapeLayer()
    private let edge = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = true
        clipsToBounds = true
        blur.clipsToBounds = true
        blur.isUserInteractionEnabled = false
        addSubview(blur)
        tint.isUserInteractionEnabled = false
        blur.contentView.addSubview(tint)
        rim.startPoint = CGPoint(x: 0.5, y: 0)
        rim.endPoint = CGPoint(x: 0.5, y: 1)
        rimMask.fillColor = UIColor.clear.cgColor
        rimMask.strokeColor = UIColor.black.cgColor
        rimMask.lineWidth = 0.8
        rim.mask = rimMask
        layer.addSublayer(rim)
        layer.addSublayer(edge)
        setLook(light: !Theme.isDark)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) chưa được hỗ trợ") }

    func setLook(light: Bool) {
        // Tôn trọng cài đặt kính: tắt → bỏ lớp blur; mức độ → nhân vào tint/viền.
        blur.effect = GlassSettings.enabled ? GlassFX.effect(light: light) : nil
        let k = CGFloat(GlassSettings.intensity)
        rim.opacity = Float(k)
        edge.opacity = Float(k)
        if GlassFX.isNativeGlass {
            tint.backgroundColor = UIColor(white: 1, alpha: (light ? 0.05 : 0.03) * k)
            rim.isHidden = true
            edge.isHidden = true
        } else {
            tint.backgroundColor = (light ? UIColor(white: 1, alpha: 0.30) : UIColor(white: 1, alpha: 0.10)).withAlphaComponent(k)
            rim.isHidden = false
            edge.isHidden = false
            GlassRim.apply(rim: rim, edge: edge, light: light)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = cornerRadius
        if #available(iOS 11.0, *) {
            layer.maskedCorners = maskedCorners
            blur.layer.maskedCorners = maskedCorners
        }
        blur.frame = bounds
        blur.layer.cornerRadius = cornerRadius
        tint.frame = blur.bounds
        let path = UIBezierPath(roundedRect: bounds.insetBy(dx: 0.4, dy: 0.4), cornerRadius: cornerRadius)
        rim.frame = bounds
        rimMask.path = path.cgPath
        GlassRim.layoutEdge(edge, bounds: bounds, radius: cornerRadius)
    }
}

/// Nền kính của một hàng danh sách: thẻ kính bo góc nằm trong lề, dùng làm backgroundView của UITableViewCell.
final class GlassRowBackdrop: UIView {
    private let panel = GlassPanel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        panel.cornerRadius = 16
        panel.isUserInteractionEnabled = false
        panel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(panel)
        NSLayoutConstraint.activate([
            panel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            panel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            panel.topAnchor.constraint(equalTo: topAnchor, constant: 3),
            panel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) chưa được hỗ trợ") }
}

// MARK: - Gợn sóng chạm mặt nước

/// Lớp phủ vẽ các vòng gợn khi ngón tay chạm/kéo nhẹ trên bề mặt — như chạm mặt nước, mờ và nhẹ.
final class WaterRippleView: UIView {
    private var origin = CGPoint.zero
    private var lastRipple = CGPoint.zero
    private var lastRippleAt = Date.distantPast
    private var rippling = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) chưa được hỗ trợ") }

    @objc func handle(_ g: UILongPressGestureRecognizer) {
        let p = g.location(in: self)
        switch g.state {
        case .began:
            origin = p
            lastRipple = p
            lastRippleAt = Date()
            rippling = true
            spawn(at: p)
        case .changed:
            // Kéo xa quá (cuộn/ vuốt) thì ngừng gợn — chỉ "chạm nước" khi giữ gần một điểm.
            guard rippling, hypot(p.x - origin.x, p.y - origin.y) < 16 else { return }
            if hypot(p.x - lastRipple.x, p.y - lastRipple.y) > 20,
               Date().timeIntervalSince(lastRippleAt) > 0.05 {
                lastRipple = p
                lastRippleAt = Date()
                spawn(at: p)
            }
        case .ended, .cancelled, .failed:
            rippling = false
        default:
            break
        }
    }

    private func spawn(at point: CGPoint) {
        // Dọn lớp cũ nếu quá nhiều.
        while layer.sublayers?.count ?? 0 > 32 {
            layer.sublayers?.first?.removeFromSuperlayer()
        }
        let accent = Theme.accent
        // Tạo 3 vòng sóng: vòng trong đặc, vòng giữa mờ, vòng ngoài rất mờ — giống tay chạm mặt nước.
        let rings: [(CGFloat, CGFloat, CGFloat)] = [
            (6, 0.55, 0.85),   // (bán kính, alpha, thời gian)
            (14, 0.35, 1.0),
            (24, 0.18, 1.15)
        ]
        for (i, (radius, alpha, duration)) in rings.enumerated() {
            let shape = CAShapeLayer()
            shape.bounds = CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2)
            shape.position = point
            // Oval méo nhẹ để giống sóng nước thật (không phải vòng tròn hoàn hảo).
            let path = UIBezierPath(ovalIn: shape.bounds)
            path.apply(CGAffineTransform(rotationAngle: CGFloat(i) * 0.15))
            shape.path = path.cgPath
            shape.fillColor = UIColor.clear.cgColor
            shape.strokeColor = i == 0 ? UIColor(white: 1, alpha: alpha * 0.8).cgColor : accent.withAlphaComponent(alpha).cgColor
            shape.lineWidth = i == 0 ? 1.2 : 1.0
            layer.addSublayer(shape)

            // Scale toả ra + opacity mờ dần.
            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = 0.3
            scale.toValue = 1.0
            scale.duration = duration
            scale.timingFunction = CAMediaTimingFunction(name: .easeOut)
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0
            fade.duration = duration
            fade.timingFunction = CAMediaTimingFunction(name: .easeIn)
            shape.add(scale, forKey: "grow")
            shape.add(fade, forKey: "fade")
            DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.1) { [weak shape] in
                shape?.removeFromSuperlayer()
            }
        }
    }
}

extension WaterRippleView: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { return true }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool { return true }
}

/// Gắn hiệu ứng gợn nước lên một view: chạm hoặc giữ ngón tay trên mặt hình sẽ toả vòng gợn mềm.
enum WaterRippleFX {
    static func attach(to host: UIView) {
        let overlay = WaterRippleView(frame: host.bounds)
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.addSubview(overlay)
        let press = UILongPressGestureRecognizer(target: overlay, action: #selector(WaterRippleView.handle(_:)))
        press.minimumPressDuration = 0
        press.allowableMovement = 10_000
        press.cancelsTouchesInView = false
        press.delaysTouchesBegan = false
        press.delaysTouchesEnded = false
        press.delegate = overlay
        host.addGestureRecognizer(press)
    }
}

// MARK: - Màu phát sáng lời bài hát (tuỳ chỉnh được)

enum LyricGlow {
    /// (tên, màu; nil = theo màu nhấn của bài đang phát)
    static let options: [(String, UIColor?)] = [
        ("Theo màu nhấn", nil),
        ("Trắng", UIColor.white),
        ("Hồng", UIColor(red: 1.0, green: 0.35, blue: 0.55, alpha: 1)),
        ("Tím", UIColor(red: 0.62, green: 0.45, blue: 1.0, alpha: 1)),
        ("Xanh dương", UIColor(red: 0.25, green: 0.65, blue: 1.0, alpha: 1)),
        ("Vàng", UIColor(red: 1.0, green: 0.8, blue: 0.25, alpha: 1)),
        ("Xanh lá", UIColor(red: 0.35, green: 0.9, blue: 0.55, alpha: 1))
    ]

    static var index: Int {
        get {
            let d = UserDefaults.standard
            return d.object(forKey: "lyrics.glow") == nil ? 0 : min(max(d.integer(forKey: "lyrics.glow"), 0), options.count - 1)
        }
        set { UserDefaults.standard.set(min(max(newValue, 0), options.count - 1), forKey: "lyrics.glow") }
    }

    static var title: String { return options[index].0 }

    /// Màu vầng sáng.
    static var color: UIColor {
        return options[index].1 ?? Theme.accent
    }

    /// Màu chữ đang hát: pha màu phát sáng với trắng để vẫn đọc rõ.
    static var textColor: UIColor {
        return color.mixed(with: .white, amount: 0.45)
    }
}

// MARK: - Tấm "Danh mục" (liquid glass)

/// Bảng danh mục trượt từ đáy: các danh sách đang có trên trang chủ + các thể loại nhạc để tìm nhanh.
/// Một mục danh sách trên trang chủ (tên + ảnh bìa đầu tiên) để hiện trong tấm Danh mục.
struct CategoryShelfItem {
    let title: String
    let image: URL?
}

/// Bảng danh mục trượt từ đáy: các danh sách đang có trên trang chủ (kèm ảnh minh hoạ)
/// + các thể loại nhạc (ô màu + emoji) để tìm nhanh.
final class CategorySheetViewController: UIViewController {
    var shelfItems: [CategoryShelfItem] = []
    var onShelf: ((String) -> Void)?

    private let dim = UIView()
    private let panel = GlassPanel()
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    /// Hành động chạy sau khi tấm trượt đã đóng hẳn (đẩy màn hình / cuộn trang) — tránh chồng hiệu ứng.
    private var pendingAction: (() -> Void)?

    static func present(from host: UIViewController, shelfItems: [CategoryShelfItem],
                        onShelf: @escaping (String) -> Void) {
        let vc = CategorySheetViewController()
        vc.shelfItems = shelfItems
        vc.onShelf = onShelf
        vc.modalPresentationStyle = .overFullScreen
        host.present(vc, animated: false, completion: nil)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        dim.backgroundColor = UIColor(white: 0, alpha: 0.0)
        dim.frame = view.bounds
        dim.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        dim.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(dismissSheet)))
        view.addSubview(dim)

        panel.cornerRadius = 30
        panel.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        panel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(panel)

        let grabber = UIView()
        grabber.backgroundColor = UIColor(white: 0.5, alpha: 0.35)
        grabber.layer.cornerRadius = 2.5
        grabber.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(grabber)

        let titleLabel = UILabel()
        titleLabel.text = L("Danh mục")
        titleLabel.font = Theme.heavy(24)
        titleLabel.textColor = Theme.primaryText
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(titleLabel)

        let close = GlassCircleButton(icon: Icons.close(20))
        close.translatesAutoresizingMaskIntoConstraints = false
        close.addTarget(self, action: #selector(dismissSheet), for: .touchUpInside)
        panel.addSubview(close)

        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.showsVerticalScrollIndicator = false
        scroll.alwaysBounceVertical = false
        panel.addSubview(scroll)

        stack.axis = .vertical
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)

        NSLayoutConstraint.activate([
            panel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            panel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            panel.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            panel.heightAnchor.constraint(equalToConstant: min(580, UIScreen.main.bounds.height * 0.68)),
            grabber.centerXAnchor.constraint(equalTo: panel.centerXAnchor),
            grabber.topAnchor.constraint(equalTo: panel.topAnchor, constant: 10),
            grabber.widthAnchor.constraint(equalToConstant: 38),
            grabber.heightAnchor.constraint(equalToConstant: 5),
            titleLabel.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 22),
            titleLabel.topAnchor.constraint(equalTo: panel.topAnchor, constant: 30),
            close.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -14),
            close.topAnchor.constraint(equalTo: panel.topAnchor, constant: 18),
            close.widthAnchor.constraint(equalToConstant: 38),
            close.heightAnchor.constraint(equalToConstant: 38),
            scroll.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 12),
            scroll.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: panel.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -12),
            stack.topAnchor.constraint(equalTo: scroll.topAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scroll.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            stack.widthAnchor.constraint(equalTo: scroll.widthAnchor, constant: -32)
        ])

        buildContent()
        panel.transform = CGAffineTransform(translationX: 0, y: view.bounds.height)
        dim.alpha = 0
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Mượt hơn: dùng UIViewPropertyAnimator với spring damping cao, velocity thấp.
        let animator = UIViewPropertyAnimator(duration: 0.45, dampingRatio: 0.9) {
            self.panel.transform = .identity
            self.dim.backgroundColor = UIColor(white: 0, alpha: Theme.isDark ? 0.45 : 0.25)
        }
        animator.startAnimation()
    }

    @objc private func dismissSheet() {
        closeSheet(then: nil)
    }

    /// Trượt tấm xuống, đóng hẳn rồi mới chạy `action` — để điều hướng không bị modal che.
    private func closeSheet(then action: (() -> Void)?) {
        pendingAction = action
        Haptics.tap()
        let finish = {
            self.dismiss(animated: false) {
                let pending = self.pendingAction
                self.pendingAction = nil
                pending?()
            }
        }
        UIView.animate(withDuration: 0.28, delay: 0, options: [.curveEaseIn], animations: {
            self.panel.transform = CGAffineTransform(translationX: 0, y: self.view.bounds.height)
            self.dim.alpha = 0
        }, completion: { _ in finish() })
    }

    private func sectionTitle(_ text: String) -> UIView {
        let label = UILabel()
        label.text = text
        label.font = Theme.bold(13)
        label.textColor = Theme.secondaryText
        label.translatesAutoresizingMaskIntoConstraints = false
        let wrap = UIView()
        wrap.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: 6),
            label.topAnchor.constraint(equalTo: wrap.topAnchor, constant: 14),
            label.bottomAnchor.constraint(equalTo: wrap.bottomAnchor, constant: -6)
        ])
        return wrap
    }

    /// Ô minh hoạ 44×44: ảnh bìa (danh sách) hoặc gradient + emoji (thể loại).
    private final class ArtTile: UIView {
        private let imageView = UIImageView()
        private let emojiLabel = UILabel()
        private var gradient: CAGradientLayer?
        private var representedURL: URL?

        init() {
            super.init(frame: .zero)
            layer.cornerRadius = 12
            clipsToBounds = true
            imageView.contentMode = .scaleAspectFill
            imageView.frame = bounds
            imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addSubview(imageView)
            emojiLabel.font = UIFont.systemFont(ofSize: 22)
            emojiLabel.textAlignment = .center
            emojiLabel.frame = bounds
            emojiLabel.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addSubview(emojiLabel)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) chưa được hỗ trợ") }

        override func layoutSubviews() {
            super.layoutSubviews()
            layer.cornerRadius = 12
            gradient?.frame = bounds
        }

        func show(url: URL?) {
            emojiLabel.isHidden = true
            emojiLabel.text = nil
            gradient?.removeFromSuperlayer()
            gradient = nil
            representedURL = url
            imageView.image = nil
            imageView.isHidden = false
            guard let url = url else { return }
            ImageLoader.shared.load(url) { [weak self] image in
                guard let self = self, self.representedURL == url else { return }
                self.imageView.image = image
            }
        }

        func show(emoji: String, color: UIColor) {
            representedURL = nil
            imageView.isHidden = true
            imageView.image = nil
            emojiLabel.isHidden = false
            emojiLabel.text = emoji
            let g = CAGradientLayer()
            g.colors = [color.cgColor, UIColor.black.withAlphaComponent(0.45).cgColor]
            g.startPoint = CGPoint(x: 0.2, y: 0)
            g.endPoint = CGPoint(x: 0.9, y: 1)
            g.frame = bounds
            layer.insertSublayer(g, at: 0)
            gradient = g
        }
    }

    /// Một dòng bấm được: nút thật (UIButton) để chạm chắc chắn, kèm ảnh minh hoạ.
    private func row(tile: ArtTile, title: String, action: @escaping () -> Void) -> UIView {
        let row = PressableButton(type: .custom)
        row.backgroundColor = .clear
        tile.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(tile)

        let name = UILabel()
        name.text = title
        name.font = Theme.bold(16)
        name.textColor = Theme.primaryText
        name.lineBreakMode = .byTruncatingTail
        name.isUserInteractionEnabled = false
        name.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(name)

        let chevron = UIImageView(image: Icons.chevronDown(14).withRenderingMode(.alwaysTemplate))
        chevron.transform = CGAffineTransform(rotationAngle: -.pi / 2)
        chevron.tintColor = Theme.secondaryText
        chevron.contentMode = .scaleAspectFit
        chevron.isUserInteractionEnabled = false
        chevron.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(chevron)

        row.translatesAutoresizingMaskIntoConstraints = false
        row.heightAnchor.constraint(equalToConstant: 58).isActive = true
        NSLayoutConstraint.activate([
            tile.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 4),
            tile.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            tile.widthAnchor.constraint(equalToConstant: 44),
            tile.heightAnchor.constraint(equalToConstant: 44),
            name.leadingAnchor.constraint(equalTo: tile.trailingAnchor, constant: 14),
            name.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            name.trailingAnchor.constraint(equalTo: chevron.leadingAnchor, constant: -8),
            chevron.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -4),
            chevron.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            chevron.widthAnchor.constraint(equalToConstant: 14),
            chevron.heightAnchor.constraint(equalToConstant: 14)
        ])
        row.addTarget(self, action: #selector(rowTapped(_:)), for: .touchUpInside)
        objc_setAssociatedObject(row, &CategorySheetViewController.actionKey, ActionBox(action), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return row
    }

    private final class ActionBox {
        let run: () -> Void
        init(_ run: @escaping () -> Void) { self.run = run }
    }

    private static var actionKey: UInt8 = 0

    @objc private func rowTapped(_ sender: UIControl) {
        Haptics.tap()
        (objc_getAssociatedObject(sender, &CategorySheetViewController.actionKey) as? ActionBox)?.run()
    }

    private func buildContent() {
        if !shelfItems.isEmpty {
            stack.addArrangedSubview(sectionTitle(L("Danh sách hôm nay")))
            for item in shelfItems {
                let tile = ArtTile()
                tile.show(url: item.image)
                stack.addArrangedSubview(row(tile: tile, title: item.title) { [weak self] in
                    self?.closeSheet(then: { self?.onShelf?(item.title) })
                })
            }
        }
        let spacer = UIView()
        spacer.heightAnchor.constraint(equalToConstant: 10).isActive = true
        stack.addArrangedSubview(spacer)
    }
}

/// Vòng năng lượng "theo nhạc": một quầng sáng sau nút phát, phóng to và mờ dần theo mức năng lượng
/// âm thanh thật (RMS đo từ audio tap). Dùng cho nút phát ở cả dọc lẫn ngang — hiệu ứng kiểu QQ Music.
final class BeatRing {
    private weak var host: UIView?
    private var ring: UIView?
    private var link: CADisplayLink?
    private var smoothed: Float = 0
    private var padding: CGFloat = 14

    func attach(behind view: UIView, padding: CGFloat = 14) {
        detach()
        host = view
        self.padding = padding
        let r = UIView()
        r.isUserInteractionEnabled = false
        r.backgroundColor = UIColor.white.withAlphaComponent(0.12)
        r.layer.cornerRadius = 40
        if let s = view.superview {
            s.insertSubview(r, belowSubview: view)
        }
        ring = r
        layout()
        let l = CADisplayLink(target: self, selector: #selector(tick))
        l.add(to: .main, forMode: .common)
        link = l
    }

    func detach() {
        link?.invalidate()
        link = nil
        ring?.removeFromSuperview()
        ring = nil
        host = nil
        smoothed = 0
    }

    private func layout() {
        guard let h = host, let r = ring else { return }
        let f = h.frame.insetBy(dx: -padding, dy: -padding)
        r.frame = f
        r.layer.cornerRadius = f.height / 2
    }

    @objc private func tick() {
        guard host != nil, ring != nil else { detach(); return }
        layout()
        let raw = PlayerEngine.shared.isPlaying ? ReverbParams.shared.level : 0
        smoothed += (raw - smoothed) * (raw > smoothed ? 0.5 : 0.1)
        let k = CGFloat(smoothed)
        ring?.transform = CGAffineTransform(scaleX: 1 + k * 0.45, y: 1 + k * 0.45)
        ring?.alpha = 0.25 + k * 0.75
    }
}

// MARK: - Đèn pin nhấp theo nhạc (kiểu QQ Music)

/// Bật/tắt đèn pin flash theo nhịp nhạc: mỗi khi mức năng lượng vượt ngưỡng thì bật đèn một nhịp ngắn.
/// Cần quyền camera (chỉ để dùng torch); từ chối quyền thì tính năng tự tắt.
enum FlashlightFX {
    static let changed = Notification.Name("MochyiOSFlashlightChanged")
    private static let defaults = UserDefaults.standard

    static var enabled: Bool {
        get { return defaults.bool(forKey: "flashlight.enabled") }
        set {
            defaults.set(newValue, forKey: "flashlight.enabled")
            if newValue { start() } else { stop() }
            NotificationCenter.default.post(name: changed, object: nil)
        }
    }

    private static var timer: Timer?
    private static var lit = false
    /// Độ sáng hiện tại 0…1 (đã làm mượt): lên nhanh theo bass, xuống chậm → cảm giác dim mượt.
    private static var brightness: Float = 0
    /// Pha trong chu kỳ PWM (~30ms): đèn bật đúng tỉ lệ `brightness` mỗi chu kỳ.
    private static var pwmPhase: Double = 0
    /// Đỉnh bass gần đây — chuẩn hoá độ sáng theo bài đang phát (bài nhẹ vẫn nháy, bài to không chói).
    private static var bassPeak: Float = 0
    private static let pwmPeriod: Double = 0.03

    private static var device: AVCaptureDevice? {
        if #available(iOS 13.0, *) {
            return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        }
        return AVCaptureDevice.default(for: .video)
    }

    private static func torch(_ on: Bool) {
        guard let d = device, d.hasTorch, (try? d.lockForConfiguration()) != nil else { return }
        defer { d.unlockForConfiguration() }
        d.torchMode = on ? .on : .off
    }

    static func start() {
        stop()
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        if status == .notDetermined {
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    if granted { start() } else { enabled = false }
                }
            }
            return
        }
        guard status == .authorized else { enabled = false; return }
        // Timer 8ms: đủ mịn cho PWM (~30ms/chu kỳ ≈ 33 lần đảo trạng thái/giây tối đa).
        timer = Timer.scheduledTimer(withTimeInterval: 0.008, repeats: true) { _ in
            tick()
        }
    }

    static func stop() {
        timer?.invalidate()
        timer = nil
        torch(false)
        lit = false
        brightness = 0
        pwmPhase = 0
        bassPeak = 0
    }

    /// Độ sáng đèn pin đuổi theo bass: bassLevel (đo sẵn trong tap âm thanh) → chuẩn hoá theo
    /// đỉnh bài → làm mượt (tấn công nhanh, nhả chậm ~0.5s) → PWM hoá để mắt thấy "độ sáng"
    /// thay vì nháy cứng. Bass đều → sáng đều; bass ngừng → mờ dần tự nhiên.
    private static func tick() {
        guard PlayerEngine.shared.isPlaying else {
            if lit { torch(false); lit = false }
            brightness = 0
            pwmPhase = 0
            bassPeak = 0
            return
        }
        let bass = ReverbParams.shared.bassLevel
        // Đỉnh bass trôi chậm (~vài giây) để bắt kịp đoạn bass to/nhỏ trong bài.
        if bass > bassPeak { bassPeak = bass } else { bassPeak *= 0.999 }
        let floor = bassPeak * 0.12
        let span = max(0.008, bassPeak - floor)
        let target = min(1, max(0, (bass - floor) / span))
        // Tấn công nhanh (~30ms lên hết), nhả chậm (~0.2s hằng số) → sáng lên ngay, tắt mượt.
        let k: Float = target > brightness ? 0.55 : 0.045
        brightness += (target - brightness) * k

        pwmPhase += 0.008 / pwmPeriod
        if pwmPhase >= 1 { pwmPhase -= 1 }
        let want = brightness > 0.02 && pwmPhase < Double(brightness)
        if want != lit {
            lit = want
            torch(want)
        }
    }
}
