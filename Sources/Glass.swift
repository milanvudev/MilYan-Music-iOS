import UIKit

/// Hiệu ứng "kéo giãn rồi nảy" của nút kính (như iOS mới): chạm xuống thì phình lên, kéo ngón tay thì nút
/// giãn dài theo hướng kéo và bị ngón tay kéo theo (có sức cản), thả ra thì co lại và nảy vài nhịp.
enum Elastic {
    /// Các view đang bị giữ: nếu lò xo thu về bị ngắt giữa chừng (view vừa ẩn/đổi icon), vẫn ép về đúng cỡ khi xong.
    private static var held = Set<ObjectIdentifier>()

    static func begin(_ v: UIView, pressedScale: CGFloat = 1.12) {
        held.insert(ObjectIdentifier(v))
        v.layer.removeAllAnimations()
        UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.55, initialSpringVelocity: 3,
                       options: [.allowUserInteraction, .beginFromCurrentState], animations: {
            v.transform = CGAffineTransform(scaleX: pressedScale, y: pressedScale)
        }, completion: nil)
    }

    /// `delta` là quãng ngón tay đã kéo kể từ lúc chạm (theo toạ độ màn hình).
    static func move(_ v: UIView, delta: CGPoint, pressedScale: CGFloat = 1.12, reach: CGFloat = 34, stretch: CGFloat = 0.38) {
        let d = hypot(delta.x, delta.y)
        guard d > 0.5 else { return }
        // Sức cản: kéo càng xa thì nút đi theo càng ít (tiệm cận ~34pt).
        let follow = reach * tanh(d / 90) / d
        let angle = atan2(delta.y, delta.x)
        let r = min(d, 120) / 120
        var t = CGAffineTransform(translationX: delta.x * follow, y: delta.y * follow)
        t = t.rotated(by: angle).scaledBy(x: pressedScale * (1 + stretch * r), y: pressedScale * (1 - stretch * 0.37 * r)).rotated(by: -angle)
        v.layer.removeAllAnimations()
        v.transform = t
    }

    static func end(_ v: UIView) {
        held.remove(ObjectIdentifier(v))
        UIView.animate(withDuration: 0.55, delay: 0, usingSpringWithDamping: 0.42, initialSpringVelocity: 8,
                       options: [.allowUserInteraction, .beginFromCurrentState], animations: {
            v.transform = .identity
        }, completion: { _ in
            if !held.contains(ObjectIdentifier(v)) && v.transform != .identity { v.transform = .identity }
        })
        // Lưới an toàn: nếu có gì chặn animation, vẫn thu về sau 0,8 giây.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak v] in
            guard let v = v, !held.contains(ObjectIdentifier(v)) else { return }
            if v.transform != .identity { v.transform = .identity }
        }
    }
}

/// Nền kính dùng chung: blur + lớp phủ + viền kính mảnh (sáng ở mép trên/dưới, thêm sợi viền tối rất nhẹ ở chế độ sáng).
final class GlassBackdrop: UIView {
    private let blur = UIVisualEffectView(effect: UIBlurEffect(style: .dark))
    private let tint = UIView()
    private let rim = CAGradientLayer()
    private let rimMask = CAShapeLayer()
    private let edge = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        clipsToBounds = true
        blur.isUserInteractionEnabled = false
        addSubview(blur)
        tint.isUserInteractionEnabled = false
        addSubview(tint)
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
        blur.effect = UIBlurEffect(style: light ? .extraLight : .dark)
        tint.backgroundColor = light ? UIColor(white: 1, alpha: 0.30) : UIColor(white: 1, alpha: 0.10)
        GlassRim.apply(rim: rim, edge: edge, light: light)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let r = bounds.height / 2
        layer.cornerRadius = r
        blur.frame = bounds
        tint.frame = bounds
        rim.frame = bounds
        rimMask.path = UIBezierPath(roundedRect: bounds.insetBy(dx: 0.4, dy: 0.4), cornerRadius: r).cgPath
        GlassRim.layoutEdge(edge, bounds: bounds, radius: r)
    }
}

/// Nút viên thuốc kính: nền kính + viền mảnh, chạm thì phồng nhẹ và kéo giãn theo ngón tay, nhả ra là nảy về đúng cỡ.
final class GlassPillButton: UIButton {
    private let backdrop = GlassBackdrop()
    private var startPoint = CGPoint.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        backdrop.frame = bounds
        backdrop.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        insertSubview(backdrop, at: 0)
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) chưa được hỗ trợ") }

    override func layoutSubviews() {
        super.layoutSubviews()
        sendSubviewToBack(backdrop)
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        startPoint = touch.location(in: nil)
        Elastic.begin(self, pressedScale: 1.06)
        return super.beginTracking(touch, with: event)
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        let p = touch.location(in: nil)
        Elastic.move(self, delta: CGPoint(x: p.x - startPoint.x, y: p.y - startPoint.y), pressedScale: 1.06, reach: 18, stretch: 0.1)
        return super.continueTracking(touch, with: event)
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        super.endTracking(touch, with: event)
        Elastic.end(self)
    }

    override func cancelTracking(with event: UIEvent?) {
        super.cancelTracking(with: event)
        Elastic.end(self)
    }
}

/// Gắn độ nảy/kéo giãn cho cả một khối (thanh tab, mini player) mà không chặn các nút bên trong.
final class ElasticTouch: NSObject, UIGestureRecognizerDelegate {
    private weak var target: UIView?
    private let pressedScale: CGFloat, reach: CGFloat, stretch: CGFloat
    private var origin = CGPoint.zero
    private let press = UILongPressGestureRecognizer()

    init(attachedTo view: UIView, pressedScale: CGFloat, reach: CGFloat, stretch: CGFloat) {
        self.target = view
        self.pressedScale = pressedScale
        self.reach = reach
        self.stretch = stretch
        super.init()
        press.minimumPressDuration = 0
        press.allowableMovement = 10_000
        press.cancelsTouchesInView = false
        press.delaysTouchesBegan = false
        press.delaysTouchesEnded = false
        press.delegate = self
        press.addTarget(self, action: #selector(handle(_:)))
        view.addGestureRecognizer(press)
    }

    @objc private func handle(_ g: UILongPressGestureRecognizer) {
        guard let v = target else { return }
        let p = g.location(in: nil)
        switch g.state {
        case .began:
            origin = p
            Elastic.begin(v, pressedScale: pressedScale)
        case .changed:
            Elastic.move(v, delta: CGPoint(x: p.x - origin.x, y: p.y - origin.y),
                         pressedScale: pressedScale, reach: reach, stretch: stretch)
        case .ended, .cancelled, .failed:
            Elastic.end(v)
        default: break
        }
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { return true }
}

/// Blur mặc định của hệ thống: một lớp duy nhất, giữ nguyên lớp phủ màu của iOS. Bật `extraBlur` để chồng thêm lớp mờ.
enum GlassConfig {
    static let extraBlur = false
    static let stripSystemTint = false
}

extension UIVisualEffectView {
    /// Giữ lại phần làm mờ, bỏ lớp phủ màu xám của kiểu blur (dark/extraLight) để màu phía sau còn lộ ra như kính trong.
    /// Chồng nhiều lớp blur kiểu dark sẽ phủ xám dồn lại thành đặc, nên chỉ lấy phần mờ.
    func stripTint() {
        for v in subviews where v !== contentView {
            let name = NSStringFromClass(type(of: v))
            if GlassConfig.stripSystemTint && name.contains("EffectSubview") { v.alpha = 0 }
        }
    }
}

/// Viền kính theo sáng/tối: bản tối giữ viền sáng mảnh; bản sáng thêm sợi viền tối rất nhẹ ngoài cùng và viền trắng đậm hơn bên trong
/// để mép kính vẫn rõ trên nền sáng.
enum GlassRim {
    static func apply(rim: CAGradientLayer, edge: CAShapeLayer, light: Bool) {
        let top: CGFloat = light ? 0.95 : 0.32
        let bottom: CGFloat = light ? 0.8 : 0.32
        rim.colors = [UIColor(white: 1, alpha: top).cgColor, UIColor(white: 1, alpha: 0).cgColor,
                      UIColor(white: 1, alpha: 0).cgColor, UIColor(white: 1, alpha: bottom).cgColor]
        rim.locations = [0, light ? 0.3 : 0.22, light ? 0.7 : 0.78, 1]
        edge.fillColor = UIColor.clear.cgColor
        edge.lineWidth = 0.6
        edge.strokeColor = (light ? UIColor(white: 0, alpha: 0.13) : UIColor(white: 0, alpha: 0)).cgColor
    }

    static func layoutEdge(_ edge: CAShapeLayer, bounds: CGRect, radius: CGFloat) {
        edge.frame = bounds
        edge.path = UIBezierPath(roundedRect: bounds.insetBy(dx: 0.3, dy: 0.3), cornerRadius: radius).cgPath
    }
}

/// Nút tròn kính: nền mờ, viền kính sáng ở mép trên/dưới, icon ở giữa; kéo giãn và nảy khi chạm.
final class GlassCircleButton: UIControl {
    private let blur = UIVisualEffectView(effect: UIBlurEffect(style: .dark))
    private let preBlur = UIVisualEffectView(effect: UIBlurEffect(style: .dark))
    private let preBlur2 = UIVisualEffectView(effect: UIBlurEffect(style: .dark))
    private let tint = UIView()
    private let rim = CAGradientLayer()
    private let rimMask = CAShapeLayer()
    private let edge = CAShapeLayer()
    let iconView = UIImageView()
    private var startPoint = CGPoint.zero

    init(icon: UIImage) {
        super.init(frame: .zero)
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.3
        layer.shadowRadius = 16
        layer.shadowOffset = CGSize(width: 0, height: 6)
        for b in [preBlur, preBlur2] { b.clipsToBounds = true; b.isUserInteractionEnabled = false; b.isHidden = !GlassConfig.extraBlur; addSubview(b) }
        blur.clipsToBounds = true
        blur.isUserInteractionEnabled = false
        addSubview(blur)
        tint.isUserInteractionEnabled = false
        blur.contentView.addSubview(tint)
        rim.colors = [UIColor(white: 1, alpha: 0.32).cgColor, UIColor(white: 1, alpha: 0.0).cgColor,
                      UIColor(white: 1, alpha: 0.0).cgColor, UIColor(white: 1, alpha: 0.32).cgColor]
        rim.locations = [0, 0.22, 0.78, 1]
        rim.startPoint = CGPoint(x: 0.5, y: 0)
        rim.endPoint = CGPoint(x: 0.5, y: 1)
        rimMask.fillColor = UIColor.clear.cgColor
        rimMask.strokeColor = UIColor.black.cgColor
        rimMask.lineWidth = 1.0
        rim.mask = rimMask
        layer.addSublayer(rim)
        layer.addSublayer(edge)
        iconView.image = icon.withRenderingMode(.alwaysTemplate)
        iconView.contentMode = .center
        iconView.isUserInteractionEnabled = false
        addSubview(iconView)
        setLook(light: !Theme.isDark)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) chưa được hỗ trợ") }

    override func layoutSubviews() {
        super.layoutSubviews()
        blur.frame = bounds
        blur.layer.cornerRadius = bounds.height / 2
        for b in [preBlur, preBlur2] { b.frame = bounds; b.layer.cornerRadius = bounds.height / 2 }
        for b in [preBlur, preBlur2, blur] { b.stripTint() }
        tint.frame = blur.bounds
        GlassRim.layoutEdge(edge, bounds: bounds, radius: bounds.height / 2)
        rim.frame = bounds
        rimMask.path = UIBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), cornerRadius: bounds.height / 2).cgPath
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: bounds.height / 2).cgPath
        iconView.frame = bounds
    }

    func setLook(light: Bool) {
        blur.effect = UIBlurEffect(style: light ? .extraLight : .dark)
        preBlur.effect = UIBlurEffect(style: light ? .extraLight : .dark)
        preBlur2.effect = UIBlurEffect(style: light ? .extraLight : .dark)
        for b in [preBlur, preBlur2, blur] { b.stripTint() }
        GlassRim.apply(rim: rim, edge: edge, light: light)
        tint.backgroundColor = light ? UIColor(white: 1, alpha: 0.22) : UIColor(white: 0.04, alpha: 0.22)
        iconView.tintColor = light ? UIColor(white: 0.08, alpha: 1) : .white
        layer.shadowOpacity = light ? 0.16 : 0.32
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        startPoint = touch.location(in: nil)
        Elastic.begin(self)
        return true
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        let p = touch.location(in: nil)
        Elastic.move(self, delta: CGPoint(x: p.x - startPoint.x, y: p.y - startPoint.y), reach: 22, stretch: 0.14)
        return true
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        super.endTracking(touch, with: event)
        Elastic.end(self)
    }

    override func cancelTracking(with event: UIEvent?) {
        super.cancelTracking(with: event)
        Elastic.end(self)
    }
}
