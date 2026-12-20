import UIKit

/// Trình sửa curve EQ kiểu SimpMusic: 10 điểm chốt tại 31Hz…16kHz, nối bằng
/// đường Catmull-Rom mượt, fill gradient phía dưới. Kéo ngang/vuốt để đặt
/// band gần ngón tay nhất theo trục y (dB nguyên ±12); commit một lần khi thả tay.
final class EQCurveView: UIView {
    static let bandCount = EQBands.frequencies.count
    private static let rangeDb: CGFloat = 12

    /// Curve đang hiển thị (bandsDb từ EQManager, hoặc draft đang kéo).
    private(set) var bands: [Float] = EQManager.zeroBands
    /// Gọi một lần khi thả tay — nhận curve mới để lưu.
    var onCommit: (([Float]) -> Void)?

    private var draft: [Float]?
    private var tracking = false

    private let curveColor = Theme.accent
    private let gridColor = Theme.separator

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        bands = EQManager.bandsDb
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Nạp lại curve từ storage (preset đổi, reset…). Không gọi giữa lúc đang kéo.
    func reload() {
        guard !tracking else { return }
        bands = EQManager.bandsDb
        draft = nil
        setNeedsDisplay()
    }

    // MARK: - Hình học

    private var plotRect: CGRect {
        // Chừa lề để chấm tròn ở hai mép không bị cắt.
        return bounds.insetBy(dx: 8, dy: 8)
    }

    private func xOf(_ i: Int) -> CGFloat {
        let r = plotRect
        return r.minX + r.width * CGFloat(i) / CGFloat(EQCurveView.bandCount - 1)
    }

    private func yOf(_ gainDb: CGFloat) -> CGFloat {
        let r = plotRect
        return r.midY - (gainDb / EQCurveView.rangeDb) * (r.height / 2)
    }

    private func gainAt(y: CGFloat) -> Float {
        let r = plotRect
        let t = (r.midY - y) / (r.height / 2) * EQCurveView.rangeDb
        let clamped = max(-EQCurveView.rangeDb, min(EQCurveView.rangeDb, t))
        return Float(clamped.rounded())
    }

    /// Curve với band gần vị trí chạm nhất (theo trục x) đặt về gain tại y đó.
    private func bandsWithBand(at point: CGPoint) -> [Float] {
        var out = draft ?? bands
        if out.count != EQCurveView.bandCount { out = EQManager.zeroBands }
        let r = plotRect
        let step = r.width / CGFloat(EQCurveView.bandCount - 1)
        let idx = Int(((point.x - r.minX) / step).rounded()).clamped(to: 0...(EQCurveView.bandCount - 1))
        out[idx] = gainAt(y: point.y)
        return out
    }

    // MARK: - Chạm

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let p = touches.first?.location(in: self) else { return }
        tracking = true
        draft = bandsWithBand(at: p)
        setNeedsDisplay()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard tracking, let p = touches.first?.location(in: self) else { return }
        draft = bandsWithBand(at: p)
        setNeedsDisplay()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard tracking else { return }
        tracking = false
        if let d = draft { onCommit?(d) }
        draft = nil
        setNeedsDisplay()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        tracking = false
        draft = nil
        setNeedsDisplay()
    }

    // MARK: - Vẽ

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let shown = draft ?? bands
        let r = plotRect
        guard r.width > 1, r.height > 1 else { return }

        // Lưới: đường giữa + đường dọc tại mỗi band.
        ctx.setStrokeColor(gridColor.cgColor)
        ctx.setLineWidth(1)
        ctx.move(to: CGPoint(x: r.minX, y: r.midY)); ctx.addLine(to: CGPoint(x: r.maxX, y: r.midY)); ctx.strokePath()
        for i in 0..<EQCurveView.bandCount {
            let x = xOf(i)
            ctx.move(to: CGPoint(x: x, y: r.minY)); ctx.addLine(to: CGPoint(x: x, y: r.maxY)); ctx.strokePath()
        }

        // Điểm của curve.
        var pts: [CGPoint] = []
        for i in 0..<EQCurveView.bandCount {
            let g = i < shown.count ? CGFloat(shown[i]) : 0
            pts.append(CGPoint(x: xOf(i), y: yOf(g)))
        }

        // Đường curve Catmull-Rom → cubic Bézier.
        guard let curve = smoothPath(through: pts) else { return }

        // Fill gradient phía dưới đường curve.
        let area = UIBezierPath(cgPath: curve.cgPath)
        area.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        area.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        area.close()
        let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [curveColor.withAlphaComponent(0.30).cgColor,
                                      curveColor.withAlphaComponent(0.02).cgColor] as CFArray,
                              locations: [0, 1])!
        ctx.saveGState()
        area.addClip()
        ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: r.minY), end: CGPoint(x: 0, y: r.maxY), options: [])
        ctx.restoreGState()

        // Đường curve 3px.
        ctx.setStrokeColor(curveColor.cgColor)
        ctx.setLineWidth(3)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.addPath(curve.cgPath)
        ctx.strokePath()

        // Chấm tròn tại mỗi handle.
        ctx.setFillColor(curveColor.cgColor)
        for p in pts {
            ctx.fillEllipse(in: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14))
        }
    }

    /// Catmull-Rom → cubic Bézier, control point kẹp trong span đoạn (giống SimpMusic).
    private func smoothPath(through points: [CGPoint]) -> UIBezierPath? {
        guard points.count > 1 else { return nil }
        let path = UIBezierPath()
        path.move(to: points[0])
        for i in 0..<(points.count - 1) {
            let p0 = points[max(i - 1, 0)]
            let p1 = points[i]
            let p2 = points[i + 1]
            let p3 = points[min(i + 2, points.count - 1)]
            let lo = min(p1.y, p2.y), hi = max(p1.y, p2.y)
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6,
                             y: min(max(p1.y + (p2.y - p0.y) / 6, lo), hi))
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6,
                             y: min(max(p2.y - (p3.y - p1.y) / 6, lo), hi))
            path.addCurve(to: p2, controlPoint1: c1, controlPoint2: c2)
        }
        return path
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        return min(max(self, range.lowerBound), range.upperBound)
    }
}
