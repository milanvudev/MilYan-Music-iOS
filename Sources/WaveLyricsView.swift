import UIKit
import CoreImage

/// Kiểu lời "Wave" khi xoay ngang (port từ mockup lyriclandscape.html):
/// nền gradient hồng + các blob sáng "thở", gợn sóng tròn lan ra hai mép,
/// vignette, chữ bóng serif khổng lồ mờ phía sau, và câu hát serif hồng
/// hiện dần bằng blur + trượt từ hai phía (ghost echo). Tạm dừng thì mọi
/// animation nền đứng yên. Chạm vào lời để tua tới câu đang hát.
final class WaveLyricsView: UIView {
    // MARK: - Lớp nền (toàn bộ animate bằng CA để pause được bằng layer.speed)

    private let bgLayer = CAGradientLayer()
    private let fxHost = UIView()          // chứa mọi animation nền — speed=0 khi pause
    private var blobs: [UIView] = []
    private var ripples: [(view: UIView, layer: CAShapeLayer)] = []
    private let vignette = CAGradientLayer()

    // MARK: - Chữ

    private let shadowIV = UIImageView()   // chữ bóng khổng lồ blur (ảnh render sẵn)
    private let lyricLabel = UILabel()
    private let blurIV = UIImageView()     // bản blur của câu hát — crossfade sang label nét
    private let ghostL = UILabel()
    private let ghostR = UILabel()

    private let progressTrack = UIView()
    private let progressFill = UIView()
    private let progressKnob = UIView()

    private var lines: [LyricLine] = []
    private var current = -1
    private var shadowCache: [Int: UIImage] = [:]
    private var blurCache: [Int: UIImage] = [:]
    var onSeek: ((Double) -> Void)?

    // Màu theo mockup.
    private static let lyricColor = UIColor(red: 0.98, green: 0.82, blue: 0.91, alpha: 1)   // #fbd0e8
    private static let bgColors = [
        UIColor(red: 0.14, green: 0.04, blue: 0.11, alpha: 1),   // #230a1c
        UIColor(red: 0.29, green: 0.09, blue: 0.22, alpha: 1),   // #4a1739
        UIColor(red: 0.49, green: 0.17, blue: 0.40, alpha: 1),   // #7c2b65
        UIColor(red: 0.77, green: 0.26, blue: 0.56, alpha: 1),   // #c5428f
        UIColor(red: 0.88, green: 0.38, blue: 0.67, alpha: 1)    // #e060ab
    ]

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        isOpaque = false

        // Nền gradient ngang mận → hồng.
        bgLayer.colors = WaveLyricsView.bgColors.map { $0.cgColor }
        bgLayer.startPoint = CGPoint(x: 0, y: 0.5)
        bgLayer.endPoint = CGPoint(x: 1, y: 0.5)
        layer.insertSublayer(bgLayer, at: 0)

        fxHost.isUserInteractionEnabled = false
        addSubview(fxHost)

        // Ba blob sáng "thở" — vị trí/tỉ lệ theo mockup (.g1/.g2/.g3).
        let blobSpecs: [(CGPoint, CGFloat, UIColor, TimeInterval)] = [
            (CGPoint(x: 0.78, y: -0.15), 0.42, UIColor(red: 1, green: 0.59, blue: 0.82, alpha: 0.55), 0),
            (CGPoint(x: 0.66, y: 0.62), 0.48, UIColor(red: 1, green: 0.47, blue: 0.78, alpha: 0.40), -2),
            (CGPoint(x: -0.18, y: -0.10), 0.50, UIColor(red: 0.07, green: 0.02, blue: 0.05, alpha: 0.9), -3.5)
        ]
        for (pos, scale, color, delay) in blobSpecs {
            let b = WaveBlobView(color: color)
            b.blobDelay = delay
            fxHost.addSubview(b)
            blobs.append(b)
            blobScales.append(scale)
            blobPositions.append(pos)
        }

        // Gợn sóng hai mép: 5 vòng mỗi bên, lệch pha.
        for side in 0..<2 {
            for i in 0..<5 {
                let ring = CAShapeLayer()
                ring.fillColor = UIColor.clear.cgColor
                ring.strokeColor = (side == 0
                    ? UIColor(red: 1, green: 0.80, blue: 0.91, alpha: 0.28)
                    : UIColor(red: 1, green: 0.96, blue: 0.99, alpha: 0.5)).cgColor
                ring.lineWidth = 30
                ring.shadowColor = UIColor(red: 1, green: 0.62, blue: 0.85, alpha: 0.55).cgColor
                ring.shadowRadius = 18
                ring.shadowOpacity = 0.9
                let holder = UIView()
                holder.layer.addSublayer(ring)
                fxHost.addSubview(holder)
                ripples.append((holder, ring))
                rippleSides.append(side)
                rippleIndex.append(i)
            }
        }

        // Vignette: tối nhẹ trên/dưới cho chữ nổi — đặt TRONG fxHost để nằm
        // trên blob/gợn nhưng dưới chữ (fxHost đứng dưới các label đã add sau).
        vignette.colors = [
            UIColor.black.withAlphaComponent(0.18).cgColor,
            UIColor.clear.cgColor,
            UIColor.clear.cgColor,
            UIColor.black.withAlphaComponent(0.38).cgColor
        ]
        vignette.locations = [0, 0.25, 0.68, 1]
        vignette.startPoint = CGPoint(x: 0.5, y: 0)
        vignette.endPoint = CGPoint(x: 0.5, y: 1)
        fxHost.layer.addSublayer(vignette)

        // Chữ bóng: serif đậm cỡ lớn, màu mận sẫm, nằm lệch phải.
        shadowIV.isUserInteractionEnabled = false
        addSubview(shadowIV)

        // Hai "ghost" echo trượt vào từ hai phía rồi tan.
        for g in [ghostL, ghostR] {
            g.font = WaveLyricsView.lyricFont(34)
            g.textColor = WaveLyricsView.lyricColor.withAlphaComponent(0.5)
            g.textAlignment = .center
            g.numberOfLines = 2
            g.alpha = 0
            g.isUserInteractionEnabled = false
            addSubview(g)
        }

        lyricLabel.font = WaveLyricsView.lyricFont(34)
        lyricLabel.textColor = WaveLyricsView.lyricColor
        lyricLabel.textAlignment = .center
        lyricLabel.numberOfLines = 2
        lyricLabel.isUserInteractionEnabled = false
        addSubview(lyricLabel)
        blurIV.contentMode = .scaleToFill
        blurIV.isUserInteractionEnabled = false
        addSubview(blurIV)

        // Thanh tiến trình mảnh kiểu mockup (track trắng mờ + fill hồng + knob).
        progressTrack.backgroundColor = UIColor.white.withAlphaComponent(0.28)
        progressTrack.layer.cornerRadius = 1
        progressFill.backgroundColor = UIColor(red: 1, green: 0.85, blue: 0.93, alpha: 1)  // #ffd9ec
        progressFill.layer.cornerRadius = 1
        progressKnob.backgroundColor = .white
        progressKnob.layer.cornerRadius = 3.5
        for v in [progressTrack, progressFill, progressKnob] {
            v.isUserInteractionEnabled = false
            addSubview(v)
        }

        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        addGestureRecognizer(tap)
    }

    private var blobScales: [CGFloat] = []
    private var blobPositions: [CGPoint] = []
    private var rippleSides: [Int] = []
    private var rippleIndex: [Int] = []

    required init?(coder: NSCoder) { fatalError("init(coder:) chưa được hỗ trợ") }

    /// Serif đậm — "New York" trên iOS 13+, Georgia cho iOS 12 (target app là 12.2).
    static func lyricFont(_ size: CGFloat) -> UIFont {
        if #available(iOS 13.0, *) {
            let base = UIFont.systemFont(ofSize: size, weight: .bold)
            if let d = base.fontDescriptor.withDesign(.serif) {
                return UIFont(descriptor: d, size: size)
            }
        }
        return UIFont(name: "Georgia-Bold", size: size) ?? UIFont.systemFont(ofSize: size, weight: .bold)
    }

    // MARK: - Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        bgLayer.frame = bounds
        vignette.frame = fxHost.bounds
        fxHost.frame = bounds

        // Blob: hình tròn đường kính ~ scale*w đặt tại vị trí tương đối.
        for (i, b) in blobs.enumerated() {
            let d = w * blobScales[i]
            b.bounds = CGRect(x: 0, y: 0, width: d, height: d)
            b.center = CGPoint(x: blobPositions[i].x * w, y: blobPositions[i].y * h + h / 2)
            b.layer.cornerRadius = d / 2
        }

        // Vòng gợn: tâm tại mép giữa màn hình, đường kính ~0.62w.
        let d = min(w, h) * 0.9
        for i in 0..<ripples.count {
            let (holder, ring) = ripples[i]
            let left = rippleSides[i] == 0
            holder.bounds = CGRect(x: 0, y: 0, width: d, height: d)
            holder.center = CGPoint(x: left ? 0 : w, y: h * 0.52)
            ring.frame = holder.bounds.insetBy(dx: 15, dy: 15)
            ring.path = UIBezierPath(ovalIn: ring.bounds).cgPath
            if (holder.layer.animationKeys()?.isEmpty ?? true) && (ring.animationKeys()?.isEmpty ?? true) {
                addRippleAnimation(to: holder, ring: ring, side: rippleSides[i], seq: rippleIndex[i])
            }
        }

        // Stage chữ: giữa màn, chiếm ~62% chiều cao.
        let stageH = h * 0.62
        let stageY = h * 0.19
        let stageRect = CGRect(x: w * 0.05, y: stageY, width: w * 0.90, height: stageH)
        lyricLabel.frame = stageRect
        ghostL.frame = stageRect
        ghostR.frame = stageRect
        blurIV.frame = stageRect

        // Chữ bóng: đẩy sát mép phải, baseline quanh 60% chiều cao.
        shadowIV.frame = CGRect(x: w * 0.30, y: stageY, width: w * 0.68, height: stageH)

        // Progress: sát đáy, chừa safe area.
        let safeB = safeAreaInsets.bottom
        let py = h - safeB - 46
        progressTrack.frame = CGRect(x: w * 0.05, y: py, width: w * 0.90, height: 2)
        progressFill.frame = CGRect(x: 0, y: 0, width: progressTrack.bounds.width, height: 2)
        progressFill.layer.anchorPoint = CGPoint(x: 0, y: 0.5)
        progressKnob.frame = CGRect(x: 0, y: -2.5, width: 7, height: 7)

        rebuildBitmapsIfNeeded()
    }

    // MARK: - Data

    func set(lines: [LyricLine]) {
        self.lines = lines
        current = -1
        shadowCache.removeAll()
        blurCache.removeAll()
        lyricLabel.text = ""
        shadowIV.image = nil
        ghostL.text = ""
        ghostR.text = ""
        blurIV.image = nil
        progressFill.transform = CGAffineTransform(scaleX: 0.001, y: 1)
        progressKnob.center.x = progressTrack.frame.minX
    }

    /// `time` đã quy về giờ lời (điều chỉnh offset như update() của bảng lời).
    func update(time: Double) {
        guard !lines.isEmpty else {
            if current != -1 { current = -1; clearStage() }
            return
        }
        var lo = 0, hi = lines.count - 1, idx = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if lines[mid].time <= time + 0.03 { idx = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        if idx != current {
            current = idx
            showLine(at: idx)
        }

        // Tiến trình bài (không phải tiến trình dòng).
        let eng = PlayerEngine.shared
        let p = eng.duration > 0 ? CGFloat(min(1, max(0, eng.currentTime / eng.duration))) : 0
        progressFill.transform = CGAffineTransform(scaleX: max(0.001, p), y: 1)
        progressKnob.center.x = progressTrack.frame.minX + progressTrack.bounds.width * p

        // Pause → đứng yên toàn bộ animation nền.
        let playing = eng.isPlaying
        fxHost.layer.speed = playing ? 1 : 0
    }

    // MARK: - Dựng dòng

    private func clearStage() {
        lyricLabel.text = ""
        shadowIV.image = nil
        ghostL.text = ""
        ghostR.text = ""
        blurIV.image = nil
    }

    private func showLine(at idx: Int) {
        guard idx >= 0, idx < lines.count else { clearStage(); return }
        let text = lines[idx].text.isEmpty ? "♪" : lines[idx].text

        // Cỡ chữ co theo độ dài: 34pt tối đa, co tới 20pt cho câu dài.
        let maxW = lyricLabel.bounds.width
        var size: CGFloat = 34
        if maxW > 1 {
            let f = WaveLyricsView.lyricFont(34)
            let r = (text as NSString).boundingRect(with: CGSize(width: CGFloat.greatestFiniteMagnitude, height: 200),
                                                    options: .usesLineFragmentOrigin, attributes: [.font: f], context: nil)
            if r.width > maxW { size = max(20, 34 * maxW / r.width) }
        }
        lyricLabel.font = WaveLyricsView.lyricFont(size)
        ghostL.font = lyricLabel.font
        ghostR.font = lyricLabel.font
        lyricLabel.text = text

        rebuildBitmapsIfNeeded()

        // Ghost echo: hai bản chữ trượt vào từ hai phía rồi tan (mờ dần).
        ghostL.text = text
        ghostR.text = text
        ghostL.alpha = 0.5
        ghostR.alpha = 0.5
        ghostL.transform = CGAffineTransform(translationX: -160, y: 0)
        ghostR.transform = CGAffineTransform(translationX: 160, y: 0)
        UIView.animate(withDuration: 1.2, delay: 0.05, options: [.curveEaseOut, .beginFromCurrentState], animations: {
            self.ghostL.transform = .identity
            self.ghostR.transform = .identity
            self.ghostL.alpha = 0
            self.ghostR.alpha = 0
        }, completion: nil)

        // Blur-in: ảnh blur của câu hát phủ lên rồi tan, label nét hiện dần.
        if let bi = blurCache[idx] {
            blurIV.image = bi
            blurIV.alpha = 1
            blurIV.transform = CGAffineTransform(scaleX: 1.06, y: 1.06)
            lyricLabel.alpha = 0
            lyricLabel.transform = CGAffineTransform(scaleX: 1.15, y: 1.15).rotated(by: -0.035)
            UIView.animate(withDuration: 0.9, delay: 0, options: [.curveEaseOut, .beginFromCurrentState], animations: {
                self.lyricLabel.alpha = 1
                self.lyricLabel.transform = .identity
                self.blurIV.alpha = 0
                self.blurIV.transform = .identity
            }, completion: nil)
        } else {
            lyricLabel.alpha = 1
            lyricLabel.transform = .identity
            blurIV.alpha = 0
        }
    }

    /// Gợn nở: scale .3 → 1.65 trong ~4.5s, opacity 0 → .85 → 0; 10 vòng lệch pha.
    private func addRippleAnimation(to holder: UIView, ring: CAShapeLayer, side: Int, seq: Int) {
        guard ring.animationKeys()?.isEmpty ?? true else { return }
        let scale = CAKeyframeAnimation(keyPath: "transform.scale")
        scale.values = [0.3, 1.65]
        scale.keyTimes = [0, 1]
        scale.duration = 4.5
        scale.repeatCount = .infinity
        scale.timingFunction = CAMediaTimingFunction(name: .linear)
        let op = CAKeyframeAnimation(keyPath: "opacity")
        op.values = [0, 0.85, 0]
        op.keyTimes = [0, 0.18, 1]
        op.duration = 4.5
        op.repeatCount = .infinity
        op.timingFunction = CAMediaTimingFunction(name: .linear)
        let begin = CACurrentMediaTime() - Double(seq) * 0.9 - Double(side) * 0.45
        scale.beginTime = begin
        op.beginTime = begin
        holder.layer.add(scale, forKey: "rippleS")
        ring.add(op, forKey: "rippleO")
    }

    /// Render shadow + blur bitmap cho dòng hiện tại (cache theo index).
    private func rebuildBitmapsIfNeeded() {
        guard current >= 0, current < lines.count, lyricLabel.bounds.width > 1 else { return }
        let idx = current
        if shadowCache[idx] != nil, blurCache[idx] != nil { return }
        let text = lines[idx].text.isEmpty ? "♪" : lines[idx].text
        let size = lyricLabel.font.pointSize
        let stageRect = lyricLabel.bounds

        // Chỉ giữ bitmap của vài dòng gần nhất — mỗi ảnh ~1MB, cache cả bài sẽ phình RAM.
        shadowCache = shadowCache.filter { abs($0.key - idx) <= 2 }
        blurCache = blurCache.filter { abs($0.key - idx) <= 2 }
        // Chữ bóng: serif đậm ~3.4x cỡ lyric, màu mận sẫm — render thẳng vào ảnh.
        if shadowCache[idx] == nil {
            shadowCache[idx] = Self.renderText(text, fontSize: size * 3.4, color: UIColor(red: 0.15, green: 0.03, blue: 0.12, alpha: 0.5),
                                               in: shadowIV.bounds, alignRight: true, blur: 6)
        }
        // Ảnh blur của câu hát cho hiệu ứng hiện dần.
        if blurCache[idx] == nil {
            blurCache[idx] = Self.renderText(text, fontSize: size, color: WaveLyricsView.lyricColor,
                                             in: stageRect, alignRight: false, blur: 10)
        }
        shadowIV.image = shadowCache[idx]
        if blurIV.alpha > 0 { blurIV.image = blurCache[idx] }
    }

    /// Vẽ text vào ảnh theo rect cho trước; `blur` = bán kính Gaussian (0 = nét).
    private static func renderText(_ text: String, fontSize: CGFloat, color: UIColor,
                                   in rect: CGRect, alignRight: Bool, blur: CGFloat) -> UIImage? {
        guard rect.width > 1, rect.height > 1 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = UIScreen.main.scale
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: rect.size, format: format)
        let img = renderer.image { ctx in
            let f = lyricFont(fontSize)
            let attrs: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: color]
            let ns = text as NSString
            let r = ns.boundingRect(with: CGSize(width: rect.width, height: .greatestFiniteMagnitude),
                                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                                    attributes: attrs, context: nil)
            let y = max(0, (rect.height - r.height) / 2)
            let x = alignRight ? rect.width - min(r.width, rect.width) - 8 : (rect.width - min(r.width, rect.width)) / 2
            ns.draw(at: CGPoint(x: x, y: y), withAttributes: attrs)
        }
        guard blur > 0, let ci = CIImage(image: img),
              let f = CIFilter(name: "CIGaussianBlur") else { return img }
        f.setValue(ci, forKey: kCIInputImageKey)
        f.setValue(blur, forKey: kCIInputRadiusKey)
        guard let out = f.outputImage?.cropped(to: ci.extent),
              let cg = CIContext().createCGImage(out, from: out.extent) else { return img }
        return UIImage(cgImage: cg)
    }

    @objc private func tapped() {
        // Đoạn intro/nghỉ nhạc (current = -1) vẫn tua được — về dòng đầu.
        guard !lines.isEmpty else { return }
        let idx = max(current, 0)
        let t = lines[idx].time - LyricsAlign.totalOffset(for: PlayerEngine.shared.currentSong?.videoId)
        onSeek?(t)
    }
}

/// Blob sáng: đốm radial-gradient (sáng giữa → trong suốt), đổ "thở" bằng CA.
private final class WaveBlobView: UIView {
    private let glow = CAGradientLayer()

    init(color: UIColor) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        glow.type = .radial
        glow.colors = [color.cgColor, color.withAlphaComponent(0).cgColor]
        glow.locations = [0, 1]
        glow.startPoint = CGPoint(x: 0.5, y: 0.5)
        glow.endPoint = CGPoint(x: 0.5, y: 0.5)
        layer.addSublayer(glow)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        glow.frame = bounds
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, layer.animationKeys()?.isEmpty ?? true else { return }
        // "Thở": phóng 1 → 1.14, opacity .85 → 1, 6s ease-in-out lặp.
        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = 1
        scale.toValue = 1.14
        scale.duration = 6
        scale.autoreverses = true
        scale.repeatCount = .infinity
        scale.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        let op = CABasicAnimation(keyPath: "opacity")
        op.fromValue = 0.85
        op.toValue = 1
        op.duration = 6
        op.autoreverses = true
        op.repeatCount = .infinity
        op.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        // beginTime âm để các blob lệch pha, không dồn cùng lúc.
        let delay = blobDelay
        scale.beginTime = CACurrentMediaTime() + delay - 6
        op.beginTime = CACurrentMediaTime() + delay - 6
        layer.add(scale, forKey: "breatheS")
        layer.add(op, forKey: "breatheO")
    }

    var blobDelay: TimeInterval = 0
}
