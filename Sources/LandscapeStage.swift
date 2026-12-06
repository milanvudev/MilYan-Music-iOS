import UIKit

/// Bố cục xoay ngang tối giản: nút quay lại ở góc trái + bìa vuông bo tròn;
/// lời bài hát do NowPlayingViewController đặt ở nửa phải. Mọi chức năng khác
/// (tiến trình, điều khiển phát, tiện ích) chỉ hiện ở bố cục dọc.
final class LandscapeStage: UIView {
    let cover = UIImageView()
    private let coverShadow = UIView()   // bóng đặt ở lớp riêng: lớp bìa cần cắt bo góc nên không thể vừa đổ bóng vừa cắt
    let close = ControlButton(type: .custom)

    override init(frame: CGRect) {
        super.init(frame: frame)
        cover.contentMode = .scaleAspectFill
        cover.clipsToBounds = true
        cover.layer.cornerRadius = 16
        cover.backgroundColor = UIColor(white: 0.15, alpha: 1)
        coverShadow.backgroundColor = .clear
        coverShadow.layer.shadowColor = UIColor.black.cgColor
        coverShadow.layer.shadowOpacity = 0.4
        coverShadow.layer.shadowRadius = 22
        coverShadow.layer.shadowOffset = CGSize(width: 0, height: 10)
        close.setImage(Icons.chevronDown(24), for: .normal)
        close.tintColor = .white
        addSubview(coverShadow)
        addSubview(cover)
        addSubview(close)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) chưa được hỗ trợ") }

    /// Chỉ nút đóng nhận chạm; bìa và vùng trống để lời phía sau cuộn được.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard close.frame.contains(point) else { return nil }
        return super.hitTest(point, with: event)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let safe = safeAreaInsets
        let w = bounds.width, h = bounds.height
        // Vùng bìa chiếm ~44% chiều ngang bên trái, khớp với lyricsLeading trong NowPlaying.
        let left = max(safe.left, 12) + 8
        let right = w * 0.44 - 8
        let zoneW = max(160, right - left)
        let availH = h - max(safe.top, 8) - max(safe.bottom, 10) - 32
        let s = max(80, min(zoneW, availH))
        let x = left + (zoneW - s) / 2
        let y = max(safe.top, 8) + 16 + max(0, (availH - s) / 2)
        let keepT = cover.transform
        cover.transform = .identity
        coverShadow.transform = .identity
        cover.frame = CGRect(x: x, y: y, width: s, height: s)
        cover.transform = keepT
        cover.layer.cornerRadius = s * 0.045
        cover.layer.masksToBounds = true
        coverShadow.frame = cover.frame
        coverShadow.transform = keepT
        coverShadow.layer.shadowPath = UIBezierPath(roundedRect: coverShadow.bounds, cornerRadius: cover.layer.cornerRadius).cgPath
        close.frame = CGRect(x: max(safe.left, 12) + 2, y: max(safe.top, 8) + 4, width: 44, height: 44)
    }

    func set(image: UIImage?) {
        guard let image = image, cover.image !== image else { return }
        UIView.transition(with: cover, duration: 0.4, options: .transitionCrossDissolve, animations: { self.cover.image = image }, completion: nil)
    }

    func setPlaying(_ playing: Bool) {
        // Như video iOS: tạm dừng thì bìa co lại và tối đi, phát thì nở ra có nảy nhẹ.
        let t = playing ? CGAffineTransform.identity : CGAffineTransform(scaleX: 0.84, y: 0.84)
        UIView.animate(withDuration: 0.55, delay: 0, usingSpringWithDamping: playing ? 0.6 : 0.85, initialSpringVelocity: 0.5,
                       options: [.allowUserInteraction, .beginFromCurrentState], animations: {
            self.cover.transform = t
            self.coverShadow.transform = t
            self.cover.alpha = playing ? 1 : 0.72
        }, completion: nil)
    }
}
