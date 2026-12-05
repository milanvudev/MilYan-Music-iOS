import UIKit

/// Thanh phát nhỏ nổi phía trên thanh tab: ảnh bìa, tên bài, nút phát/tạm dừng và bài kế tiếp. Chạm hoặc vuốt lên để mở màn hình đang phát.
final class MiniPlayerView: UIView {
    private var elastic: ElasticTouch?
    static let height: CGFloat = 62

    var onTap: (() -> Void)?

    /// Ảnh bìa nhỏ (điểm xuất phát/kết thúc của hiệu ứng bay).
    var artImageView: UIImageView { return art }

    private let blur = UIVisualEffectView(effect: UIBlurEffect(style: Theme.blurStyle))
    private let preBlur = UIVisualEffectView(effect: UIBlurEffect(style: Theme.blurStyle))
    private let preBlur2 = UIVisualEffectView(effect: UIBlurEffect(style: Theme.blurStyle))
    private let art = UIImageView()
    private let titleLabel = UILabel()
    private let artistLabel = UILabel()
    private let playButton = ControlButton(type: .custom)
    private let nextButton = ControlButton(type: .custom)
    private let prevButton = ControlButton(type: .custom)
    private var stackRef: UIStackView?
    private let progressTrack = UIView()
    private let progressFill = UIView()
    private var progressTop: NSLayoutConstraint?
    private var progressBottom: NSLayoutConstraint?
    private var shownVideoId: String?
    private let rim = CAGradientLayer()
    private let glassTint = UIView()
    private let rimMask = CAShapeLayer()
    private let edge = CAShapeLayer()

    /// Kiểu Apple Music: thanh phẳng sát tab bar, không viên thuốc kính.
    private var apple: Bool { return UIStyle.appleMusic }

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = Theme.isDark ? 0.45 : 0.16
        layer.shadowRadius = 16
        layer.shadowOffset = CGSize(width: 0, height: 5)

        // Kiểu Apple: chỉ một lớp blur phẳng, bỏ các lớp kính phụ.
        if !Mat.active && !apple {
            for b in [preBlur, preBlur2] { b.clipsToBounds = true; b.isUserInteractionEnabled = false; b.isHidden = !GlassConfig.extraBlur; addSubview(b) }
        }
        blur.translatesAutoresizingMaskIntoConstraints = false
        blur.clipsToBounds = true
        blur.layer.cornerRadius = Mat.active ? 24 : (apple ? 0 : 20)
        addSubview(blur)
        if Mat.active {
            blur.effect = nil
            blur.backgroundColor = tonalColor()
            layer.shadowOpacity = Theme.isDark ? 0.3 : 0.12
            layer.shadowRadius = 10
            layer.shadowOffset = CGSize(width: 0, height: 3)
        }

        if !Mat.active {
            // Cùng nền kính với thanh tab và nút Tìm kiếm để ba khối đồng màu.
            glassTint.frame = blur.contentView.bounds
            glassTint.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            glassTint.isUserInteractionEnabled = false
            blur.contentView.insertSubview(glassTint, at: 0)
            setLook(light: !Theme.isDark)
        }

        if !Mat.active && !apple {
            // Viên thuốc kính như thanh tab: viền sáng ở mép trên và mép dưới.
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
            GlassRim.apply(rim: rim, edge: edge, light: !Theme.isDark)
        }

        art.translatesAutoresizingMaskIntoConstraints = false
        art.contentMode = .scaleAspectFill
        art.clipsToBounds = true
        art.layer.cornerRadius = apple ? Theme.Radius.artwork : 12
        art.backgroundColor = Theme.placeholder
        blur.contentView.addSubview(art)

        titleLabel.font = Theme.bold(15)
        titleLabel.textColor = Theme.primaryText
        artistLabel.font = Theme.regular(13)
        artistLabel.textColor = Theme.secondaryText
        let stack = UIStackView(arrangedSubviews: [titleLabel, artistLabel])
        stack.axis = .vertical
        stack.spacing = 1
        stack.translatesAutoresizingMaskIntoConstraints = false
        blur.contentView.addSubview(stack)

        stackRef = stack
        for button in [prevButton, playButton, nextButton] {
            button.translatesAutoresizingMaskIntoConstraints = false
            button.tintColor = Theme.primaryText
            blur.contentView.addSubview(button)
        }
        nextButton.setImage(Icons.next(26), for: .normal)
        prevButton.setImage(Icons.previous(26), for: .normal)
        prevButton.alpha = 0
        prevButton.isUserInteractionEnabled = false
        prevButton.addTarget(self, action: #selector(prevTapped), for: .touchUpInside)
        playButton.addTarget(self, action: #selector(playTapped), for: .touchUpInside)
        nextButton.addTarget(self, action: #selector(nextTapped), for: .touchUpInside)

        progressTrack.translatesAutoresizingMaskIntoConstraints = false
        progressTrack.backgroundColor = Theme.chip
        progressFill.backgroundColor = Theme.accent
        blur.contentView.addSubview(progressTrack)
        progressTrack.addSubview(progressFill)

        NSLayoutConstraint.activate([
            blur.leadingAnchor.constraint(equalTo: leadingAnchor),
            blur.trailingAnchor.constraint(equalTo: trailingAnchor),
            blur.topAnchor.constraint(equalTo: topAnchor),
            blur.bottomAnchor.constraint(equalTo: bottomAnchor),
            art.leadingAnchor.constraint(equalTo: blur.contentView.leadingAnchor, constant: 11),
            art.centerYAnchor.constraint(equalTo: blur.contentView.centerYAnchor),
            art.widthAnchor.constraint(equalToConstant: 40),
            art.heightAnchor.constraint(equalToConstant: 40),
            stack.leadingAnchor.constraint(equalTo: art.trailingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: playButton.leadingAnchor, constant: -6),
            stack.centerYAnchor.constraint(equalTo: blur.contentView.centerYAnchor),
            nextButton.trailingAnchor.constraint(equalTo: blur.contentView.trailingAnchor, constant: -10),
            nextButton.centerYAnchor.constraint(equalTo: blur.contentView.centerYAnchor),
            nextButton.widthAnchor.constraint(equalToConstant: 44),
            nextButton.heightAnchor.constraint(equalToConstant: 44),
            playButton.trailingAnchor.constraint(equalTo: nextButton.leadingAnchor, constant: -2),
            playButton.centerYAnchor.constraint(equalTo: blur.contentView.centerYAnchor),
            prevButton.trailingAnchor.constraint(equalTo: playButton.leadingAnchor, constant: -2),
            prevButton.centerYAnchor.constraint(equalTo: blur.contentView.centerYAnchor),
            prevButton.widthAnchor.constraint(equalToConstant: 44),
            prevButton.heightAnchor.constraint(equalToConstant: 44),
            playButton.widthAnchor.constraint(equalToConstant: 44),
            playButton.heightAnchor.constraint(equalToConstant: 44),
            progressTrack.leadingAnchor.constraint(equalTo: blur.contentView.leadingAnchor, constant: 16),
            progressTrack.trailingAnchor.constraint(equalTo: blur.contentView.trailingAnchor, constant: -16),
            progressTrack.heightAnchor.constraint(equalToConstant: 2)
        ])
        // Kiểu Apple Music: vạch tiến trình nằm ở mép trên thanh; kiểu kính: mép dưới.
        progressTop = progressTrack.topAnchor.constraint(equalTo: blur.contentView.topAnchor)
        progressBottom = progressTrack.bottomAnchor.constraint(equalTo: blur.contentView.bottomAnchor)
        (apple ? progressTop : progressBottom)?.isActive = true

        elastic = ElasticTouch(attachedTo: self, pressedScale: 1.04, reach: 16, stretch: 0.07)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        let swipe = UISwipeGestureRecognizer(target: self, action: #selector(tapped))
        swipe.direction = .up
        addGestureRecognizer(swipe)

        NotificationCenter.default.addObserver(self, selector: #selector(timeChanged),
                                               name: .playerTimeChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(accentChanged), name: .accentChanged, object: nil)
    }

    /// Nền tonal Material 3: màu bề mặt pha một chút màu nhấn.
    private func tonalColor() -> UIColor {
        return Mat.mix(Theme.isDark ? UIColor(white: 0.13, alpha: 1) : UIColor(white: 0.97, alpha: 1), Theme.accent, Theme.isDark ? 0.16 : 0.12)
    }

    @objc private func accentChanged() {
        UIView.animate(withDuration: 0.5) {
            self.progressFill.backgroundColor = Theme.accent
            if Mat.active { self.blur.backgroundColor = self.tonalColor() }
        }
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let radius: CGFloat = Mat.active ? 24 : (apple ? 0 : bounds.height / 2)
        blur.layer.cornerRadius = radius
        for b in [preBlur, preBlur2] { b.frame = bounds; b.layer.cornerRadius = radius }
        if !Mat.active && !apple { for b in [preBlur, preBlur2, blur] { b.stripTint() } }
        layer.shadowPath = apple ? nil : UIBezierPath(roundedRect: bounds, cornerRadius: radius).cgPath
        if !apple {
            GlassRim.layoutEdge(edge, bounds: bounds, radius: radius)
            rim.frame = bounds
            rimMask.path = UIBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), cornerRadius: radius).cgPath
        }
        updateProgress()
    }

    @objc private func tapped() { onTap?() }

    @objc private func playTapped() {
        Haptics.tap()
        PlayerEngine.shared.togglePlayPause()
    }

    /// Thu gọn (giữa hai nút tròn): bỏ tên bài + nghệ sĩ, thay bằng nút quay lại bài trước.
    func setCompact(_ on: Bool, animated: Bool) {
        let changes = {
            self.stackRef?.alpha = on ? 0 : 1
            self.prevButton.alpha = on ? 1 : 0
        }
        prevButton.isUserInteractionEnabled = on
        if animated { UIView.animate(withDuration: 0.25, delay: 0, options: [.allowUserInteraction], animations: changes, completion: nil) } else { changes() }
    }

    func setLook(light: Bool) {
        guard !Mat.active else { return }
        blur.effect = GlassFX.effect(light: light)
        preBlur.effect = GlassFX.effect(light: light)
        preBlur2.effect = GlassFX.effect(light: light)
        for b in [preBlur, preBlur2, blur] { b.stripTint() }
        GlassRim.apply(rim: rim, edge: edge, light: light)
        glassTint.backgroundColor = light ? UIColor(white: 1, alpha: 0.22) : UIColor(white: 0.04, alpha: 0.22)
    }

    @objc private func prevTapped() {
        Haptics.tap()
        prevButton.nudge(-8)
        PlayerEngine.shared.previous()
    }

    @objc private func nextTapped() {
        Haptics.tap()
        nextButton.nudge(8)
        PlayerEngine.shared.next()
    }

    @objc private func timeChanged() {
        updateProgress()
    }

    private func updateProgress() {
        let engine = PlayerEngine.shared
        let fraction = engine.duration > 0 ? CGFloat(min(1, max(0, engine.currentTime / engine.duration))) : 0
        progressFill.frame = CGRect(x: 0, y: 0, width: progressTrack.bounds.width * fraction, height: 2)
    }

    func update() {
        let engine = PlayerEngine.shared
        guard let song = engine.currentSong else { return }
        titleLabel.text = song.title
        artistLabel.text = engine.isLoading ? L("Đang tải…") : song.artist
        let icon = engine.isPlaying ? Icons.pause(26) : Icons.play(26)
        playButton.setImageAnimated(icon)
        if shownVideoId != song.videoId {
            shownVideoId = song.videoId
            art.image = nil
        }
        if let image = engine.artwork {
            if art.image !== image {
                UIView.transition(with: art, duration: 0.3, options: .transitionCrossDissolve, animations: {
                    self.art.image = image
                }, completion: nil)
            }
            if let tone = image.songTone() {
                UIView.animate(withDuration: 0.4) { self.progressFill.backgroundColor = tone }
            }
        }
        updateProgress()
    }
}
