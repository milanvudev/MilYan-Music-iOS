import UIKit

/// Bố cục xoay ngang: nút quay lại góc trái + bìa vuông bo tròn + lời bên phải.
/// Chạm vào bìa: bìa phóng to nhẹ, lời ẩn đi và panel điều khiển hiện ra
/// (tên bài, thông số, thanh tua, nút phát/dừng); chạm lại để thu về.
final class LandscapeStage: UIView {
    let cover = UIImageView()
    private let coverShadow = UIView()   // bóng đặt ở lớp riêng: lớp bìa cần cắt bo góc nên không thể vừa đổ bóng vừa cắt
    let close = ControlButton(type: .custom)

    /// Panel chi tiết (ẩn mặc định) — chiếm vùng lời khi đang mở.
    let detail = UIView()
    let titleLabel = MarqueeLabel()
    let statsLabel = UILabel()
    let nextLabel = UILabel()
    let progress = ProgressBar()
    private let elapsed = UILabel()
    private let remaining = UILabel()
    let playBtn = ControlButton(type: .custom)
    let prevBtn = ControlButton(type: .custom)
    let nextBtn = ControlButton(type: .custom)

    var onToggleExpand: ((Bool) -> Void)?
    private(set) var expanded = false
    private var playScale = CGAffineTransform.identity

    override init(frame: CGRect) {
        super.init(frame: frame)
        cover.contentMode = .scaleAspectFill
        cover.clipsToBounds = true
        cover.layer.cornerRadius = 16
        cover.backgroundColor = UIColor(white: 0.15, alpha: 1)
        cover.isUserInteractionEnabled = true
        let tap = UITapGestureRecognizer(target: self, action: #selector(coverTapped))
        cover.addGestureRecognizer(tap)
        coverShadow.backgroundColor = .clear
        coverShadow.layer.shadowColor = UIColor.black.cgColor
        coverShadow.layer.shadowOpacity = 0.4
        coverShadow.layer.shadowRadius = 22
        coverShadow.layer.shadowOffset = CGSize(width: 0, height: 10)
        close.setImage(Icons.chevronDown(24), for: .normal)
        close.tintColor = .white

        titleLabel.label.font = RoundedFont.font(20, index: 6)
        titleLabel.label.textColor = .white
        statsLabel.font = RoundedFont.font(12, index: 5)
        statsLabel.textColor = UIColor(white: 1, alpha: 0.55)
        statsLabel.textAlignment = .center
        nextLabel.font = RoundedFont.font(12, index: 5)
        nextLabel.textColor = UIColor(white: 1, alpha: 0.55)
        nextLabel.textAlignment = .left
        nextLabel.numberOfLines = 1
        nextLabel.lineBreakMode = .byTruncatingTail
        nextLabel.isHidden = true
        for l in [elapsed, remaining] {
            l.font = RoundedFont.font(12, index: 5)
            l.textColor = UIColor(white: 1, alpha: 0.7)
        }
        elapsed.text = "0:00"
        elapsed.textAlignment = .left
        remaining.text = "-:--"
        remaining.textAlignment = .right
        progress.onScrub = { [weak self] v, ended in self?.onScrub?(v, ended) }
        playBtn.setImage(Icons.pause(52), for: .normal)
        playBtn.tintColor = .white
        nextBtn.setImage(Icons.next(40), for: .normal)
        nextBtn.tintColor = .white
        prevBtn.setImage(Icons.previous(40), for: .normal)
        prevBtn.tintColor = .white
        detail.addSubview(titleLabel)
        detail.addSubview(statsLabel)
        detail.addSubview(nextLabel)
        detail.addSubview(progress)
        detail.addSubview(elapsed)
        detail.addSubview(remaining)
        detail.addSubview(playBtn)
        detail.addSubview(nextBtn)
        detail.addSubview(prevBtn)
        detail.alpha = 0
        detail.isHidden = true
        detail.isUserInteractionEnabled = false

        addSubview(coverShadow)
        addSubview(cover)
        addSubview(close)
        addSubview(detail)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) chưa được hỗ trợ") }

    /// Ẩn/hiện cụm bìa (kiểu lời "sóng biển" không dùng bìa — lời chạy giữa màn hình).
    /// Khi ẩn, chạm vào vùng bìa cũng phải xuyên qua để lời phía dưới nhận được.
    func setCoverVisible(_ on: Bool) {
        cover.isHidden = !on
        coverShadow.isHidden = !on
    }

    var onScrub: ((Double, Bool) -> Void)?

    /// Chỉ nút đóng, bìa (chạm để thu/mở panel) và panel đang mở nhận chạm;
    /// vùng trống để lời phía sau cuộn được. `detail` phủ full màn và nằm trên
    /// cùng nên phải tự trả view theo vùng — nếu để super.hitTest quyết định,
    /// mọi chạm đều rơi vào detail và bìa không bấm thu được panel.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if close.frame.contains(point) { return close }
        if !cover.isHidden && cover.frame.contains(point) { return cover }
        if expanded && point.x > bounds.width * 0.44 {
            let hit = super.hitTest(point, with: event)
            // Bỏ qua chính detail/coverShadow/nền — chỉ nhận phần tử con thật
            // (progress bar, nút phát); chỗ trống thì cho lời phía dưới xử lý.
            return (hit === detail || hit === coverShadow || hit === self) ? nil : hit
        }
        return nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let safe = safeAreaInsets
        let w = bounds.width, h = bounds.height
        detail.frame = bounds
        // Vùng bìa chiếm ~44% chiều ngang bên trái, khớp với lyricsLeading trong NowPlaying.
        // Bìa nhỏ hơn một chút (0.8) để chừa chỗ cho panel khi phóng to.
        let left = max(safe.left, 12) + 8
        let right = w * 0.44 - 8
        let zoneW = max(160, right - left)
        let availH = h - max(safe.top, 8) - max(safe.bottom, 10) - 32
        let s = max(64, min(zoneW, availH)) * 0.8
        let x = left + (zoneW - s) / 2
        let y = max(safe.top, 8) + 16 + max(0, (availH - s) / 2)
        let keepT = cover.transform
        cover.transform = .identity
        coverShadow.transform = .identity
        cover.frame = CGRect(x: x, y: y, width: s, height: s)
        cover.transform = keepT
        cover.layer.cornerRadius = s * 0.05
        cover.layer.masksToBounds = true
        coverShadow.frame = cover.frame
        coverShadow.transform = keepT
        coverShadow.layer.shadowPath = UIBezierPath(roundedRect: coverShadow.bounds, cornerRadius: cover.layer.cornerRadius).cgPath
        close.frame = CGRect(x: max(safe.left, 12) + 2, y: max(safe.top, 8) + 4, width: 44, height: 44)

        // Panel chi tiết: cột giữa dọc ở vùng phải (nơi lời đang chiếm).
        let dx = w * 0.44 + 24
        let dw = max(160, w - dx - max(safe.right, 12) - 8)
        let colH: CGFloat = 30 + 6 + 15 + 12 + 14 + 4 + 30 + 8 + 14 + 16 + 64
        let top = max(safe.top, 8) + 16
        var py = top + max(0, (h - top - max(safe.bottom, 10) - colH) / 2)
        titleLabel.frame = CGRect(x: dx, y: py, width: dw, height: 30)
        py += 36
        statsLabel.frame = CGRect(x: dx, y: py, width: dw, height: 15)
        py += 21
        nextLabel.frame = CGRect(x: dx, y: py, width: dw, height: 14)
        py += 18
        progress.frame = CGRect(x: dx, y: py, width: dw, height: 30)
        py += 38
        elapsed.frame = CGRect(x: dx, y: py, width: dw / 2, height: 14)
        remaining.frame = CGRect(x: dx + dw / 2, y: py, width: dw / 2, height: 14)
        py += 22
        // Ba nút tua lùi – phát/dừng – tua tới canh giữa.
        let mid = dx + dw / 2
        let gap: CGFloat = 76
        playBtn.frame = CGRect(x: 0, y: 0, width: 64, height: 64)
        playBtn.center = CGPoint(x: mid, y: py + 32)
        prevBtn.frame = CGRect(x: 0, y: 0, width: 52, height: 52)
        prevBtn.center = CGPoint(x: mid - gap, y: py + 32)
        nextBtn.frame = CGRect(x: 0, y: 0, width: 52, height: 52)
        nextBtn.center = CGPoint(x: mid + gap, y: py + 32)
    }

    @objc private func coverTapped() {
        expanded.toggle()
        onToggleExpand?(expanded)
        detail.isHidden = false
        detail.isUserInteractionEnabled = expanded
        UIView.animate(withDuration: 0.45, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0.4,
                       options: [.allowUserInteraction, .beginFromCurrentState], animations: {
            self.applyCoverTransform()
            self.detail.alpha = self.expanded ? 1 : 0
        }, completion: { _ in
            if !self.expanded {
                self.detail.isHidden = true
                self.detail.isUserInteractionEnabled = false
            }
        })
    }

    /// Transform bìa = co giãn khi tạm dừng × phóng to khi panel mở.
    private func applyCoverTransform() {
        let s: CGFloat = expanded ? 1.18 : 1
        cover.transform = playScale.scaledBy(x: s, y: s)
        coverShadow.transform = cover.transform
    }

    func set(image: UIImage?) {
        guard let image = image, cover.image !== image else { return }
        UIView.transition(with: cover, duration: 0.4, options: .transitionCrossDissolve, animations: { self.cover.image = image }, completion: nil)
    }

    func setTime(fraction: Double, elapsedText: String, remainingText: String) {
        if !progress.isDragging { progress.value = fraction }
        elapsed.text = elapsedText
        remaining.text = remainingText
    }

    func setPlaying(_ playing: Bool) {
        playBtn.setImageAnimated(playing ? Icons.pause(52) : Icons.play(52))
        // Như video iOS: tạm dừng thì bìa co lại và tối đi, phát thì nở ra có nảy nhẹ.
        playScale = playing ? .identity : CGAffineTransform(scaleX: 0.84, y: 0.84)
        UIView.animate(withDuration: 0.55, delay: 0, usingSpringWithDamping: playing ? 0.6 : 0.85, initialSpringVelocity: 0.5,
                       options: [.allowUserInteraction, .beginFromCurrentState], animations: {
            self.applyCoverTransform()
            self.cover.alpha = playing ? 1 : 0.72
        }, completion: nil)
    }
}
