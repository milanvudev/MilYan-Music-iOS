import UIKit

/// Gợn sóng lan từ hai mép trái/phải vào giữa — mô phỏng hiệu ứng nước của QQ Music.
/// UIKit không có shader displacement rẻ, nên vẽ các ellipse đồng tâm nở dần rồi tan;
/// tốc độ + độ đậm phóng theo mức năng lượng âm thanh nên gợn "vỗ" theo beat.
final class QQRipplesView: UIView {
    private var link: CADisplayLink?
    private var phase: CGFloat = 0
    private var level: Float = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) chưa được hỗ trợ") }

    func start() {
        guard link == nil else { return }
        let l = CADisplayLink(target: self, selector: #selector(tick))
        l.add(to: .main, forMode: .common)
        link = l
    }
    func stop() {
        link?.invalidate()
        link = nil
        level = 0
        setNeedsDisplay()
    }

    @objc private func tick() {
        let raw = PlayerEngine.shared.isPlaying ? ReverbParams.shared.level : 0
        level += (raw - level) * 0.15
        // Nhạc càng to: gợn chạy nhanh hơn.
        phase += (0.3 + CGFloat(level) * 0.7) / 60
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), !rect.isEmpty else { return }
        let w = rect.width, h = rect.height
        // Nhạc càng to: gợn đậm hơn, lan sâu hơn vào trong.
        let reach = 0.45 + CGFloat(level) * 0.2
        ctx.setLineWidth(1.3)
        for side in 0..<2 {
            for i in 0..<3 {
                // Mỗi mép 3 vòng lệch pha: nở từ mép vào tâm rồi tan dần.
                let p = (phase + CGFloat(i) / 3).truncatingRemainder(dividingBy: 1)
                let rx = p * w * reach
                guard rx > 2 else { continue }
                let ry = rx * 0.32                       // dẹt theo chiều dọc → nhìn như mặt nước
                let cx: CGFloat = side == 0 ? -4 : w + 4 // tâm hơi ngoài mép để sóng "tràn" vào trong
                let alpha = (1 - p) * (0.10 + CGFloat(level) * 0.28)
                ctx.setStrokeColor(UIColor.white.withAlphaComponent(min(0.38, alpha)).cgColor)
                ctx.strokeEllipse(in: CGRect(x: cx - rx, y: h / 2 - ry, width: rx * 2, height: ry * 2))
            }
        }
    }
}

/// Chế độ lời ngang kiểu QQ Music: chữ to đùng ở giữa (từ đang hát nếu có word-timing,
/// không thì cả dòng), một dòng lời phụ mờ chạy ngang phía trên, gợn sóng hai mép,
/// toàn bộ phóng nhẹ theo beat. Nền màu album do FluidBackgroundView lo phía dưới.
final class QQLyricsView: UIView {
    private let ripples = QQRipplesView()
    /// Lớp ngoài nhận pulse beat; lớp trong nhận animation đổi dòng — tách để không giẫm transform.
    private let giantPulse = UIView()
    private let giant = UILabel()
    private let ambient = MarqueeLabel()
    private var lines: [LyricLine] = []
    private var current = -1
    private var lastGiant = ""
    private var pulse: Float = 0
    var onSeek: ((Double) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = true
        ripples.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(ripples)
        giantPulse.autoresizingMask = []
        addSubview(giantPulse)
        giant.font = RoundedFont.font(64, index: min(6, max(0, AppSettings.lyricWeight)))
        giant.textColor = .white
        giant.textAlignment = .center
        giant.adjustsFontSizeToFitWidth = true
        giant.minimumScaleFactor = 0.3
        giant.numberOfLines = 1
        giant.layer.shadowColor = UIColor.black.cgColor
        giant.layer.shadowOpacity = 0.45
        giant.layer.shadowRadius = 14
        giant.layer.shadowOffset = .zero
        giantPulse.addSubview(giant)
        ambient.label.font = RoundedFont.font(15, index: 3)
        ambient.label.textColor = UIColor.white.withAlphaComponent(0.4)
        ambient.clipsToBounds = true
        addSubview(ambient)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        addGestureRecognizer(tap)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) chưa được hỗ trợ") }

    override func layoutSubviews() {
        super.layoutSubviews()
        ripples.frame = bounds
        let w = bounds.width, h = bounds.height
        giantPulse.frame = CGRect(x: w * 0.07, y: h * 0.34, width: w * 0.86, height: h * 0.4)
        giant.frame = giantPulse.bounds
        ambient.frame = CGRect(x: 0, y: h * 0.22, width: w, height: 24)
    }

    func start() { ripples.start() }
    func stop() { ripples.stop() }

    func set(lines: [LyricLine]) {
        self.lines = lines
        current = -1
        lastGiant = ""
        giant.text = ""
        ambient.text = ""
    }

    /// `time` đã quy về giờ lời (playback + offset tổng) — giống update() của LyricsView.
    func update(time: Double) {
        guard !lines.isEmpty else {
            if !lastGiant.isEmpty { lastGiant = ""; giant.text = "" }
            return
        }
        var lo = 0, hi = lines.count - 1, idx = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if lines[mid].time <= time + 0.03 { idx = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        if idx != current {
            current = idx
            // Đổi dòng: chữ co từ nhỏ rồi nảy về (giống hiệu ứng bật của dòng thường).
            giant.alpha = 0
            giant.transform = CGAffineTransform(scaleX: 0.82, y: 0.82)
            UIView.animate(withDuration: 0.45, delay: 0, usingSpringWithDamping: 0.62, initialSpringVelocity: 5,
                           options: [.allowUserInteraction, .beginFromCurrentState], animations: {
                self.giant.alpha = 1
                self.giant.transform = .identity
            }, completion: nil)
        }
        var text = ""
        if idx >= 0 {
            let line = lines[idx]
            // Có word-timing thì phóng to đúng từ đang hát — đặc trưng của kiểu QQ.
            if let w = line.words.first(where: { time >= $0.start && time < $0.end }) {
                text = w.text.trimmingCharacters(in: .whitespaces)
            }
            if text.isEmpty { text = line.text }
        }
        if text != lastGiant {
            lastGiant = text
            giant.text = text
        }
        // Dòng phụ chạy ngang phía trên: câu sắp hát (idx < 0 = trước câu đầu → câu đầu).
        let next = (idx >= 0 && idx + 1 < lines.count) ? lines[idx + 1].text : (idx < 0 ? lines[0].text : "")
        if ambient.text != next { ambient.text = next }
        // Pulse theo beat: phóng nhẹ toàn bộ cụm chữ to.
        let raw = PlayerEngine.shared.isPlaying ? ReverbParams.shared.level : 0
        pulse += (raw - pulse) * (raw > pulse ? 0.5 : 0.1)
        let s = 1 + CGFloat(pulse) * 0.05
        giantPulse.transform = CGAffineTransform(scaleX: s, y: s)
    }

    @objc private func tapped() {
        guard current >= 0, current < lines.count else { return }
        let t = lines[current].time - LyricsAlign.totalOffset(for: PlayerEngine.shared.currentSong?.videoId)
        onSeek?(t)
    }
}
