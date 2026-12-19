import UIKit

/// Kiểu lời "Sân khấu" khi xoay ngang: dòng đang hát to ở giữa màn hình với
/// karaoke quét màu từng từ + vầng sáng (cùng WordView của lời dọc), dòng trước/sau
/// mờ nhỏ hai phía, gạch accent mảnh chạy theo tiến trình dòng, cụm chữ phồng nhẹ
/// theo beat. Không còn gợn sóng hai mép như bản cũ.
final class StageLyricsView: UIView {
    private let prevLine = MarqueeLabel()
    private let nextLine = MarqueeLabel()
    /// Lớp ngoài nhận pulse beat; lớp trong nhận animation đổi dòng — tách để không giẫm transform.
    private let pulseHost = UIView()
    private let stageHost = UIView()       // cụm lời đang hát (karaoke hoặc chữ thường)
    private let plainLabel = UILabel()     // fallback khi dòng không có word-timing
    private let wordsHost = UIView()
    private let progressBar = UIView()     // gạch tiến trình mảnh màu accent
    private var lines: [LyricLine] = []
    private var current = -1
    private var words: [LyricWord] = []
    private var wordRanges: [NSRange] = []
    private var wordViews: [WordView] = []
    private var textFont = StageLyricsView.baseFont
    private var builtKey = ""
    private var pulse: Float = 0
    var onSeek: ((Double) -> Void)?

    private static var baseFont: UIFont { return RoundedFont.font(34, index: AppSettings.lyricWeight) }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = true

        for m in [prevLine, nextLine] {
            m.label.font = RoundedFont.font(16, index: 3)
            m.label.textColor = UIColor.white.withAlphaComponent(0.35)
            m.clipsToBounds = true
            addSubview(m)
        }

        pulseHost.isUserInteractionEnabled = false
        addSubview(pulseHost)
        stageHost.isUserInteractionEnabled = false
        pulseHost.addSubview(stageHost)
        wordsHost.isUserInteractionEnabled = false
        stageHost.addSubview(wordsHost)

        plainLabel.font = StageLyricsView.baseFont
        plainLabel.textColor = .white
        plainLabel.textAlignment = .center
        plainLabel.numberOfLines = 2
        plainLabel.adjustsFontSizeToFitWidth = true
        plainLabel.minimumScaleFactor = 0.5
        plainLabel.layer.shadowColor = UIColor.black.cgColor
        plainLabel.layer.shadowOpacity = 0.4
        plainLabel.layer.shadowRadius = 12
        plainLabel.layer.shadowOffset = .zero
        stageHost.addSubview(plainLabel)

        progressBar.layer.cornerRadius = 1.25
        progressBar.backgroundColor = LyricGlow.color
        progressBar.layer.anchorPoint = CGPoint(x: 0, y: 0.5)
        progressBar.transform = CGAffineTransform(scaleX: 0.001, y: 1)
        addSubview(progressBar)

        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        addGestureRecognizer(tap)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) chưa được hỗ trợ") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        prevLine.frame = CGRect(x: w * 0.08, y: h * 0.17, width: w * 0.84, height: 24)
        nextLine.frame = CGRect(x: w * 0.08, y: h * 0.665, width: w * 0.84, height: 24)
        pulseHost.frame = CGRect(x: w * 0.07, y: h * 0.30, width: w * 0.86, height: h * 0.36)
        stageHost.frame = pulseHost.bounds
        wordsHost.frame = stageHost.bounds
        plainLabel.frame = stageHost.bounds
        progressBar.bounds = CGRect(x: 0, y: 0, width: 140, height: 2.5)
        progressBar.center = CGPoint(x: w / 2, y: pulseHost.frame.maxY + 18)
        rebuildWordsIfNeeded()
    }

    func set(lines: [LyricLine]) {
        self.lines = lines
        current = -1
        words = []
        wordViews.forEach { $0.removeFromSuperview() }
        wordViews = []
        builtKey = ""
        plainLabel.text = ""
        prevLine.text = ""
        nextLine.text = ""
    }

    /// `time` đã quy về giờ lời (playback + offset tổng), giống update() của LyricsView.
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
        guard idx >= 0 else {
            progressBar.transform = CGAffineTransform(scaleX: 0.001, y: 1)
            pulseHost.transform = .identity
            return
        }
        // Giờ hát của riêng dòng này (trừ line-shift do AI căn) — giống style() của bảng lời.
        var t = time
        if let vid = PlayerEngine.shared.currentSong?.videoId,
           let shifts = LyricsAlign.lineShifts(for: vid, count: lines.count,
                                                first: lines.first?.time ?? 0, last: lines.last?.time ?? 0),
           idx < shifts.count {
            t -= shifts[idx]
        }
        let line = lines[idx]
        let lineEnd = idx + 1 < lines.count ? lines[idx + 1].time
            : (PlayerEngine.shared.duration > 0 ? PlayerEngine.shared.duration : line.time + 6)
        let span = max(0.3, lineEnd - line.time)
        let p = CGFloat(min(1, max(0, (t - line.time) / span)))
        progressBar.transform = CGAffineTransform(scaleX: max(0.001, p), y: 1)

        // Karaoke từng từ: cùng cách dọn starts/ends như LyricCell.showActive.
        let n = min(words.count, wordViews.count)
        if n > 0 {
            var starts = words.prefix(n).map { $0.start }
            if n >= 2 { for i in stride(from: n - 2, through: 0, by: -1) { starts[i] = min(starts[i], starts[i + 1]) } }
            for i in 0..<n {
                var end = words[i].end
                if i + 1 < n { end = min(end, max(starts[i + 1], starts[i] + 0.08)) }
                wordViews[i].update(time: t, start: starts[i], end: max(end, starts[i] + 0.05))
            }
        }
        // Phồng nhẹ theo beat.
        let raw = PlayerEngine.shared.isPlaying ? ReverbParams.shared.level : 0
        pulse += (raw - pulse) * (raw > pulse ? 0.5 : 0.1)
        let s = 1 + CGFloat(pulse) * 0.025
        pulseHost.transform = CGAffineTransform(scaleX: s, y: s)
    }

    // MARK: - Dựng dòng

    private func clearStage() {
        words = []
        wordViews.forEach { $0.removeFromSuperview() }
        wordViews = []
        plainLabel.text = ""
        prevLine.text = ""
        nextLine.text = ""
        progressBar.transform = CGAffineTransform(scaleX: 0.001, y: 1)
    }

    private func showLine(at idx: Int) {
        guard idx >= 0, idx < lines.count else { clearStage(); return }
        let line = lines[idx]
        let text = line.text.isEmpty ? "♪" : line.text
        prevLine.text = idx > 0 ? lines[idx - 1].text : ""
        nextLine.text = idx + 1 < lines.count ? lines[idx + 1].text : ""

        // Word-timing: dùng thật nếu hợp lý, không thì ước lượng theo mốc Whisper
        // (giống hệt LyricCell.configure).
        var w = line.words
        if !w.isEmpty, !LyricCell.wordsPlausible(w) { w = [] }
        if w.isEmpty {
            let lineEnd = idx + 1 < lines.count ? lines[idx + 1].time
                : (PlayerEngine.shared.duration > 0 ? PlayerEngine.shared.duration : line.time + 6)
            if lineEnd > line.time + 0.3 {
                var ons: [Double] = []
                if let vid = PlayerEngine.shared.currentSong?.videoId,
                   let raw = LyricsAlign.onsets(for: vid) {
                    let o = LyricsAlign.totalOffset(for: vid)
                    ons = raw.map { $0 + o }
                }
                w = LyricCell.synthesizeWords(text, start: line.time, end: lineEnd, onsets: ons)
            }
        }
        words = w
        wordRanges = []
        if !words.isEmpty {
            let ns = text as NSString
            var cursor = 0
            for word in words {
                let r = ns.range(of: word.text.trimmingCharacters(in: .whitespaces),
                                 options: [], range: NSRange(location: cursor, length: max(0, ns.length - cursor)))
                if r.location == NSNotFound { words = []; wordRanges = []; break }
                wordRanges.append(r)
                cursor = r.location + r.length
            }
        }

        // Chọn cỡ chữ: to nhất mà vẫn vừa ~2 dòng trong bề rộng sân khấu.
        textFont = StageLyricsView.baseFont
        if stageHost.bounds.width > 1 {
            for size: CGFloat in [34, 30, 26, 22] {
                let f = RoundedFont.font(size, index: AppSettings.lyricWeight)
                let h = (text as NSString).boundingRect(
                    with: CGSize(width: stageHost.bounds.width, height: .greatestFiniteMagnitude),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: [.font: f], context: nil).height
                if h <= f.lineHeight * 2.2 || size == 22 {
                    textFont = f
                    break
                }
            }
        }
        plainLabel.font = textFont

        let karaoke = !words.isEmpty && wordRanges.count == words.count
        plainLabel.isHidden = karaoke
        plainLabel.text = karaoke ? "" : text
        wordsHost.isHidden = !karaoke
        wordViews.forEach { $0.removeFromSuperview() }
        wordViews = []
        builtKey = ""
        rebuildWordsIfNeeded()

        // Hiệu ứng đổi dòng: cụm chữ co từ nhỏ rồi nảy về.
        stageHost.alpha = 0
        stageHost.transform = CGAffineTransform(scaleX: 0.9, y: 0.9)
        UIView.animate(withDuration: 0.45, delay: 0, usingSpringWithDamping: 0.62, initialSpringVelocity: 5,
                       options: [.allowUserInteraction, .beginFromCurrentState], animations: {
            self.stageHost.alpha = 1
            self.stageHost.transform = .identity
        }, completion: nil)
    }

    /// Dựng WordView cho từng từ — cùng kỹ thuật NSTextStorage layout của LyricCell.
    private func rebuildWordsIfNeeded() {
        guard !wordsHost.isHidden, stageHost.bounds.width > 1 else { return }
        let key = "\(words.count)|\(wordRanges.count)|\(Int(stageHost.bounds.width))|\(textFont.fontName)"
        if key == builtKey { return }
        builtKey = key
        wordViews.forEach { $0.removeFromSuperview() }
        wordViews = []

        let idx = current
        guard idx >= 0, idx < lines.count else { return }
        let text = lines[idx].text.isEmpty ? "♪" : lines[idx].text
        let width = stageHost.bounds.width
        let storage = NSTextStorage(attributedString: NSAttributedString(string: text,
            attributes: [.font: textFont, .foregroundColor: UIColor.white]))
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        manager.ensureLayout(for: container)
        let ns = text as NSString
        let textHeight = storage.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                              options: [.usesLineFragmentOrigin, .usesFontLeading],
                                              context: nil).height
        let top = max(0, (stageHost.bounds.height - textHeight) / 2)
        for r in wordRanges {
            let glyphs = manager.glyphRange(forCharacterRange: r, actualCharacterRange: nil)
            let rect = manager.boundingRect(forGlyphRange: glyphs, in: container)
            let frame = CGRect(x: rect.minX, y: rect.minY + top, width: ceil(rect.width), height: textFont.lineHeight)
            let v = WordView(frame: frame, text: ns.substring(with: r), font: textFont)
            wordsHost.addSubview(v)
            wordViews.append(v)
        }
    }

    @objc private func tapped() {
        guard current >= 0, current < lines.count else { return }
        let t = lines[current].time - LyricsAlign.totalOffset(for: PlayerEngine.shared.currentSong?.videoId)
        onSeek?(t)
    }
}
