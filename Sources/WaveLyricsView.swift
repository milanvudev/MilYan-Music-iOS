import UIKit
import CoreImage

/// Kiểu lời "Wave" khi xoay ngang (khớp bản preview lyrics-preview):
/// - nền gradient 5 màu + 3 vầng sáng "thở" + 12 vòng sóng mờ lan ra hai mép, nhòe thật bằng bitmap;
/// - chữ bóng serif khổng lồ nằm sát phải: hiện dần (nhòe → nét) rồi mờ dần đi, không trượt;
/// - câu hát vào cả khối: phóng 1.4x + nghiêng 2.5° + nhòe, thu nhỏ về thẳng; dòng 2 mờ 60% và vào trễ hơn;
/// - màu nền, chữ bóng, sóng tự đổi theo bìa bài hát (`setArtwork(_:)`).
/// Tạm dừng thì nền đứng yên đúng chỗ. Chạm vào lời để tua tới câu đang hát.
/// Tương thích iOS 12.2: chỉ dùng UIKit + Core Animation + Core Image.
final class WaveLyricsView: UIView {
    // MARK: - Nền (toàn bộ animate bằng CA để pause được bằng layer.speed)

    private let bgLayer = CAGradientLayer()
    private let fxHost = UIView()                 // chứa mọi animation nền, speed = 0 khi pause
    private var blobs: [WaveBlobView] = []
    private var ringHolders: [UIView] = []        // holder: scale + opacity lan ra
    private var ringInners: [CALayer] = []        // inner: bitmap vòng sóng + gợn méo nhẹ
    private var ringSides: [Int] = []
    private var ringIndexes: [Int] = []
    private let vignette = CAGradientLayer()

    private let ringsPerSide = 6
    private let ringCycle: Double = 9              // giây mỗi vòng lan hết một lượt

    /// Vị trí/kích thước vầng sáng theo canvas thiết kế 896x414 (tâm x, tâm y, rộng, cao, lệch pha).
    private let blobSpecs: [(cx: CGFloat, cy: CGFloat, w: CGFloat, h: CGFloat, shift: Double)] = [
        (-30, 212, 396, 586, 3.5),    // vùng sẫm bên trái
        (828, 170, 308, 548, 0),      // vầng sáng phải trên
        (742, 308, 368, 236, 2)       // vầng sáng phải dưới
    ]

    // MARK: - Chữ

    private let shadowHost = UIView()             // cắt theo khung stage, chữ bóng tràn sang trái bị cắt
    private let rowHost = UIView()
    private var shadowWord: WaveShadowWord?
    private var rows: [WaveLyricRow] = []

    // MARK: - Tiến trình

    private let progressTrack = UIView()
    private let progressFill = UIView()
    private let progressKnob = UIView()

    // MARK: - Trạng thái

    private var lines: [LyricLine] = []
    private var current = -1
    private var palette = WavePalette.plum
    private var artworkToken = 0
    private var designScale: CGFloat = 1
    private var ringBitmapKey = ""
    private var laidOutSize = CGSize.zero
    var onSeek: ((Double) -> Void)?

    // MARK: - Khởi tạo

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        isOpaque = false

        bgLayer.colors = palette.base.map { $0.cgColor }
        bgLayer.startPoint = CGPoint(x: 0, y: 0.5)
        bgLayer.endPoint = CGPoint(x: 1, y: 0.5)
        layer.insertSublayer(bgLayer, at: 0)

        fxHost.isUserInteractionEnabled = false
        addSubview(fxHost)

        for i in 0..<blobSpecs.count {
            let b = WaveBlobView(color: blobColor(i), phase: blobSpecs[i].shift)
            fxHost.addSubview(b)
            blobs.append(b)
        }

        for side in 0..<2 {
            for i in 0..<ringsPerSide {
                let holder = UIView()
                holder.isUserInteractionEnabled = false
                holder.layer.opacity = 0
                holder.layer.transform = CATransform3DMakeScale(0.3, 0.3, 1)
                let inner = CALayer()
                holder.layer.addSublayer(inner)
                fxHost.addSubview(holder)
                ringHolders.append(holder)
                ringInners.append(inner)
                ringSides.append(side)
                ringIndexes.append(i)
            }
        }

        // Vignette: tối nhẹ trên/dưới cho chữ nổi. Đặt cuối cùng trong fxHost để nằm trên blob và sóng.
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

        shadowHost.clipsToBounds = true
        shadowHost.isUserInteractionEnabled = false
        addSubview(shadowHost)
        rowHost.isUserInteractionEnabled = false
        addSubview(rowHost)

        // Thanh tiến trình mảnh: track trắng mờ + fill hồng + knob. Fill và knob là con của track.
        progressTrack.backgroundColor = UIColor.white.withAlphaComponent(0.28)
        progressTrack.layer.cornerRadius = 1
        progressFill.backgroundColor = UIColor(red: 1, green: 0.85, blue: 0.93, alpha: 1)   // #ffd9ec
        progressFill.layer.cornerRadius = 1
        progressKnob.backgroundColor = .white
        progressKnob.layer.cornerRadius = 3.5
        progressTrack.isUserInteractionEnabled = false
        progressFill.isUserInteractionEnabled = false
        progressKnob.isUserInteractionEnabled = false
        addSubview(progressTrack)
        progressTrack.addSubview(progressFill)
        progressTrack.addSubview(progressKnob)

        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        NotificationCenter.default.addObserver(self, selector: #selector(appWillEnterForeground),
                                               name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) chưa được hỗ trợ") }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func appWillEnterForeground() { ensureAnimations() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        ensureAnimations()
    }

    // MARK: - Màu

    private func blobColor(_ i: Int) -> UIColor {
        switch i {
        case 0: return UIColor.black.withAlphaComponent(0.65)
        case 1: return palette.glow.withAlphaComponent(0.9)
        default: return palette.glow.withAlphaComponent(0.6)
        }
    }

    /// Đổi bảng màu theo bìa bài đang phát. Tính màu ở luồng nền, rồi chuyển màu mượt ~1.2 giây.
    func setArtwork(_ image: UIImage?) {
        artworkToken += 1
        let mine = artworkToken
        guard let image = image else { apply(palette: .plum); return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let seed = image.waveSeedColor()
            let p = seed.map { WavePalette(seed: $0) } ?? WavePalette.plum
            DispatchQueue.main.async {
                guard let self = self, mine == self.artworkToken else { return }
                self.apply(palette: p)
            }
        }
    }

    private func apply(palette p: WavePalette) {
        guard p.key != palette.key else { return }
        palette = p
        CATransaction.begin()
        CATransaction.setAnimationDuration(1.2)
        bgLayer.colors = p.base.map { $0.cgColor }
        for (i, b) in blobs.enumerated() { b.setColor(blobColor(i)) }
        rebuildRingBitmaps()
        CATransaction.commit()
        if current >= 0 { showLine(at: current, animated: false) }   // vẽ lại chữ bóng + màu chữ theo màu mới
    }

    // MARK: - Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        guard w > 1, h > 1 else { return }

        // Canvas thiết kế 896x414, co theo cạnh nhỏ hơn và căn giữa.
        let k = min(w / 896, h / 414)
        designScale = k
        let ox = (w - 896 * k) / 2, oy = (h - 414 * k) / 2

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bgLayer.frame = bounds
        fxHost.frame = bounds
        vignette.frame = fxHost.bounds

        for (i, b) in blobs.enumerated() {
            let s = blobSpecs[i]
            b.bounds = CGRect(x: 0, y: 0, width: s.w * k, height: s.h * k)
            b.center = CGPoint(x: ox + s.cx * k, y: oy + s.cy * k)
        }
        for n in 0..<ringHolders.count {
            let holder = ringHolders[n]
            holder.bounds = CGRect(x: 0, y: 0, width: 560 * k, height: 600 * k)
            holder.center = CGPoint(x: ringSides[n] == 0 ? 0 : w, y: h / 2)
            ringInners[n].frame = holder.bounds
        }
        CATransaction.commit()
        rebuildRingBitmaps()

        // Khung stage: x 45, y 65, rộng 806, cao 254 trên canvas thiết kế.
        let stage = CGRect(x: ox + 45 * k, y: oy + 65 * k, width: 806 * k, height: 254 * k)
        shadowHost.frame = stage
        rowHost.frame = stage

        // Tiến trình: sát đáy, chừa safe area.
        let safeB = safeAreaInsets.bottom
        let py = h - safeB - 46
        progressTrack.frame = CGRect(x: w * 0.05, y: py, width: w * 0.90, height: 2)
        updateProgress(fraction: lastFraction)

        ensureAnimations()

        if laidOutSize != bounds.size {
            laidOutSize = bounds.size
            if current >= 0 { showLine(at: current, animated: false) }
        }
    }

    // MARK: - Bitmap vòng sóng (nhòe thật, vẽ một lần cho mỗi cỡ + bảng màu)

    private func rebuildRingBitmaps() {
        let k = designScale
        let key = "\(Int(k * 100))-\(palette.key)"
        guard key != ringBitmapKey, ringInners.count == ringHolders.count else { return }
        ringBitmapKey = key
        let left = WaveRender.ring(size: CGSize(width: 560 * k, height: 600 * k), color: palette.ringLeft, blur: 14 * k)
        let right = WaveRender.ring(size: CGSize(width: 560 * k, height: 600 * k), color: palette.ringRight, blur: 14 * k)
        for n in 0..<ringInners.count {
            ringInners[n].contents = ringSides[n] == 0 ? left : right
        }
    }

    // MARK: - Animation nền

    private func ensureAnimations() {
        guard window != nil else { return }
        for n in 0..<ringHolders.count {
            let holder = ringHolders[n], inner = ringInners[n]
            guard holder.layer.animation(forKey: "rippleS") == nil else { continue }
            // Mỗi vòng lệch pha: 6 vòng chia đều chu kỳ, bên phải lệch thêm nửa nhịp.
            let offset = (Double(ringIndexes[n]) + Double(ringSides[n]) * 0.5) * ringCycle / Double(ringsPerSide)

            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = 0.3
            scale.toValue = 1.65
            scale.duration = ringCycle
            scale.repeatCount = .infinity
            scale.timeOffset = offset
            scale.timingFunction = CAMediaTimingFunction(name: .linear)
            holder.layer.add(scale, forKey: "rippleS")

            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0, 0.85, 0]
            fade.keyTimes = [0, 0.18, 1]
            fade.duration = ringCycle
            fade.repeatCount = .infinity
            fade.timeOffset = offset
            holder.layer.add(fade, forKey: "rippleO")

            // Gợn méo nhẹ: co giãn ngang/dọc lệch nhịp ±3%, thay cho lớp méo nhiễu của bản web.
            let wx = CABasicAnimation(keyPath: "transform.scale.x")
            wx.fromValue = 0.97
            wx.toValue = 1.03
            wx.duration = 3.5
            wx.autoreverses = true
            wx.repeatCount = .infinity
            wx.timeOffset = offset
            wx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            inner.add(wx, forKey: "wobbleX")
            let wy = CABasicAnimation(keyPath: "transform.scale.y")
            wy.fromValue = 1.03
            wy.toValue = 0.97
            wy.duration = 4.5
            wy.autoreverses = true
            wy.repeatCount = .infinity
            wy.timeOffset = offset
            wy.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            inner.add(wy, forKey: "wobbleY")
        }
        blobs.forEach { $0.ensureAnimation() }
    }

    /// Pause/resume đúng chỗ (QA1673): đứng yên nguyên vị trí, chạy tiếp không bị nhảy.
    private func setFxRunning(_ run: Bool) {
        let l = fxHost.layer
        if run, l.speed == 0 {
            let pausedTime = l.timeOffset
            l.speed = 1
            l.timeOffset = 0
            l.beginTime = 0
            l.beginTime = l.convertTime(CACurrentMediaTime(), from: nil) - pausedTime
        } else if !run, l.speed != 0 {
            let t = l.convertTime(CACurrentMediaTime(), from: nil)
            l.speed = 0
            l.timeOffset = t
        }
    }

    // MARK: - Dữ liệu

    func set(lines: [LyricLine]) {
        self.lines = lines
        current = -1
        clearStage()
        updateProgress(fraction: 0)
    }

    private var lastFraction: CGFloat = 0

    /// `time` đã quy về giờ lời (điều chỉnh offset như update() của bảng lời).
    func update(time: Double) {
        let eng = PlayerEngine.shared
        let p = eng.duration > 0 ? CGFloat(min(1, max(0, eng.currentTime / eng.duration))) : 0
        updateProgress(fraction: p)
        setFxRunning(eng.isPlaying)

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
            showLine(at: idx, animated: true)
        }
    }

    private func updateProgress(fraction p: CGFloat) {
        lastFraction = p
        let tw = progressTrack.bounds.width
        progressFill.frame = CGRect(x: 0, y: 0, width: tw * p, height: 2)
        progressKnob.frame = CGRect(x: tw * p - 3.5, y: -2.5, width: 7, height: 7)
    }

    // MARK: - Dựng dòng

    private func clearStage() {
        rows.forEach { $0.removeFromSuperview() }
        rows.removeAll()
        shadowWord?.removeFromSuperview()
        shadowWord = nil
    }

    private func showLine(at idx: Int, animated: Bool) {
        // Dòng cũ thoát: mờ + nhòe + thu nhỏ nhẹ; chữ bóng cũ mờ dần.
        let oldRows = rows
        rows.removeAll()
        let oldShadow = shadowWord
        shadowWord = nil
        if animated {
            oldRows.forEach { $0.playExit() }
            oldShadow?.playOut()
        } else {
            oldRows.forEach { $0.removeFromSuperview() }
            oldShadow?.removeFromSuperview()
        }

        guard idx >= 0, idx < lines.count, rowHost.bounds.width > 1 else { return }
        let text = lines[idx].text.isEmpty ? "♪" : lines[idx].text
        let k = designScale

        // Chữ bóng phía sau.
        if let word = makeShadowWord(text: text) {
            shadowHost.addSubview(word)
            shadowWord = word
            if animated { word.playIn() } else { word.showImmediately() }
        }

        // Câu hát: một dòng nếu vừa khung, quá dài thì tách hai dòng cân bằng (dòng 2 mờ hơn, vào trễ hơn).
        let maxW = rowHost.bounds.width - 24 * k
        var size = 34 * k
        var font = WaveFonts.lyric(size)
        var parts = [text]
        if WaveLyricsView.width(text, font) > maxW {
            parts = WaveLyricsView.splitInTwo(text, font: font)
            let widest = parts.map { WaveLyricsView.width($0, font) }.max() ?? 0
            if widest > maxW {
                size = max(20 * k, size * maxW / widest)
                font = WaveFonts.lyric(size)
            }
        }
        let lineH = size * 1.5
        let total = lineH * CGFloat(parts.count)
        var y = (rowHost.bounds.height - total) / 2
        let scale = min(UIScreen.main.scale, 2)
        for (n, part) in parts.enumerated() {
            let frame = CGRect(x: 0, y: y, width: rowHost.bounds.width, height: lineH)
            let blurImage = WaveRender.lyric(part, font: font, color: palette.text, size: frame.size,
                                             blur: 12 * k, scale: scale)
            let row = WaveLyricRow(frame: frame, text: part, font: font, color: palette.text,
                                   target: n == 1 ? 0.6 : 1, blurImage: blurImage)
            rowHost.addSubview(row)
            rows.append(row)
            if animated { row.playEnter(delay: n == 1 ? 0.4 : 0.25) }
            y += lineH
        }
    }

    private func makeShadowWord(text: String) -> WaveShadowWord? {
        let size = shadowHost.bounds.size
        guard size.width > 1, size.height > 1 else { return nil }
        let k = designScale
        let font = WaveFonts.display(133 * k)
        let snippet = WaveLyricsView.shadowSnippet(text, font: font, kern: -5 * k, maxWidth: size.width * 1.25)
        let sharpScale = min(UIScreen.main.scale, 2)
        guard let sharp = WaveRender.shadow(snippet, font: font, k: k, color: palette.shadowText, size: size,
                                            blur: 4 * k, scale: sharpScale),
              let soft = WaveRender.shadow(snippet, font: font, k: k, color: palette.shadowText, size: size,
                                           blur: 12 * k, scale: 1) else { return nil }
        return WaveShadowWord(frame: shadowHost.bounds, sharp: sharp, soft: soft)
    }

    // MARK: - Tiện ích chữ

    private static func width(_ s: String, _ font: UIFont) -> CGFloat {
        return (s as NSString).size(withAttributes: [.font: font]).width
    }

    /// Tách câu dài thành hai dòng cân bằng theo từ; không có khoảng trắng (tiếng Trung/Nhật) thì cắt đôi theo ký tự.
    private static func splitInTwo(_ text: String, font: UIFont) -> [String] {
        let words = text.components(separatedBy: " ").filter { !$0.isEmpty }
        if words.count >= 2 {
            var best = 1
            var bestW = CGFloat.greatestFiniteMagnitude
            for i in 1..<words.count {
                let l = words[0..<i].joined(separator: " ")
                let r = words[i...].joined(separator: " ")
                let m = max(width(l, font), width(r, font))
                if m < bestW { bestW = m; best = i }
            }
            return [words[0..<best].joined(separator: " "), words[best...].joined(separator: " ")]
        }
        let chars = Array(text)
        guard chars.count >= 2 else { return [text] }
        let mid = chars.count / 2
        return [String(chars[0..<mid]), String(chars[mid...])]
    }

    /// Chữ bóng chỉ lấy phần đuôi câu (như video: "three strikes"), tránh vẽ cả câu dài vài nghìn điểm ảnh.
    private static func shadowSnippet(_ text: String, font: UIFont, kern: CGFloat, maxWidth: CGFloat) -> String {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .kern: kern]
        func w(_ s: String) -> CGFloat { return (s as NSString).size(withAttributes: attrs).width }
        if w(text) <= maxWidth { return text }
        let words = text.components(separatedBy: " ").filter { !$0.isEmpty }
        if words.count >= 2 {
            var out: [String] = []
            for word in words.reversed() {
                let candidate = ([word] + out).joined(separator: " ")
                if w(candidate) > maxWidth && !out.isEmpty { break }
                out.insert(word, at: 0)
            }
            return out.joined(separator: " ")
        }
        var tail = text
        while tail.count > 1 && w(tail) > maxWidth { tail.removeFirst() }
        return tail
    }

    @objc private func tapped() {
        // Đoạn intro/nghỉ nhạc (current = -1) vẫn tua được: về dòng đầu.
        guard !lines.isEmpty else { return }
        let idx = max(current, 0)
        let t = lines[idx].time - LyricsAlign.totalOffset(for: PlayerEngine.shared.currentSong?.videoId)
        onSeek?(t)
    }
}

// MARK: - Font

enum WaveFonts {
    /// Chữ bóng: Noto Serif Display Bold. Chưa nạp được font thì dùng serif hệ thống.
    static func display(_ size: CGFloat) -> UIFont { return load("NotoSerifDisplay-Bold", size) }
    /// Câu hát: Noto Serif SemiBold.
    static func lyric(_ size: CGFloat) -> UIFont { return load("NotoSerif-SemiBold", size) }

    private static func load(_ name: String, _ size: CGFloat) -> UIFont {
        if let f = UIFont(name: name, size: size) { return f }
        if #available(iOS 13.0, *) {
            let base = UIFont.systemFont(ofSize: size, weight: .bold)
            if let d = base.fontDescriptor.withDesign(.serif) { return UIFont(descriptor: d, size: size) }
        }
        return UIFont(name: "Georgia-Bold", size: size) ?? UIFont.systemFont(ofSize: size, weight: .bold)
    }
}

// MARK: - Vẽ bitmap

enum WaveRender {
    private static let ciContext = CIContext()

    /// Làm nhòe Gaussian (bán kính tính theo điểm).
    static func blurred(_ img: UIImage, radius: CGFloat) -> UIImage {
        guard radius > 0, let cgIn = img.cgImage, let f = CIFilter(name: "CIGaussianBlur") else { return img }
        let input = CIImage(cgImage: cgIn)
        f.setValue(input.clampedToExtent(), forKey: kCIInputImageKey)
        f.setValue(radius * img.scale, forKey: kCIInputRadiusKey)
        guard let out = f.outputImage?.cropped(to: input.extent),
              let cg = ciContext.createCGImage(out, from: out.extent) else { return img }
        return UIImage(cgImage: cg, scale: img.scale, orientation: .up)
    }

    private static func renderer(_ size: CGSize, scale: CGFloat) -> UIGraphicsImageRenderer {
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = scale
        fmt.opaque = false
        return UIGraphicsImageRenderer(size: size, format: fmt)
    }

    /// Một vòng sóng mềm: dải sáng hình elip (trong suốt 55% → đậm 78% → trong suốt 100%), rồi nhòe.
    static func ring(size: CGSize, color: UIColor, blur: CGFloat) -> CGImage? {
        guard size.width > 1, size.height > 1 else { return nil }
        let img = renderer(size, scale: 1).image { r in
            let ctx = r.cgContext
            ctx.translateBy(x: size.width / 2, y: size.height / 2)
            ctx.scaleBy(x: 1, y: size.height / size.width)
            let clear = color.withAlphaComponent(0).cgColor
            let colors = [clear, clear, color.cgColor, clear] as CFArray
            guard let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors,
                                     locations: [0, 0.55, 0.78, 1]) else { return }
            ctx.drawRadialGradient(g, startCenter: .zero, startRadius: 0, endCenter: .zero,
                                   endRadius: size.width / 2, options: [])
        }
        return blurred(img, radius: blur).cgImage
    }

    /// Ảnh nhòe của một dòng hát, canh giữa, dùng để chuyển nhòe → nét.
    static func lyric(_ text: String, font: UIFont, color: UIColor, size: CGSize, blur: CGFloat, scale: CGFloat) -> UIImage? {
        guard size.width > 1, size.height > 1 else { return nil }
        let img = renderer(size, scale: scale).image { _ in
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
            let ns = text as NSString
            let sz = ns.size(withAttributes: attrs)
            ns.draw(at: CGPoint(x: (size.width - sz.width) / 2, y: (size.height - sz.height) / 2), withAttributes: attrs)
        }
        return blurred(img, radius: blur)
    }

    /// Chữ bóng: nằm sát phải (cách mép 16), lệch trên 15, hộp dòng cao 150 trên canvas thiết kế; tràn trái thì bị cắt.
    static func shadow(_ text: String, font: UIFont, k: CGFloat, color: UIColor, size: CGSize,
                       blur: CGFloat, scale: CGFloat) -> UIImage? {
        guard size.width > 1, size.height > 1 else { return nil }
        let img = renderer(size, scale: scale).image { _ in
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .kern: -5 * k]
            let ns = text as NSString
            let sz = ns.size(withAttributes: attrs)
            let x = size.width - 16 * k - sz.width
            let y = 15 * k + (150 * k - sz.height) / 2
            ns.draw(at: CGPoint(x: x, y: y), withAttributes: attrs)
        }
        return blurred(img, radius: blur)
    }
}

// MARK: - Vầng sáng "thở"

private final class WaveBlobView: UIView {
    private let glow = CAGradientLayer()
    private let phase: Double

    init(color: UIColor, phase: Double) {
        self.phase = phase
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        glow.type = .radial
        glow.startPoint = CGPoint(x: 0.5, y: 0.5)
        glow.endPoint = CGPoint(x: 1, y: 1)      // bán kính chạm mép hộp, hộp không vuông thì thành elip
        glow.locations = [0, 1]
        setColor(color)
        layer.addSublayer(glow)
    }

    required init?(coder: NSCoder) { fatalError() }

    func setColor(_ color: UIColor) {
        glow.colors = [color.cgColor, color.withAlphaComponent(0).cgColor]
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glow.frame = bounds
        CATransaction.commit()
    }

    /// "Thở": phóng 1 → 1.14, độ sáng .85 → 1, nửa chu kỳ 3s (cả chu kỳ 6s), lệch pha theo `phase`.
    func ensureAnimation() {
        guard layer.animation(forKey: "breatheS") == nil else { return }
        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = 1
        scale.toValue = 1.14
        let op = CABasicAnimation(keyPath: "opacity")
        op.fromValue = 0.85
        op.toValue = 1
        for a in [scale, op] {
            a.duration = 3
            a.autoreverses = true
            a.repeatCount = .infinity
            a.timeOffset = phase
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        }
        layer.add(scale, forKey: "breatheS")
        layer.add(op, forKey: "breatheO")
    }
}

// MARK: - Chữ bóng: hiện dần / mờ dần

private final class WaveShadowWord: UIView {
    private let soft = UIImageView()    // bản nhòe nhiều (12)
    private let sharp = UIImageView()   // bản nhòe nhẹ (4), trạng thái cuối
    private static let level: CGFloat = 0.5

    init(frame: CGRect, sharp sharpImage: UIImage, soft softImage: UIImage) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        for iv in [soft, sharp] {
            iv.frame = bounds
            iv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addSubview(iv)
        }
        sharp.image = sharpImage
        soft.image = softImage
        showImmediately()
    }

    required init?(coder: NSCoder) { fatalError() }

    func showImmediately() {
        alpha = WaveShadowWord.level
        sharp.alpha = 1
        soft.alpha = 0
    }

    /// Chờ 0.45s rồi hiện dần trong 1.5s, nhòe nhiều → nhòe nhẹ, không trượt.
    func playIn() {
        alpha = WaveShadowWord.level
        sharp.alpha = 0
        soft.alpha = 0
        UIView.animateKeyframes(withDuration: 1.5, delay: 0.45, options: [.calculationModeLinear], animations: {
            UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: 0.4) { self.soft.alpha = 1 }
            UIView.addKeyframe(withRelativeStartTime: 0.4, relativeDuration: 0.6) { self.soft.alpha = 0 }
            UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: 1) { self.sharp.alpha = 1 }
        }, completion: nil)
    }

    /// Mờ dần trong 1.5s, nhòe thêm lúc tan.
    func playOut() {
        UIView.animateKeyframes(withDuration: 1.5, delay: 0, options: [.calculationModeLinear, .beginFromCurrentState], animations: {
            UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: 0.4) { self.soft.alpha = 1 }
            UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: 0.6) { self.sharp.alpha = 0 }
            UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: 1) { self.alpha = 0 }
        }, completion: { _ in self.removeFromSuperview() })
    }
}

// MARK: - Một dòng câu hát

private final class WaveLyricRow: UIView {
    private let label = UILabel()
    private let blurIV = UIImageView()    // bản nhòe của dòng, chuyển sang label nét khi vào
    private let target: CGFloat           // độ đậm cuối: 1 (dòng 1) hoặc 0.6 (dòng 2)
    private var enter: UIViewPropertyAnimator?

    init(frame: CGRect, text: String, font: UIFont, color: UIColor, target: CGFloat, blurImage: UIImage?) {
        self.target = target
        super.init(frame: frame)
        isUserInteractionEnabled = false
        alpha = target
        label.frame = bounds
        label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        label.text = text
        label.font = font
        label.textColor = color
        label.textAlignment = .center
        label.numberOfLines = 1
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.5
        blurIV.frame = bounds
        blurIV.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        blurIV.image = blurImage
        blurIV.alpha = 0
        addSubview(label)
        addSubview(blurIV)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Vào cả khối (không tách chữ): phóng 1.4x, nghiêng -2.5°, nhòe → thu về thẳng, nét trong 1.3s.
    func playEnter(delay: TimeInterval) {
        alpha = 0
        transform = CGAffineTransform(scaleX: 1.4, y: 1.4).rotated(by: -2.5 * .pi / 180)
        label.alpha = 0
        blurIV.alpha = 1
        let a = UIViewPropertyAnimator(duration: 1.3, controlPoint1: CGPoint(x: 0.22, y: 1),
                                       controlPoint2: CGPoint(x: 0.36, y: 1)) { [weak self] in
            guard let self = self else { return }
            self.alpha = self.target
            self.transform = .identity
            self.label.alpha = 1
            self.blurIV.alpha = 0
        }
        enter = a
        a.startAnimation(afterDelay: delay)
    }

    /// Thoát: mờ + nhòe + thu nhỏ nhẹ 0.94 trong 0.5s rồi gỡ khỏi màn hình.
    func playExit() {
        if let e = enter, e.state == .active {
            e.stopAnimation(false)
            e.finishAnimation(at: .current)
        }
        enter = nil
        let a = UIViewPropertyAnimator(duration: 0.5, curve: .easeInOut) { [weak self] in
            guard let self = self else { return }
            self.alpha = 0
            self.transform = CGAffineTransform(scaleX: 0.94, y: 0.94)
            self.label.alpha = 0
            self.blurIV.alpha = 1
        }
        a.addCompletion { [weak self] _ in self?.removeFromSuperview() }
        a.startAnimation()
    }
}
