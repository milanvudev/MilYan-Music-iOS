import UIKit
import MediaPlayer
import AVKit

/// Chuyển cảnh mở/đóng màn hình đang phát: trượt lên bằng lò xo, nền phía sau thu nhỏ nhẹ.
final class NowPlayingTransition: NSObject, UIViewControllerTransitioningDelegate {
    func animationController(forPresented presented: UIViewController, presenting: UIViewController,
                             source: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        return NowPlayingAnimator(presenting: true)
    }

    func animationController(forDismissed dismissed: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        return NowPlayingAnimator(presenting: false)
    }
}

final class NowPlayingAnimator: NSObject, UIViewControllerAnimatedTransitioning {
    private let presenting: Bool

    init(presenting: Bool) {
        self.presenting = presenting
    }

    func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval {
        return presenting ? 0.65 : 0.55
    }

    /// Khung ảnh bìa của thanh phát nhỏ, tính theo toạ độ của container.
    private func miniArtFrame(in container: UIView) -> CGRect {
        if let art = RootViewController.shared?.miniArtView, let parent = art.superview {
            return parent.convert(art.frame, to: container)
        }
        return CGRect(x: 22, y: container.bounds.height - 110, width: 42, height: 42)
    }

    func animateTransition(using transitionContext: UIViewControllerContextTransitioning) {
        let container = transitionContext.containerView
        let miniArt = RootViewController.shared?.miniArtView
        let duration = transitionDuration(using: transitionContext)

        if presenting {
            guard let toVC = transitionContext.viewController(forKey: .to) as? NowPlayingViewController,
                  let toView = transitionContext.view(forKey: .to) else {
                transitionContext.completeTransition(false)
                return
            }
            toView.frame = container.bounds
            container.addSubview(toView)
            toView.layoutIfNeeded()

            let realArt = toVC.artImageView
            let target = realArt.superview?.convert(realArt.frame, to: container) ?? container.bounds
            let start = miniArtFrame(in: container)

            // Ảnh bìa "bay" từ thanh phát nhỏ lên vị trí bìa lớn.
            let flying = UIImageView(image: realArt.image ?? miniArt?.image)
            flying.contentMode = .scaleAspectFill
            flying.clipsToBounds = true
            flying.backgroundColor = UIColor(white: 0.1, alpha: 1)
            // Bìa bay nằm DƯỚI dải mờ và nền màu (không đè lên hiệu ứng). Nó là con của màn hình đang trượt lên,
            // nên toạ độ xuất phát lùi đúng bằng quãng trượt để trên màn hình vẫn đi từ thanh phát nhỏ tới bìa lớn.
            let slide = container.bounds.height
            flying.frame = start.offsetBy(dx: 0, dy: -slide)
            flying.layer.cornerRadius = 10
            toVC.insertBelowBlur(flying)
            realArt.alpha = 0
            miniArt?.alpha = 0

            // Không rasterize: các lớp làm mờ (blur) không chụp được, rasterize làm dải mờ biến mất rồi bật lên đột ngột.
            // Dải mờ trượt lên cùng cả màn hình, luôn hiển thị đủ (không đổi alpha của lớp làm mờ vì iOS 12 vẽ sai).
            toView.transform = CGAffineTransform(translationX: 0, y: slide)
            UIView.animate(withDuration: duration, delay: 0, usingSpringWithDamping: 1.0, initialSpringVelocity: 0,
                           options: [.curveEaseOut], animations: {
                toView.transform = CGAffineTransform.identity
                flying.frame = target
                flying.layer.cornerRadius = 0
            }, completion: { _ in
                realArt.alpha = 1
                UIView.animate(withDuration: 0.18, animations: { flying.alpha = 0 }, completion: { _ in flying.removeFromSuperview() })
                transitionContext.completeTransition(!transitionContext.transitionWasCancelled)
            })

        } else {
            guard let fromVC = transitionContext.viewController(forKey: .from) as? NowPlayingViewController,
                  let fromView = transitionContext.view(forKey: .from) else {
                transitionContext.completeTransition(false)
                return
            }
            let realArt = fromVC.artImageView
            let start = realArt.superview?.convert(realArt.frame, to: container) ?? container.bounds
            let end = miniArtFrame(in: container)

            // Ảnh bìa thu nhỏ bay về thanh phát nhỏ + hiệu ứng scale/fade giống Apple Music.
            let flying = UIImageView(image: realArt.image ?? miniArt?.image)
            flying.contentMode = .scaleAspectFill
            flying.clipsToBounds = true
            flying.backgroundColor = UIColor(white: 0.1, alpha: 1)
            flying.frame = start
            flying.layer.cornerRadius = 0
            let slide = container.bounds.height
            if fromVC.isCoverMode {
                fromVC.insertBelowBlur(flying)
            } else {
                // Đang bật lời: nền màu phủ kín nên bìa bay phải nằm trên mới nhìn thấy.
                container.addSubview(flying)
            }
            realArt.alpha = 0
            miniArt?.alpha = 0
            // Thêm hiệu ứng scale giảm dần + fade để giống Apple Music hơn.
            UIView.animate(withDuration: duration, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0.2,
                           options: [.curveEaseInOut], animations: {
                fromView.transform = CGAffineTransform(translationX: 0, y: slide)
                fromView.alpha = 0.3
                flying.frame = flying.superview === container ? end : end.offsetBy(dx: 0, dy: -slide)
                flying.layer.cornerRadius = 10
                flying.transform = CGAffineTransform(scaleX: 0.85, y: 0.85)
            }, completion: { _ in
                flying.removeFromSuperview()
                miniArt?.alpha = 1
                transitionContext.completeTransition(!transitionContext.transitionWasCancelled)
                RootViewController.shared?.scheduleWarmNowPlaying()
            })
        }
    }
}

/// Màn hình đang phát kiểu Apple Music: bìa (hoặc video MV) tràn màn hình, dải mờ phía dưới các nút;
/// bật lời thì chuyển sang nền màu chuyển động, sau 5 giây không chạm thì lời phủ toàn màn hình.
final class NowPlayingViewController: UIViewController {
    let transition = NowPlayingTransition()

    private enum Mode { case cover, lyrics, immersive }
    private var mode: Mode = .cover
    private static let green = Theme.accent   // màu nhấn của Mochy
    private var tone = UIColor.white           // màu nhấn lấy từ ảnh bìa
    private var toneLight: UIColor { return tone.mixed(with: .white, amount: 0.3) }   // bản sáng hơn cho nút
    private var weightPanel: WeightPanel?
    private var coverLuminance: CGFloat = 0.2   // độ sáng phần dưới ảnh bìa
    /// Nền phía dưới (khi chưa bật lời) có sáng không: theo cài đặt hoặc tự động theo ảnh bìa.
    private var backdropLight: Bool {
        switch AppSettings.playerBlur {
        case .light: return true
        case .dark: return false
        case .auto: return false   // tự động: màu dải dưới đồng bộ với nền lời (tối, theo bảng màu bìa)
        }
    }
    /// Nền sáng thì nút/chữ dùng màu tối (lấy tông của bìa), nền tối thì dùng bản sáng.
    private var iconColor: UIColor {
        return mode == .cover && backdropLight ? tone.mixed(with: .black, amount: 0.65) : toneLight
    }

    private let mediaView = UIView()
    private let artView = UIImageView()
    private let backFill = UIImageView()   // bản mờ của bìa phủ kín màn hình, nằm sau bìa vuông
    private let artFade = CAGradientLayer()
    private let video = VideoBackdrop()
    private let fluidView = FluidBackgroundView()
    private let bandBlur = ProgressiveBlurView(layers: 4)
    private let bandShade = GradientView()
    private let topShade = GradientView()
    private let dragZone = UIView()
    private let lyricsView = LyricsView()
    private let stage = LandscapeStage()
    private var lyricsLeading: NSLayoutConstraint?
    private var isLandscape = false
    private var modeBeforeLandscape: Mode = .cover

    private let chevron = GlassView(tint: nil)
    private let artistGlass = GlassView(tint: nil)
    private let moreGlass = GlassView(tint: nil)
    /// Thanh karaoke dọc: thanh mảnh với nút kéo, nhỏ lời/nhạc.
    private let karaokeBar = UIView()
    private let karaokeKnob = UIView()
    private var karaokePan: UIPanGestureRecognizer?
    /// Nút tròn nhỏ trên hàng trên: tải xuống + thêm vào playlist (cạnh nút nghệ sĩ).
    private let dlGlass = GlassView(tint: nil)
    private let listGlass = GlassView(tint: nil)
    /// Nút cảm ứng nhạc ở góc phải ngoài cùng.
    private let hapticsGlass = GlassView(tint: nil)
    /// Quầng sáng sau nút phát, đập theo nhạc — ở cả chế độ dọc lẫn ngang.
    private let beatRing = BeatRing()
    private let infoA = InfoRow(withThumb: false)
    private let infoB = InfoRow(withThumb: true, compact: true, translate: true)

    private let progress = ProgressBar()
    private let elapsedLabel = UILabel()
    private let remainingLabel = UILabel()
    private let statsLabel = UILabel()
    private let shuffleButton = ControlButton(type: .custom)
    private let shuffleDot = UIView()
    private let prevButton = ControlButton(type: .custom)
    private let playButton = ControlButton(type: .custom)
    private let nextButton = ControlButton(type: .custom)
    private let repeatButton = ControlButton(type: .custom)
    private let lyricsButton = ControlButton(type: .custom)
    private let deviceButton = ControlButton(type: .custom)
    private let routePicker = AVRoutePickerView()
    private let queueButton = ControlButton(type: .custom)
    /// Tên thiết bị tai nghe đang cắm/nghe — ghi nhỏ ở dưới cùng màn hình.
    private let routeLabel = UILabel()

    private var chromeTop: [UIView] = []
    private var chromeBottom: [UIView] = []
    private var lyricsTop: NSLayoutConstraint?
    private var lyricsBottom: NSLayoutConstraint?
    private var artPan: UIPanGestureRecognizer?

    private var shownVideoId: String?
    private var shownArtwork: UIImage?
    private var lyricsVideoId: String?
    private var idleTimer: Timer?
    private var suppressSeekUntil = Date.distantPast
    private var videoReady = false
    private var hasVideoBackdrop = false   // bài hiện tại có/đang tải video nền
    private var deadVideoKeys = Set<String>()   // link video đã chết (throttle/403), không thử lại

    /// Ảnh bìa lớn (dùng cho hiệu ứng bay giữa thanh phát nhỏ và màn hình đang phát).
    var artImageView: UIImageView { return artView }

    /// Chèn một view ngay dưới dải mờ (trên bìa nền, dưới nền màu và mờ) cho các hiệu ứng bìa bay.
    func insertBelowBlur(_ v: UIView) {
        loadViewIfNeeded()
        view.insertSubview(v, belowSubview: bandBlur)
    }

    var isCoverMode: Bool { return mode == .cover }

    /// Bìa lớn co về ảnh nhỏ cạnh tên bài (bật lời) hoặc ngược lại; bay ở dưới lớp nền màu.
    private func flyCover(toLyrics: Bool) {
        guard let image = artView.image, !isLandscape, infoB.thumb.superview != nil else { return }
        view.layoutIfNeeded()
        let big = mediaView.convert(artView.frame, to: view)
        let small = infoB.thumb.superview!.convert(infoB.thumb.frame, to: view)
        let f = UIImageView(image: image)
        f.contentMode = .scaleAspectFill
        f.clipsToBounds = true
        f.frame = toLyrics ? big : small
        f.layer.cornerRadius = toLyrics ? 0 : 14
        view.insertSubview(f, belowSubview: bandBlur)
        UIView.animate(withDuration: 0.55, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0,
                       options: [.curveEaseInOut], animations: {
            f.frame = toLyrics ? small : big
            f.layer.cornerRadius = toLyrics ? 14 : 0
        }, completion: { _ in
            UIView.animate(withDuration: 0.2, animations: { f.alpha = 0 }, completion: { _ in f.removeFromSuperview() })
        })
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { return .lightContent }

    override func loadView() {
        let root = PlayerRootView()
        root.onTouch = { [weak self] in self?.userTouched() }
        view = root
    }

    private let mixBanner = MixBanner()

    @objc private func mixChanged() {
        if mixBanner.superview == nil {
            guard PlayerEngine.shared.mixing != nil else { return }
            mixBanner.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(mixBanner)
            NSLayoutConstraint.activate([
                mixBanner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
                mixBanner.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 48),
            ])
        }
        view.bringSubviewToFront(mixBanner)
        mixBanner.show(PlayerEngine.shared.mixing)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.black
        buildLayout()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(updateReverbIndicator), name: .reverbChanged, object: nil)
        updateReverbIndicator()
        center.addObserver(self, selector: #selector(stateChanged), name: .playerStateChanged, object: nil)
        center.addObserver(self, selector: #selector(mixChanged), name: .playerMixChanged, object: nil)
        center.addObserver(self, selector: #selector(timeChanged), name: .playerTimeChanged, object: nil)
        center.addObserver(self, selector: #selector(libraryChanged), name: .libraryChanged, object: nil)
        center.addObserver(self, selector: #selector(libraryChanged), name: .downloadChanged, object: nil)
        center.addObserver(self, selector: #selector(hapticsStatusChanged), name: .appleHapticsStatusChanged, object: nil)
        center.addObserver(self, selector: #selector(audioRouteChanged), name: AVAudioSession.routeChangeNotification, object: nil)
        stateChanged()
        beatRing.attach(behind: playButton, padding: 16)
        apply(mode: .cover, animated: false)
        fluidView.setReveal(.hidden, animated: false)   // dải màu sẽ trồi lên khi màn hình hiện xong
        // Chạm/kéo nhẹ trên nền như chạm mặt nước: toả các vòng gợn mờ theo ngón tay.
        WaterRippleFX.attach(to: view)
    }

    private var didAppearOnce = false

    /// Gọi ngay trước khi hiện (bản dựng sẵn có thể đã cũ so với cài đặt/giờ hiện tại).
    func prepareForPresent() {
        _ = view
        refreshBackdrop(animated: false)
        refreshHidesPast()
        timeChanged()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        OrientationPolicy.allowLandscape = true
        refreshHidesPast()
        updateWaveStyle()   // kiểu lời ngang có thể vừa đổi trong Cài đặt
        updateRouteLabel()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if presentedViewController == nil {
            OrientationPolicy.allowLandscape = false
            UIViewController.attemptRotationToDeviceOrientation()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        mixChanged()
        if !didAppearOnce {
            didAppearOnce = true
            if mode == .cover { fluidView.setReveal(.band, animated: true) }
            refreshVideo()
        }
        // viewDidDisappear đã detach — gắn lại vòng beat (trước đây mất hẳn sau lần đóng đầu).
        beatRing.attach(behind: playButton, padding: 16)
        beatRing.setEnabled(mode == .cover)
    }

    deinit {
        idleTimer?.invalidate()
        statsTimer?.invalidate()
        video.stop()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        lyricsView.setRunning(false)
        idleTimer?.invalidate()
        video.stop()
        beatRing.detach()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let w = view.bounds.width, h = view.bounds.height
        mediaView.frame = view.bounds
        backFill.frame = mediaView.bounds
        // Bìa vuông rộng hết chiều ngang, phần đáy mờ dần vào nền; xoay ngang không dùng.
        artView.frame = CGRect(x: 0, y: 0, width: w, height: min(w, h))
        artFade.frame = artView.bounds
        video.layer.frame = mediaView.bounds
        let bandTop = h * 0.42
        bandBlur.frame = CGRect(x: 0, y: bandTop, width: w, height: h - bandTop)
        bandShade.frame = bandBlur.frame
        topShade.frame = CGRect(x: 0, y: 0, width: w, height: 170)
        stage.frame = view.bounds
        let landscape = w > h
        if landscape != isLandscape { setLandscape(landscape) }
        updateKaraokeKnob()
        updateLyricsFrame()
    }

    // MARK: - Dựng giao diện

    private func icon(_ button: UIButton, _ image: UIImage, _ action: Selector) {
        button.translatesAutoresizingMaskIntoConstraints = false
        button.setImage(image, for: .normal)
        button.tintColor = .white
        button.addTarget(self, action: action, for: .touchUpInside)
    }

    private func buildLayout() {
        // Lớp nền: bìa/video, nền màu chuyển động, dải mờ, bóng đổ.
        mediaView.frame = view.bounds
        view.addSubview(mediaView)
        artView.contentMode = .scaleAspectFill
        artView.clipsToBounds = true
        artView.backgroundColor = UIColor(white: 0.1, alpha: 1)
        backFill.contentMode = .scaleAspectFill
        backFill.clipsToBounds = true
        backFill.backgroundColor = UIColor(white: 0.06, alpha: 1)
        backFill.isHidden = true
        mediaView.addSubview(backFill)
        mediaView.addSubview(artView)
        artFade.colors = [UIColor.white.cgColor, UIColor.white.cgColor, UIColor.clear.cgColor]
        artFade.locations = [0, 0.8, 1]
        artView.layer.mask = artFade
        video.layer.opacity = 0
        mediaView.layer.addSublayer(video.layer)
        video.onReadyChanged = { [weak self] ready in
            guard let self = self else { return }
            self.videoReady = ready
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.6)
            self.video.layer.opacity = ready ? 1 : 0
            CATransaction.commit()
        }
        video.onFailed = { [weak self] in
            // Link video chết (YouTube throttle): đánh dấu key chết, rơi về ảnh bìa nét —
            // không để nền mờ phóng to và không reload lặp lại link đã chết.
            guard let self = self else { return }
            if let k = self.video.key { self.deadVideoKeys.insert(k) }
            guard self.hasVideoBackdrop else { return }
            self.hasVideoBackdrop = false
            self.updateBackdropFill()
        }

        fluidView.frame = view.bounds
        fluidView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        fluidView.setReveal(.hidden, animated: false)

        bandBlur.isUserInteractionEnabled = false
        view.addSubview(bandBlur)
        view.addSubview(fluidView)   // nằm trên lớp mờ: dải màu phủ lên phần ảnh đã mờ
        bandShade.isUserInteractionEnabled = false
        bandShade.gradientLayer.colors = [UIColor.clear.cgColor, UIColor(white: 0, alpha: 0.32).cgColor]
        bandShade.gradientLayer.locations = [0.3, 1]
        view.addSubview(bandShade)
        topShade.isUserInteractionEnabled = false
        topShade.gradientLayer.colors = [UIColor(white: 0, alpha: 0.45).cgColor, UIColor.clear.cgColor]
        view.addSubview(topShade)

        lyricsView.translatesAutoresizingMaskIntoConstraints = false
        lyricsView.alpha = 0
        lyricsView.onSeek = { [weak self] time in
            guard let self = self, Date() > self.suppressSeekUntil else { return }
            PlayerEngine.shared.seek(to: time)
        }
        lyricsView.onInteraction = { [weak self] in self?.scheduleIdle() }
        view.addSubview(lyricsView)

        // Nhấn đúp lên vùng nội dung: tim bay lên kiểu TikTok + yêu thích bài hát.
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(doubleTapped(_:)))
        doubleTap.numberOfTapsRequired = 2
        view.addGestureRecognizer(doubleTap)

        stage.alpha = 0
        stage.isHidden = true
        stage.close.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        stage.playBtn.addTarget(self, action: #selector(playTapped), for: .touchUpInside)
        stage.nextBtn.addTarget(self, action: #selector(nextTapped), for: .touchUpInside)
        stage.prevBtn.addTarget(self, action: #selector(prevTapped), for: .touchUpInside)
        stage.progress.onScrub = { [weak self] value, ended in self?.scrubbed(value, ended: ended) }
        stage.onToggleExpand = { [weak self] open in self?.landscapeDetailToggled(open) }
        view.addSubview(stage)

        dragZone.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(dragZone)

        // Thông tin bài.
        infoA.translatesAutoresizingMaskIntoConstraints = false
        infoB.translatesAutoresizingMaskIntoConstraints = false
        infoB.alpha = 0
        view.addSubview(infoA)
        view.addSubview(infoB)
        infoA.checkButton.addTarget(self, action: #selector(likeTapped), for: .touchUpInside)
        infoB.checkButton.addTarget(self, action: #selector(likeTapped), for: .touchUpInside)
        infoB.translateButton.addTarget(self, action: #selector(translateTapped), for: .touchUpInside)
        infoA.onArtistTap = { [weak self] in self?.openArtist() }
        infoB.onArtistTap = { [weak self] in self?.openArtist() }

        // Thanh trên cùng.
        chevron.translatesAutoresizingMaskIntoConstraints = false
        chevron.iconView.image = Icons.chevronDown(20)
        chevron.onTap = { [weak self] in self?.dismiss(animated: true, completion: nil) }
        moreGlass.translatesAutoresizingMaskIntoConstraints = false
        moreGlass.iconView.image = Icons.more(20)
        moreGlass.onTap = { [weak self] in self?.moreTapped() }
        // Thanh trên cùng chỉ còn: mũi tên quay lại + nút ⋯.
        // (Nghệ sĩ chạm vào tên bài hát; tải xuống/playlist/điều khiển nằm trong menu ⋯.)
        [chevron, moreGlass].forEach { view.addSubview($0) }
        chromeTop = [chevron, moreGlass]

        // Tiến trình.
        progress.translatesAutoresizingMaskIntoConstraints = false
        progress.onScrub = { [weak self] value, ended in self?.scrubbed(value, ended: ended) }
        for label in [elapsedLabel, remainingLabel, statsLabel] {
            label.translatesAutoresizingMaskIntoConstraints = false
            label.font = RoundedFont.font(13, index: 5)
            label.textColor = UIColor(white: 1, alpha: 0.6)
        }
        elapsedLabel.text = "0:00"
        remainingLabel.text = "-:--"
        remainingLabel.textAlignment = .right
        statsLabel.textAlignment = .center

        // Điều khiển phát.
        icon(shuffleButton, Icons.shuffle(28), #selector(shuffleTapped))
        icon(prevButton, Icons.previous(50), #selector(prevTapped))
        icon(playButton, Icons.pause(64), #selector(playTapped))
        icon(nextButton, Icons.next(50), #selector(nextTapped))
        icon(repeatButton, Icons.repeatAll(28), #selector(repeatTapped))
        shuffleDot.translatesAutoresizingMaskIntoConstraints = false
        shuffleDot.backgroundColor = NowPlayingViewController.green
        shuffleDot.layer.cornerRadius = 2.5
        shuffleDot.alpha = 0

        icon(lyricsButton, Icons.lyrics(28), #selector(lyricsTapped))
        // Nút tròn giữa gần home bar: chọn thiết bị phát (AirPlay) thay cho reverb cũ.
        icon(deviceButton, Icons.sfsymbol("airplayaudio", size: 28) ?? Icons.music(28), #selector(deviceTapped))
        icon(queueButton, Icons.queue(28), #selector(queueTapped))
        routePicker.isUserInteractionEnabled = false
        routePicker.translatesAutoresizingMaskIntoConstraints = false
        routePicker.tintColor = UIColor.clear
        routePicker.activeTintColor = UIColor.clear
        routePicker.backgroundColor = UIColor.clear

        chromeBottom = [progress, elapsedLabel, remainingLabel, statsLabel, shuffleButton, shuffleDot, prevButton, playButton,
                        nextButton, repeatButton, lyricsButton, deviceButton, routePicker, queueButton]
        chromeBottom.forEach { view.addSubview($0) }

        // Nhãn thiết bị phát (tai nghe) — dòng nhỏ sát đáy, chỉ hiện khi cắm tai nghe/BT.
        routeLabel.font = .systemFont(ofSize: 11, weight: .medium)
        routeLabel.textColor = UIColor(white: 1, alpha: 0.55)
        routeLabel.textAlignment = .center
        routeLabel.isHidden = true
        routeLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(routeLabel)

        let guide = view.safeAreaLayoutGuide
        let side: CGFloat = 30
        func ratio(_ v: UIView, _ m: CGFloat) -> NSLayoutConstraint {
            return NSLayoutConstraint(item: v, attribute: .centerX, relatedBy: .equal, toItem: view, attribute: .centerX, multiplier: m, constant: 0)
        }
        let lt = lyricsView.topAnchor.constraint(equalTo: view.topAnchor, constant: 200)
        let lb = lyricsView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -240)
        lyricsTop = lt
        let ll = lyricsView.leadingAnchor.constraint(equalTo: view.leadingAnchor)
        lyricsLeading = ll
        lyricsBottom = lb

        NSLayoutConstraint.activate([
            // Hàng nút trên: [back sát mép trái] [nghệ sĩ] … [haptics] [⋯ nhỏ ở góc phải].
            // Không có pill dài giữa — tránh che Dynamic Island.
            chevron.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),
            chevron.topAnchor.constraint(equalTo: guide.topAnchor, constant: 6),
            chevron.widthAnchor.constraint(equalToConstant: 40),
            chevron.heightAnchor.constraint(equalToConstant: 40),
            moreGlass.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
            moreGlass.topAnchor.constraint(equalTo: chevron.topAnchor),
            moreGlass.widthAnchor.constraint(equalToConstant: 32),
            moreGlass.heightAnchor.constraint(equalToConstant: 32),

            infoB.topAnchor.constraint(equalTo: chevron.bottomAnchor, constant: 10),
            infoB.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: side),
            infoB.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -side),
            infoB.heightAnchor.constraint(equalToConstant: 62),

            ll,
            lyricsView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            lt, lb,

            dragZone.topAnchor.constraint(equalTo: view.topAnchor),
            dragZone.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            dragZone.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            dragZone.heightAnchor.constraint(equalToConstant: 130),

            progress.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: side),
            progress.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -side),
            progress.heightAnchor.constraint(equalToConstant: 36),
            progress.centerYAnchor.constraint(equalTo: guide.bottomAnchor, constant: -210),
            elapsedLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: side),
            elapsedLabel.centerYAnchor.constraint(equalTo: guide.bottomAnchor, constant: -190),
            remainingLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -side),
            remainingLabel.centerYAnchor.constraint(equalTo: elapsedLabel.centerYAnchor),
            statsLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            statsLabel.centerYAnchor.constraint(equalTo: elapsedLabel.centerYAnchor),
            statsLabel.leadingAnchor.constraint(greaterThanOrEqualTo: elapsedLabel.trailingAnchor, constant: 8),
            statsLabel.trailingAnchor.constraint(lessThanOrEqualTo: remainingLabel.leadingAnchor, constant: -8),

            infoA.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: side),
            infoA.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -side),
            infoA.heightAnchor.constraint(equalToConstant: 60),
            infoA.bottomAnchor.constraint(equalTo: progress.topAnchor, constant: -10),

            playButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            playButton.centerYAnchor.constraint(equalTo: guide.bottomAnchor, constant: -120),
            playButton.widthAnchor.constraint(equalToConstant: 80),
            playButton.heightAnchor.constraint(equalToConstant: 80),
            ratio(prevButton, 0.574), prevButton.centerYAnchor.constraint(equalTo: playButton.centerYAnchor),
            prevButton.widthAnchor.constraint(equalToConstant: 70), prevButton.heightAnchor.constraint(equalToConstant: 70),
            ratio(nextButton, 1.426), nextButton.centerYAnchor.constraint(equalTo: playButton.centerYAnchor),
            nextButton.widthAnchor.constraint(equalToConstant: 70), nextButton.heightAnchor.constraint(equalToConstant: 70),
            ratio(shuffleButton, 0.226), shuffleButton.centerYAnchor.constraint(equalTo: playButton.centerYAnchor),
            shuffleButton.widthAnchor.constraint(equalToConstant: 56), shuffleButton.heightAnchor.constraint(equalToConstant: 56),
            ratio(repeatButton, 1.774), repeatButton.centerYAnchor.constraint(equalTo: playButton.centerYAnchor),
            repeatButton.widthAnchor.constraint(equalToConstant: 56), repeatButton.heightAnchor.constraint(equalToConstant: 56),
            shuffleDot.centerXAnchor.constraint(equalTo: shuffleButton.centerXAnchor),
            shuffleDot.topAnchor.constraint(equalTo: shuffleButton.centerYAnchor, constant: 16),
            shuffleDot.widthAnchor.constraint(equalToConstant: 5),
            shuffleDot.heightAnchor.constraint(equalToConstant: 5),

            ratio(lyricsButton, 0.4), lyricsButton.centerYAnchor.constraint(equalTo: guide.bottomAnchor, constant: -24),
            lyricsButton.widthAnchor.constraint(equalToConstant: 64), lyricsButton.heightAnchor.constraint(equalToConstant: 48),
            deviceButton.centerXAnchor.constraint(equalTo: view.centerXAnchor), deviceButton.centerYAnchor.constraint(equalTo: lyricsButton.centerYAnchor),
            deviceButton.widthAnchor.constraint(equalToConstant: 64), deviceButton.heightAnchor.constraint(equalToConstant: 48),
            ratio(queueButton, 1.6), queueButton.centerYAnchor.constraint(equalTo: lyricsButton.centerYAnchor),
            queueButton.widthAnchor.constraint(equalToConstant: 64), queueButton.heightAnchor.constraint(equalToConstant: 48),
            routePicker.centerXAnchor.constraint(equalTo: deviceButton.centerXAnchor),
            routePicker.centerYAnchor.constraint(equalTo: deviceButton.centerYAnchor),
            routePicker.widthAnchor.constraint(equalToConstant: 8),
            routePicker.heightAnchor.constraint(equalToConstant: 8),

            routeLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            routeLabel.centerYAnchor.constraint(equalTo: guide.bottomAnchor, constant: -62),
            routeLabel.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -48)
        ])

        let panA = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        let panB = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        dragZone.addGestureRecognizer(panA)
        mediaView.addGestureRecognizer(panB)
        artPan = panB
    }

    // MARK: - Chế độ hiển thị

    private func updateLyricsFrame() {
        let safe = view.safeAreaInsets
        if isLandscape {
            lyricsLeading?.constant = AppSettings.landscapeLyricStyle >= 1 ? 0 : view.bounds.width * 0.44
            lyricsTop?.constant = 0
            lyricsBottom?.constant = 0
            return
        }
        lyricsLeading?.constant = 0
        if mode == .immersive {
            lyricsTop?.constant = 0
            lyricsBottom?.constant = 0
        } else {
            lyricsTop?.constant = safe.top + 8 + 40 + 10 + 62 + 8
            lyricsBottom?.constant = -(safe.bottom + 236)
        }
    }

    private func apply(mode new: Mode, animated: Bool) {
        let previous = mode
        // Bìa lớn đứng yên (chỉ mờ chéo). Tên bài + nghệ sĩ trượt gọn giữa hai vị trí: bản cũ trượt đi nửa đường và mờ,
        // bản mới trượt vào từ nửa đường còn lại, không bao giờ chồng lên bìa.
        let toggle = animated && !isLandscape && ((previous == .cover) != (new == .cover))
        let slide = animated && !isLandscape && ((previous == .cover && new == .lyrics) || (previous == .lyrics && new == .cover))
        var slideDest: InfoRow?
        var slideShift = CGPoint.zero
        if slide {
            view.layoutIfNeeded()
            let src = new == .lyrics ? infoA : infoB
            let dst = new == .lyrics ? infoB : infoA
            let a = src.titleLabel.convert(src.titleLabel.bounds, to: view).origin
            let b = dst.titleLabel.convert(dst.titleLabel.bounds, to: view).origin
            slideShift = CGPoint(x: b.x - a.x, y: b.y - a.y)
            src.layer.removeAllAnimations()
            dst.layer.removeAllAnimations()
            src.transform = .identity
            UIView.animate(withDuration: 0.32, delay: 0, options: [.curveEaseIn, .allowUserInteraction], animations: {
                src.alpha = 0
                src.transform = CGAffineTransform(translationX: slideShift.x * 0.5, y: slideShift.y * 0.5)
            }, completion: { _ in src.transform = .identity })
            dst.alpha = 0
            dst.transform = CGAffineTransform(translationX: -slideShift.x * 0.5, y: -slideShift.y * 0.5)
            slideDest = dst
        }
        mode = new
        beatRing.setEnabled(new == .cover)   // vòng đập theo beat chỉ hiện ở chế độ bìa
        let lyr = new != .cover
        lyricsView.immersive = new == .immersive
        lyricsView.anchorFraction = new == .immersive ? 0.36 : 0.2
        updateLyricsFrame()
        let chromeAlpha: CGFloat = new == .immersive ? 0 : 1
        let chromeViews = chromeTop + chromeBottom
        if new != .immersive { chromeViews.forEach { $0.isUserInteractionEnabled = true } }
        // Back + nghệ sĩ + haptics + karaoke luôn hiện — chỉ ẩn contextPill khi immersive.
        let alwaysVisible: [UIView] = [chevron, moreGlass]
        fluidView.setReveal(lyr ? .full : .band, animated: animated)
        if lyr { video.pause() }   // lời phủ kín thì không cần giải mã video phía sau
        let changes = {
            self.mediaView.alpha = lyr ? 0 : 1
            self.fluidView.alpha = lyr ? 1 : (self.backdropLight ? 0 : 1)
            self.bandBlur.alpha = lyr ? 0 : 1
            self.bandShade.alpha = lyr ? 0 : 1
            self.topShade.alpha = lyr ? 0 : 1
            if !slide {
                self.infoA.alpha = new == .cover ? 1 : 0
                self.infoB.alpha = new == .lyrics ? 1 : 0
            }
            self.lyricsView.alpha = lyr ? 1 : 0
            // Lời ẩn (chế độ bìa) không được hứng chạm — kẻo chạm bìa lại tua nhầm.
            self.lyricsView.isUserInteractionEnabled = lyr
            if toggle { self.lyricsView.transform = lyr ? .identity : CGAffineTransform(translationX: 0, y: 70) }
            chromeViews.forEach { $0.alpha = chromeAlpha }
            alwaysVisible.forEach { $0.alpha = 1 }
            self.view.layoutIfNeeded()
        }
        if toggle && lyr { lyricsView.transform = CGAffineTransform(translationX: 0, y: 70) }   // trồi lên từ dưới
        if new == .immersive { chromeViews.forEach { $0.isUserInteractionEnabled = false } }
        if let d = slideDest {
            UIView.animate(withDuration: 0.4, delay: 0.12, usingSpringWithDamping: 0.9, initialSpringVelocity: 0,
                           options: [.allowUserInteraction], animations: { d.alpha = 1; d.transform = .identity }, completion: nil)
        }
        if animated {
            UIView.animate(withDuration: 0.5, delay: 0, options: [.curveEaseInOut, .allowUserInteraction], animations: changes, completion: { _ in
                if toggle && self.mode == .cover { self.lyricsView.transform = .identity }
            })
        } else {
            changes()
        }
        lyricsButton.setImage(Icons.lyrics(28, filled: lyr), for: .normal)
        lyricsButton.tintColor = lyr ? NowPlayingViewController.green : iconColor
        refreshBackdrop(animated: animated)
        artPan?.isEnabled = !lyr
        infoA.isUserInteractionEnabled = new == .cover
        infoB.isUserInteractionEnabled = new == .lyrics
        lyricsView.setRunning(lyr)
        if lyr {
            video.pause()
        } else {
            timeChanged()
        }
        if isLandscape && !inSetLandscape { landscapeOverride() }
        refreshHidesPast()
        scheduleIdle()
    }

    // MARK: - Xoay ngang

    private func refreshHidesPast() {
        switch AppSettings.hidePastLyrics {
        case 1: lyricsView.hidesPast = true
        case 2: lyricsView.hidesPast = false
        default: lyricsView.hidesPast = isLandscape
        }
    }

    /// Đang trong setLandscape — apply() không được reset chrome về 0 ngay,
    /// để hiệu ứng mờ dần khi xoay chạy được.
    private var inSetLandscape = false

    private var waveStyleApplied = -1

    /// Kiểu lời ngang custom: 1 = "Wave" (gradient + gợn sóng + chữ bóng).
    /// Ẩn bìa, lời full màn hình; 0 = cổ điển.
    private func updateWaveStyle() {
        let style = AppSettings.landscapeLyricStyle
        let custom = isLandscape && style >= 1
        stage.setCoverVisible(!custom)
        lyricsView.stageStyle = isLandscape ? style : 0
        let anchor: CGFloat = custom ? 0.5 : 0.33
        if lyricsView.anchorFraction != anchor {
            lyricsView.anchorFraction = anchor
            lyricsView.reloadStyle()
        }
        // Đổi kiểu trong Cài đặt lúc đang ở ngang: bề rộng lời đổi (0 ↔ 44%) nên
        // phải nạp lại khung + bảng lời.
        if style != waveStyleApplied {
            waveStyleApplied = style
            updateLyricsFrame()
            if isLandscape { lyricsView.reloadStyle() }
        }
    }

    private func setLandscape(_ on: Bool) {
        guard on != isLandscape else { return }
        isLandscape = on
        inSetLandscape = true
        defer { inSetLandscape = false }
        LyricCell.landscape = on
        dragZone.isUserInteractionEnabled = !on   // vùng kéo xuống chắn mất các nút phía trên khi xoay ngang
        view.bringSubviewToFront(stage)
        if on {
            modeBeforeLandscape = mode == .immersive ? .lyrics : mode
            lyricsView.resetFollow()
            loadLyrics()
            apply(mode: .lyrics, animated: false)
            stage.isHidden = false
            lyricsView.anchorFraction = 0.33
            lyricsView.immersive = false
            updateLyricsFrame()
            view.layoutIfNeeded()
            lyricsView.reloadStyle()
            DispatchQueue.main.async { [weak self] in self?.lyricsView.reloadStyle() }
            landscapeOverride()
            // Panel điều khiển có thể còn mở từ lần xoay trước — giữ lời ẩn
            // tương ứng, không để hai lớp đè lên nhau.
            if stage.expanded {
                lyricsView.alpha = 0
                lyricsView.isUserInteractionEnabled = false
                lyricsView.setRunning(false)
            }
            syncStage()
            refreshStatsAlternation()
            // Hiệu ứng vào ngang: stage nảy từ nhỏ, chrome dọc mờ dần đi.
            stage.alpha = 0
            stage.transform = CGAffineTransform(scaleX: 0.92, y: 0.92)
            landscapeOverride(animated: true)
            UIView.animate(withDuration: 0.5, delay: 0, usingSpringWithDamping: 0.8,
                           initialSpringVelocity: 0.4, options: [.allowUserInteraction, .beginFromCurrentState], animations: {
                self.stage.alpha = 1
                self.stage.transform = .identity
            })
        } else {
            refreshStatsAlternation()
            lyricsView.isUserInteractionEnabled = true   // panel ngang có thể đang khoá tương tác lời
            updateLyricsFrame()
            view.layoutIfNeeded()
            apply(mode: modeBeforeLandscape, animated: true)
            lyricsView.reloadStyle()
            DispatchQueue.main.async { [weak self] in self?.lyricsView.reloadStyle() }
            for v in chromeTop + chromeBottom { v.isUserInteractionEnabled = true }
            // Hiệu ứng về dọc: stage co nhỏ + mờ dần rồi ẩn, bố cục dọc hiện lại.
            stage.transform = CGAffineTransform(scaleX: 0.94, y: 0.94)
            UIView.animate(withDuration: 0.38, delay: 0, options: [.curveEaseIn, .allowUserInteraction], animations: {
                self.stage.alpha = 0
                self.stage.transform = CGAffineTransform(scaleX: 0.88, y: 0.88)
            }, completion: { _ in
                self.stage.isHidden = true
                self.stage.transform = .identity
            })
        }
        refreshHidesPast()
        updateWaveStyle()
        scheduleIdle()
    }

    /// Chạm bìa ở chế độ ngang: mở panel điều khiển thì ẩn lời, đóng panel thì hiện lại.
    private func landscapeDetailToggled(_ open: Bool) {
        lyricsView.alpha = open ? 0 : 1
        lyricsView.isUserInteractionEnabled = !open
        lyricsView.setRunning(!open)
        refreshStatsAlternation()
        scheduleIdle()
    }

    /// Xoay ngang: ẩn mọi thứ của bố cục dọc, chỉ để nền màu, lời và bảng điều khiển bên trái.
    /// `animated` = true khi đang xoay máy: chrome mờ dần thay vì tắt cụt.
    private func landscapeOverride(animated: Bool = false) {
        let chrome = portraitChrome
        let fade = {
            chrome.forEach { $0.alpha = 0 }
            (self.chromeTop + self.chromeBottom).forEach { $0.isUserInteractionEnabled = false }
        }
        if animated {
            UIView.animate(withDuration: 0.4, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) { fade() }
        } else {
            fade()
        }
        fluidView.setReveal(.full, animated: false)
        fluidView.alpha = 1
        lyricsView.alpha = 1
        lyricsView.anchorFraction = AppSettings.landscapeLyricStyle >= 1 ? 0.5 : 0.33
        lyricsView.immersive = false
    }

    /// Các lớp thuộc bố cục dọc — mờ đi khi sang ngang, hiện lại khi về dọc.
    private var portraitChrome: [UIView] {
        [mediaView, bandBlur, bandShade, topShade, infoA, infoB, routeLabel] + chromeTop + chromeBottom
    }

    private func syncStage() {
        let engine = PlayerEngine.shared
        guard let song = engine.currentSong else { return }
        stage.set(image: engine.artwork)
        stage.titleLabel.text = song.title
        stage.setPlaying(engine.isPlaying || engine.isLoading)
        updateNextLabel()
    }

    /// Dòng "Tiếp theo" trong panel ngang: bài kế tiếp trong queue + thời lượng.
    private func updateNextLabel() {
        let engine = PlayerEngine.shared
        let q = engine.queue, i = engine.index
        var ni = i + 1
        if ni >= q.count { ni = engine.repeatMode == .all ? 0 : -1 }
        guard ni >= 0, ni < q.count else {
            stage.nextLabel.isHidden = true
            return
        }
        let s = q[ni]
        var text = L("Tiếp theo:") + " " + s.title
        if let d = s.duration, !d.isEmpty { text += " · " + d }
        stage.nextLabel.text = text
        stage.nextLabel.isHidden = false
    }

    /// Đọc route âm thanh hiện tại: đang nghe qua tai nghe/loa BT thì hiện tên thiết bị
    /// ở dòng nhỏ dưới cùng; loa ngoài/thú tính thì ẩn.
    @objc private func audioRouteChanged() { updateRouteLabel() }

    private func updateRouteLabel() {
        let headphoneTypes: [AVAudioSession.Port] = [.headphones, .bluetoothA2DP, .bluetoothLE,
                                                     .bluetoothHFP, .usbAudio]
        guard let port = AVAudioSession.sharedInstance().currentRoute.outputs.first,
              headphoneTypes.contains(port.portType) else {
            routeLabel.isHidden = true
            return
        }
        routeLabel.text = port.portName
        routeLabel.isHidden = false
    }

    @objc private func closeTapped() {
        dismiss(animated: true, completion: nil)
    }

    private func scheduleIdle() {
        idleTimer?.invalidate()
        idleTimer = nil
        if isLandscape { return }   // stage tối giản không có nút tự ẩn
        guard mode == .lyrics, weightPanel == nil else { return }
        idleTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: false) { [weak self] _ in
            guard let self = self, self.mode == .lyrics, !self.progress.isDragging else { return }
            self.apply(mode: .immersive, animated: true)
        }
    }

    /// Mọi lần chạm: đang ở chế độ toàn màn hình thì hiện lại các nút; luôn tính lại 5 giây.
    private func userTouched() {
        if isLandscape {
            scheduleIdle()
            return
        }
        if mode == .immersive {
            suppressSeekUntil = Date().addingTimeInterval(0.8)
            DispatchQueue.main.async { self.apply(mode: .lyrics, animated: true) }
        } else {
            scheduleIdle()
        }
    }

    // MARK: - Cập nhật theo trạng thái phát

    /// Kéo thanh karaoke dọc: điều chỉnh độ nhỏ lời theo thời gian thực.
    @objc private func karaokePanned(_ gesture: UIPanGestureRecognizer) {
        let translation = gesture.translation(in: karaokeBar)
        let percent = max(0, min(1, 1 - (translation.y / karaokeBar.bounds.height)))
        KaraokeSettings.amount = Float(percent)
        updateKaraokeKnob()
        if gesture.state == .ended || gesture.state == .cancelled {
            Haptics.tap()
        }
    }

    private func updateKaraokeKnob() {
        let amount = KaraokeSettings.amount
        let y = karaokeBar.bounds.height * CGFloat(1 - amount) - karaokeKnob.bounds.height / 2
        karaokeKnob.frame.origin.y = max(0, min(karaokeBar.bounds.height - karaokeKnob.bounds.height, y))
    }

    /// Chạm icon haptics: báo trạng thái Music Haptics của Apple cho bài đang phát.
    @objc private func hapticsTapped() {
        Haptics.tap()
        let alert = UIAlertController(title: L("Music Haptics"), message: nil, preferredStyle: .alert)
        var lines: [String] = []
        if !AppleHaptics.managerAvailable {
            lines.append(L("Tính năng này cần iOS 18 trở lên."))
        } else if !AppleHaptics.isActive {
            lines.append(L("Bạn chưa bật “Nhạc xúc giác” — vào Cài đặt › Trợ năng › Ảnh động âm nhạc để bật."))
        } else {
            lines.append(L("Đã bật trong Trợ năng."))
            switch AppleHaptics.trackAvailable {
            case .some(true): lines.append(L("Bài đang phát có bản nhạc xúc giác — iPhone sẽ rung theo nhạc."))
            case .some(false): lines.append(L("Bài đang phát chưa có bản nhạc xúc giác trong kho của Apple."))
            default: lines.append(L("Đang kiểm tra bài hát…"))
            }
        }
        alert.message = lines.joined(separator: "\n\n")
        alert.addAction(UIAlertAction(title: L("Đóng"), style: .cancel))
        present(alert, animated: true)
    }

    @objc private func stateChanged() {
        let engine = PlayerEngine.shared
        guard let song = engine.currentSong else {
            dismiss(animated: true, completion: nil)
            return
        }
        if shownVideoId != song.videoId {
            shownVideoId = song.videoId
            shownArtwork = nil
            artView.image = nil
            backFill.image = nil
            infoA.thumb.image = nil
            infoB.thumb.image = nil
            lyricsVideoId = nil
            video.stop()
            deadVideoKeys.removeAll()
            hasVideoBackdrop = false
            updateBackdropFill()
            if mode != .cover { loadLyrics() }
        }
        let liked = Library.shared.isLiked(song)
        let explicit = song.explicit ?? false
        infoA.set(title: song.title, artist: song.artist, explicit: explicit, liked: liked)
        infoB.set(title: song.title, artist: song.artist, explicit: explicit, liked: liked)

        if let image = engine.artwork, shownArtwork !== image {
            shownArtwork = image
            if didAppearOnce {
                UIView.transition(with: mediaView, duration: 0.45, options: .transitionCrossDissolve, animations: {
                    self.artView.image = image
                }, completion: nil)
            } else {
                artView.image = image   // chưa hiện: không chạy chuyển cảnh mờ chéo cả màn hình (tốn GPU đúng lúc trượt lên)
            }
            infoA.thumb.image = image
            infoB.thumb.image = image
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let soft = FluidBackgroundView.makeAmbient(image) else { return }
                DispatchQueue.main.async {
                    guard let self = self, self.shownArtwork === image else { return }
                    if self.didAppearOnce {
                        UIView.transition(with: self.backFill, duration: 0.45, options: .transitionCrossDissolve, animations: {
                            self.backFill.image = UIImage(cgImage: soft)
                        }, completion: nil)
                    } else {
                        self.backFill.image = UIImage(cgImage: soft)
                    }
                }
            }
            fluidView.setImage(image)
            lyricsView.setWaveArtwork(image)
            applyTone(from: image)
        }

        playButton.setImageAnimated(engine.isPlaying || engine.isLoading ? Icons.pause(64) : Icons.play(64))
        shuffleButton.tintColor = engine.shuffleOn ? NowPlayingViewController.green : iconColor.withAlphaComponent(0.7)
        shuffleDot.alpha = engine.shuffleOn && mode != .immersive ? 1 : 0
        switch engine.repeatMode {
        case .off:
            repeatButton.setImage(Icons.repeatAll(28), for: .normal)
            repeatButton.tintColor = iconColor.withAlphaComponent(0.7)
        case .all:
            repeatButton.setImage(Icons.repeatAll(28), for: .normal)
            repeatButton.tintColor = NowPlayingViewController.green
        case .one:
            repeatButton.setImage(Icons.repeatOne(28), for: .normal)
            repeatButton.tintColor = NowPlayingViewController.green
        }
        refreshVideo()
        refreshStats()
        timeChanged()
        if isLandscape { syncStage() }
    }

    /// Dòng nhỏ giữa hai nhãn thời gian: tần số mẫu (kHz) và dung lượng luồng/tệp.
    private func refreshStats() {
        let engine = PlayerEngine.shared
        guard let song = engine.currentSong else {
            statsLabel.text = ""
            return
        }
        var parts: [String] = []
        var sampleRate = engine.streamInfo?.sampleRate ?? 0
        if sampleRate <= 0 { sampleRate = DownloadStore.meta(song.videoId)?.sampleRate ?? 0 }
        if sampleRate > 0 {
            parts.append(String(format: "%.1f kHz", Double(sampleRate) / 1000).replacingOccurrences(of: ".", with: ","))
        }
        var bytes = engine.streamInfo?.contentLength ?? 0
        if bytes <= 0 { bytes = Library.shared.fileSize(of: song) }
        if bytes > 0 {
            parts.append(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
        }
        let text = parts.joined(separator: " · ")
        statsLabel.text = text
        // Panel ngang hiện codec + kHz + kbps (kiểu "stats for nerds");
        // bài offline không có streamInfo thì ước lượng bitrate từ dung lượng/thời lượng.
        var stageParts: [String] = []
        if let info = engine.streamInfo {
            stageParts.append(info.codecLabel)
            if info.sampleRate > 0 {
                stageParts.append(String(format: "%.1f kHz", Double(info.sampleRate) / 1000).replacingOccurrences(of: ".", with: ","))
            }
            if info.bitrate > 0 { stageParts.append("\(info.bitrate / 1000) kbps") }
        } else {
            let sampleRate = DownloadStore.meta(song.videoId)?.sampleRate ?? 0
            if sampleRate > 0 {
                stageParts.append(String(format: "%.1f kHz", Double(sampleRate) / 1000).replacingOccurrences(of: ".", with: ","))
            }
            let bytes = Library.shared.fileSize(of: song)
            let dur = engine.duration
            if bytes > 0, dur > 0 {
                stageParts.append("≈\(Int((Double(bytes) * 8 / dur) / 1000)) kbps")
                stageParts.append(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
            }
        }
        stageStatsText = stageParts.isEmpty ? text : stageParts.joined(separator: " · ")
        stage.statsLabel.text = stageStatsText
        refreshStatsAlternation()
    }

    /// Bài có bản Music Haptics của Apple: dòng thông số ở panel ngang luân phiên
    /// giữa codec/kHz/kbps và nhãn "Cảm ứng nhạc" mỗi 3 giây cho đẹp.
    private var stageStatsText = ""
    private var statsHapticsOn = false
    private var statsTimer: Timer?

    private func refreshStatsAlternation() {
        let eligible = isLandscape && stage.expanded && AppleHaptics.trackAvailable == true && !stageStatsText.isEmpty
        statsTimer?.invalidate()
        statsTimer = nil
        statsHapticsOn = false
        stage.statsLabel.text = stageStatsText.isEmpty ? statsLabel.text : stageStatsText
        guard eligible else { return }
        statsTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            guard self.isLandscape, self.stage.expanded, AppleHaptics.trackAvailable == true else {
                self.statsTimer?.invalidate()
                self.statsTimer = nil
                self.statsHapticsOn = false
                self.stage.statsLabel.text = self.stageStatsText
                return
            }
            self.statsHapticsOn.toggle()
            self.stage.statsLabel.text = self.statsHapticsOn ? "♫ " + L("Cảm ứng nhạc") : self.stageStatsText
        }
    }

    /// Thanh tiến trình, nhãn thời gian và các icon lấy màu từ bìa.
    private func applyTone(from image: UIImage) {
        guard let color = image.songTone() else { return }
        tone = color
        coverLuminance = image.bottomLuminance() ?? 0.2
        refreshBackdrop(animated: didAppearOnce)
    }

    /// Chỉnh dải mờ, bóng, chữ và nút theo độ sáng của nền (bìa sáng → mờ sáng + chữ tối).
    private func refreshBackdrop(animated: Bool) {
        let light = backdropLight
        bandBlur.setLight(light, animated: animated)
        if mode == .cover {
            let target: CGFloat = light ? 0 : 1
            if animated { UIView.animate(withDuration: 0.5) { self.fluidView.alpha = target } } else { fluidView.alpha = target }
        }
        bandShade.gradientLayer.colors = [UIColor.clear.cgColor,
                                          (light ? UIColor(white: 1, alpha: 0.28) : UIColor(white: 0, alpha: 0.32)).cgColor]
        infoA.setInk(dark: light)
        applyIconTints()
    }

    private func applyIconTints() {
        let engine = PlayerEngine.shared
        let color = iconColor
        UIView.animate(withDuration: 0.4) {
            self.progress.setTone(color)
            self.elapsedLabel.textColor = color.withAlphaComponent(0.8)
            self.remainingLabel.textColor = color.withAlphaComponent(0.8)
            self.statsLabel.textColor = color.withAlphaComponent(0.8)
            for b in [self.prevButton, self.playButton, self.nextButton, self.queueButton] {
                b.tintColor = color
            }
            self.lyricsButton.tintColor = self.mode == .cover ? color : NowPlayingViewController.green
            self.deviceButton.tintColor = color
            self.shuffleButton.tintColor = engine.shuffleOn ? NowPlayingViewController.green : color.withAlphaComponent(0.7)
            self.repeatButton.tintColor = engine.repeatMode == .off ? color.withAlphaComponent(0.7) : NowPlayingViewController.green
        }
    }

    @objc private func libraryChanged() {
        guard let song = PlayerEngine.shared.currentSong else { return }
        let liked = Library.shared.isLiked(song)
        let explicit = song.explicit ?? false
        infoA.set(title: song.title, artist: song.artist, explicit: explicit, liked: liked)
        infoB.set(title: song.title, artist: song.artist, explicit: explicit, liked: liked)
        refreshStats()
    }

    @objc private func timeChanged() {
        let engine = PlayerEngine.shared
        if !progress.isDragging {
            let total = engine.duration
            let fraction = total > 0 ? min(1, engine.currentTime / total) : 0
            if progress.value != fraction {
                progress.value = fraction
            }
            elapsedLabel.text = formatTime(engine.currentTime)
            remainingLabel.text = total > 0 ? "-" + formatTime(max(0, total - engine.currentTime)) : "-:--"
        }
        if mode == .cover && !isLandscape { video.sync(position: engine.livePosition, playing: engine.isPlaying) }
        if isLandscape {
            let total = engine.duration
            stage.setTime(fraction: total > 0 ? min(1, engine.currentTime / total) : 0,
                          elapsedText: formatTime(engine.currentTime),
                          remainingText: total > 0 ? "-" + formatTime(max(0, total - engine.currentTime)) : "-:--")
        }
    }

    private func scrubbed(_ value: Double, ended: Bool) {
        let engine = PlayerEngine.shared
        let total = engine.duration
        elapsedLabel.text = formatTime(value * total)
        remainingLabel.text = "-" + formatTime(max(0, total - value * total))
        if ended { engine.seek(to: value * total) }
    }

    /// Nền động chỉ còn Canvas Spotify (khi đã đăng nhập Spotify).
    /// Đã gỡ MV YouTube — bài không có Canvas thì giữ ảnh bìa tĩnh, không phóng to.
    private func refreshVideo() {
        // Chờ màn hình hiện xong mới tải/giải mã video để hiệu ứng mở không bị giật.
        guard didAppearOnce else { return }
        let engine = PlayerEngine.shared
        guard AppSettings.videoBackdrop, SpotifyCanvas.isConfigured,
              let song = engine.currentSong else {
            hasVideoBackdrop = false
            updateBackdropFill()
            if video.key != nil { video.stop() }
            return
        }
        let state = SpotifyCanvas.shared.cached(song.videoId)
        if let known = state {
            if let url = known {
                playVideo(url: url, ua: LyricsHTTP.browserUA, key: song.videoId + "|canvas|" + url.absoluteString, position: 0, loop: true)
            } else {
                hasVideoBackdrop = false
                updateBackdropFill()
                if video.key != nil { video.stop() }
            }
            return
        }
        SpotifyCanvas.shared.request(song, duration: engine.duration) { [weak self] _ in
            guard PlayerEngine.shared.currentSong == song else { return }
            self?.refreshVideo()
        }
        if video.key != nil { video.stop() }
    }

    /// Ảnh bìa luôn là nền tĩnh vuông nét — không còn nền mờ phóng to.
    private func updateBackdropFill() {
        backFill.isHidden = true
    }

    /// Phát video nền cho một key; key đã chết (link bị throttle) thì rơi về ảnh bìa luôn.
    private func playVideo(url: URL, ua: String, key: String, position: Double, loop: Bool = false) {
        if deadVideoKeys.contains(key) {
            hasVideoBackdrop = false
            updateBackdropFill()
            if video.key != nil { video.stop() }
            return
        }
        hasVideoBackdrop = true
        updateBackdropFill()
        if video.key != key { video.load(url: url, userAgent: ua, key: key, position: position, loop: loop) }
    }

    private func loadLyrics() {
        let engine = PlayerEngine.shared
        guard let song = engine.currentSong, lyricsVideoId != song.videoId else {
            lyricsView.update(time: engine.livePosition, offset: LyricsAlign.totalOffset(for: engine.currentSong?.videoId))
            applyTranslation(manual: false)
            return
        }
        lyricsVideoId = song.videoId
        lyricsView.showLoading()
        LyricsService.shared.lyrics(for: song, durationHint: engine.duration) { [weak self] result in
            guard let self = self, self.lyricsVideoId == song.videoId else { return }
            self.lyricsView.show(result)
            self.lyricsView.update(time: PlayerEngine.shared.livePosition, offset: LyricsAlign.totalOffset(for: song.videoId))
            self.applyTranslation(manual: false)
        }
    }

    @objc private func translateTapped() {
        Haptics.tap()
        TranslateSettings.enabled.toggle()
        infoB.translateButton.setImage(InfoRow.translateImage(on: TranslateSettings.enabled), for: .normal)
        infoB.translateButton.pop()
        if TranslateSettings.enabled {
            applyTranslation(manual: true)
        } else {
            lyricsView.setTranslations(nil)
        }
    }

    /// Dịch lời bài đang phát (nếu đang bật dịch) và hiện dưới từng dòng.
    private func applyTranslation(manual: Bool) {
        guard TranslateSettings.enabled, let song = PlayerEngine.shared.currentSong, lyricsVideoId == song.videoId else { return }
        let texts = lyricsView.lineTexts
        guard !texts.isEmpty else {
            if manual { Toast.show(L("Bài này chưa có lời đồng bộ theo dòng để dịch")) }
            return
        }
        let target = TranslateSettings.target
        if let hit = LyricTranslator.shared.cached(videoId: song.videoId, target: target, count: texts.count) {
            lyricsView.setTranslations(hit)
            return
        }
        if manual { Toast.show(Lf("Đang dịch sang %@…", TranslateSettings.targetName)) }
        LyricTranslator.shared.translate(videoId: song.videoId, lines: texts, target: target) { [weak self] result, error in
            guard let self = self, TranslateSettings.enabled, self.lyricsVideoId == song.videoId, TranslateSettings.target == target else { return }
            if let result = result {
                if result.allSatisfy({ $0.isEmpty }) {
                    if manual { Toast.show(Lf("Lời bài này đã là %@", TranslateSettings.targetName)) }
                } else {
                    self.lyricsView.setTranslations(result)
                }
            } else {
                Toast.show(error ?? L("Không dịch được"))
            }
        }
    }

    // MARK: - Hành động

    @objc private func noop() {}

    /// Nút tròn giữa (gần home bar): mở bộ chọn thiết bị phát — AirPlay, Bluetooth…
    @objc private func deviceTapped() {
        Haptics.tap()
        showRoutePicker()
    }

    @objc private func reverbTapped() {
        ReverbPanelViewController.present(from: self)
    }

    /// Nút reverb được tô màu xanh khi đang bật (không còn gạch dưới).
    @objc private func hapticsStatusChanged() {
        refreshStatsAlternation()
    }

    @objc private func updateReverbIndicator() {
        applyIconTints()
    }

    /// Mở bảng chọn thiết bị phát (AirPlay) bằng nút bên trong AVRoutePickerView.
    private func showRoutePicker() {
        for sub in routePicker.subviews {
            if let button = sub as? UIButton { button.sendActions(for: .touchUpInside); return }
        }
    }

    @objc private func lyricsTapped() {
        Haptics.tap()
        if mode == .cover {
            lyricsView.resetFollow()
            loadLyrics()
            apply(mode: .lyrics, animated: true)
        } else {
            apply(mode: .cover, animated: true)
        }
    }

    /// Nhấn đúp trên bìa/lời: tim lớn bay lên tại điểm chạm (mỗi nhịp đúp một tim,
    /// nhấn liên tục thì nhiều tim) + tự thích bài nếu chưa thích.
    @objc private func doubleTapped(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: view)
        // Bỏ qua các nút bấm — chỉ nhận trên vùng nội dung (bìa, lời, nền).
        var node: UIView? = view.hitTest(point, with: nil)
        var onControl = false
        while let u = node, u !== view {
            if u is UIControl { onControl = true; break }
            node = u.superview
        }
        guard !onControl else { return }
        Haptics.tap()
        HeartBurstView.play(in: view,
                            at: CGPoint(x: point.x + CGFloat.random(in: -26...26),
                                        y: point.y + CGFloat.random(in: -20...20)),
                            size: CGFloat.random(in: 95...150))
        guard let song = PlayerEngine.shared.currentSong, !Library.shared.isLiked(song) else { return }
        _ = Library.shared.toggleLike(song)
        LastFM.shared.love(song, loved: true)
    }

    @objc private func likeTapped() {
        guard let song = PlayerEngine.shared.currentSong else { return }
        Haptics.tap()
        let nowLiked = Library.shared.toggleLike(song)
        LastFM.shared.love(song, loved: nowLiked)
        if nowLiked && !isLandscape {
            HeartBurstView.play(in: view, at: CGPoint(x: view.bounds.midX, y: view.bounds.height * 0.36))
        }
    }

    /// Nút nghệ sĩ trên thanh trên: mở trang nghệ sĩ của bài đang phát.
    private func openArtist() {
        guard let song = PlayerEngine.shared.currentSong else { return }
        Haptics.tap()
        MusicPageViewController.present(artist: song.artist, id: song.artistId, from: self)
    }

    /// Nút tải xuống trên hàng trên: tải/huỷ tải bài đang phát.
    @objc private func downloadTapped() {
        guard let song = PlayerEngine.shared.currentSong else { return }
        let manager = DownloadManager.shared
        if manager.isActive(song.videoId) {
            manager.cancel(song.videoId)
            Toast.show(L("Đã huỷ tải"))
        } else if Library.shared.isDownloaded(song) {
            Toast.show(L("Bài này đã có trong máy"))
        } else {
            manager.start(song)
            Toast.show(L("Đang tải xuống…"))
        }
    }

    /// Nút playlist trên hàng trên: mở bảng thêm vào playlist / chia sẻ.
    @objc private func playlistTapped() {
        guard let song = PlayerEngine.shared.currentSong else { return }
        SongActions.present(for: song, from: self, sourceView: moreGlass)
    }

    // MARK: - Menu ⋯ (action sheet cũ cho iOS 12.2)
    @objc private func moreTapped() {
        guard let song = PlayerEngine.shared.currentSong else { return }
        let engine = PlayerEngine.shared
        var message: String? = nil
        if let stream = engine.streamInfo { message = stream.badge }
        let sheet = UIAlertController(title: song.title, message: message, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: engine.sleepEnd != nil ? L("Hẹn giờ tắt (đang bật)…") : L("Hẹn giờ tắt nhạc…"), style: .default) { [weak self] _ in
            self?.sleepTapped()
        })
        sheet.addAction(UIAlertAction(title: L("Bộ chỉnh âm (EQ)…"), style: .default) { [weak self] _ in
            guard let self = self else { return }
            let nav = GlassNavigationController(rootViewController: EqualizerViewController())
            self.present(nav, animated: true, completion: nil)
        })
        let manager = DownloadManager.shared
        if manager.isActive(song.videoId) {
            sheet.addAction(UIAlertAction(title: L("Huỷ tải xuống"), style: .default) { _ in manager.cancel(song.videoId) })
        } else if !Library.shared.isDownloaded(song) {
            sheet.addAction(UIAlertAction(title: L("Tải xuống"), style: .default) { _ in
                manager.start(song)
                Toast.show(L("Đang tải xuống…"))
            })
        }
        sheet.addAction(UIAlertAction(title: L("Thêm vào playlist, chia sẻ…"), style: .default) { [weak self] _ in
            guard let self = self else { return }
            SongActions.present(for: song, from: self, sourceView: self.moreGlass)
        })
        sheet.addAction(UIAlertAction(title: hapticsMenuTitle(for: song), style: .default) { [weak self] _ in
            self?.chooseSongHaptics(song)
        })
        sheet.addAction(UIAlertAction(title: L("Đóng"), style: .cancel, handler: nil))
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = moreGlass
            popover.sourceRect = moreGlass.bounds
        }
        present(sheet, animated: true, completion: nil)
    }

    /// Tên mục cảm ứng nhạc trong menu ⋯: theo cài đặt chung, hoặc ghi đè riêng cho bài này.
    private func hapticsMenuTitle(for song: Song) -> String {
        guard MusicHapticsSettings.supported else { return L("Cảm ứng nhạc (không hỗ trợ)") }
        switch MusicHapticsSettings.override(for: song.videoId) {
        case .some(true): return L("Cảm ứng nhạc: Bật cho bài này")
        case .some(false): return L("Cảm ứng nhạc: Tắt cho bài này")
        case .none: return L("Cảm ứng nhạc (theo cài đặt)")
        }
    }

    /// Chọn cảm ứng nhạc riêng cho bài đang phát: theo chung / bật / tắt.
    private func chooseSongHaptics(_ song: Song) {
        let sheet = UIAlertController(title: L("Cảm ứng nhạc"), message: song.title, preferredStyle: .actionSheet)
        let current = MusicHapticsSettings.override(for: song.videoId)
        let options: [(String, Bool?)] = [
            (L("Theo cài đặt chung"), nil),
            (L("Bật cho bài này"), true),
            (L("Tắt cho bài này"), false)
        ]
        for (title, value) in options {
            let mark = value == current ? "✓ " : ""
            sheet.addAction(UIAlertAction(title: mark + title, style: .default) { _ in
                MusicHapticsSettings.setOverride(value, for: song.videoId)
                MusicHapticsSettings.refresh()
            })
        }
        // Gộp trạng thái Music Haptics của Apple vào cùng một mục cảm ứng nhạc.
        sheet.addAction(UIAlertAction(title: L("Trạng thái Music Haptics (Apple)…"), style: .default) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self?.hapticsTapped() }
        })
        sheet.addAction(UIAlertAction(title: L("Huỷ"), style: .cancel, handler: nil))
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = moreGlass
            popover.sourceRect = moreGlass.bounds
        }
        present(sheet, animated: true, completion: nil)
    }

    /// Hiện bảng chỉnh độ đậm của lời (tự mở lời nếu đang ở màn hình bìa).
    private func showWeightPanel() {
        guard weightPanel == nil else { return }
        if mode == .cover {
            lyricsView.resetFollow()
            loadLyrics()
            apply(mode: .lyrics, animated: true)
        } else if mode == .immersive {
            apply(mode: .lyrics, animated: true)
        }
        let panel = WeightPanel(index: AppSettings.lyricWeight)
        panel.onChange = { [weak self] index in
            AppSettings.lyricWeight = index
            self?.lyricsView.reloadStyle()
        }
        panel.onClose = { [weak self] in self?.hideWeightPanel() }
        panel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(panel)
        NSLayoutConstraint.activate([
            panel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 17),
            panel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -17),
            panel.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -(view.safeAreaInsets.bottom + 24)),
            panel.heightAnchor.constraint(equalToConstant: 108)
        ])
        panel.alpha = 0
        panel.transform = CGAffineTransform(translationX: 0, y: 30)
        weightPanel = panel
        idleTimer?.invalidate()
        UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0, options: [], animations: {
            panel.alpha = 1
            panel.transform = .identity
        }, completion: nil)
    }

    private func hideWeightPanel() {
        guard let panel = weightPanel else { return }
        weightPanel = nil
        UIView.animate(withDuration: 0.25, animations: {
            panel.alpha = 0
            panel.transform = CGAffineTransform(translationX: 0, y: 30)
        }, completion: { _ in panel.removeFromSuperview() })
        scheduleIdle()
    }

    /// Chọn kiểu làm mờ phía dưới màn hình bìa: tự động theo ảnh bìa, luôn sáng hoặc luôn tối.
    private func blurTapped() {
        let sheet = UIAlertController(title: L("Làm mờ nền"), message: L("Áp dụng cho phần dưới màn hình đang phát khi chưa bật lời."), preferredStyle: .actionSheet)
        for option in [PlayerBlur.auto, .light, .dark] {
            let mark = AppSettings.playerBlur == option ? "✓ " : ""
            sheet.addAction(UIAlertAction(title: mark + option.title, style: .default) { [weak self] _ in
                AppSettings.playerBlur = option
                self?.refreshBackdrop(animated: true)
            })
        }
        sheet.addAction(UIAlertAction(title: L("Đóng"), style: .cancel, handler: nil))
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = moreGlass
            popover.sourceRect = moreGlass.bounds
        }
        present(sheet, animated: true, completion: nil)
    }

    @objc private func playTapped() {
        Haptics.tap()
        PlayerEngine.shared.togglePlayPause()
    }

    @objc private func nextTapped() {
        Haptics.tap()
        nextButton.nudge(10)
        PlayerEngine.shared.next()
    }

    @objc private func prevTapped() {
        Haptics.tap()
        prevButton.nudge(-10)
        PlayerEngine.shared.previous()
    }

    @objc private func shuffleTapped() {
        let engine = PlayerEngine.shared
        engine.setShuffle(!engine.shuffleOn)
        Toast.show(engine.shuffleOn ? L("Ngẫu nhiên: bật") : L("Ngẫu nhiên: tắt"))
    }

    @objc private func repeatTapped() {
        PlayerEngine.shared.cycleRepeat()
        switch PlayerEngine.shared.repeatMode {
        case .off: Toast.show(L("Lặp lại: tắt"))
        case .all: Toast.show(L("Lặp lại cả danh sách"))
        case .one: Toast.show(L("Lặp lại một bài"))
        }
    }

    private func sleepTapped() {
        let engine = PlayerEngine.shared
        var message: String? = nil
        if let end = engine.sleepEnd {
            let f = DateFormatter()
            f.dateFormat = "HH:mm"
            message = Lf("Đang hẹn tắt lúc %@", f.string(from: end))
        }
        let sheet = UIAlertController(title: L("Hẹn giờ tắt nhạc"), message: message, preferredStyle: .actionSheet)
        for minutes in [15, 30, 45, 60] {
            sheet.addAction(UIAlertAction(title: Lf("%@ phút", minutes), style: .default) { _ in
                engine.setSleepTimer(minutes: minutes)
                Toast.show(Lf("Sẽ tắt nhạc sau %@ phút", minutes))
            })
        }
        if engine.sleepEnd != nil {
            sheet.addAction(UIAlertAction(title: L("Tắt hẹn giờ"), style: .destructive) { _ in
                engine.setSleepTimer(minutes: nil)
            })
        }
        sheet.addAction(UIAlertAction(title: L("Đóng"), style: .cancel, handler: nil))
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = moreGlass
            popover.sourceRect = moreGlass.bounds
        }
        present(sheet, animated: true, completion: nil)
    }

    @objc private func queueTapped() {
        let nav = GlassNavigationController(rootViewController: QueueViewController())
        Theme.style(navigationBar: nav.navigationBar)
        present(nav, animated: true, completion: nil)
    }

    // MARK: - Kéo xuống để đóng

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        let space = view.superview ?? view.window
        let translation = max(0, gesture.translation(in: space).y)
        let height = max(1, view.bounds.height)
        switch gesture.state {
        case .began:
            // Chụp sẵn thành một ảnh để kéo mượt (video/làm mờ không phải vẽ lại mỗi khung hình).
            view.layer.shouldRasterize = true
            view.layer.rasterizationScale = UIScreen.main.scale
        case .changed:
            view.transform = CGAffineTransform(translationX: 0, y: translation)
        case .ended, .cancelled:
            let velocity = gesture.velocity(in: space).y
            if translation > height * 0.22 || velocity > 900 {
                dismiss(animated: true, completion: nil)
            } else {
                UIView.animate(withDuration: 0.45, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0.3,
                               options: [], animations: {
                    self.view.transform = CGAffineTransform.identity
                }, completion: { _ in
                    self.view.layer.shouldRasterize = false
                })
            }
        default:
            break
        }
    }
}

// MARK: - Hiệu ứng khi AutoMix đang hoà âm (ý tưởng từ SimpMusic)

/// Viên thuốc kính: hai bìa đổi chỗ cho nhau, vệt sáng chạy qua chữ. Chỉ chạy animation khi đang hoà.
final class MixBanner: UIView {
    private let outCover = UIImageView()
    private let inCover = UIImageView()
    private let label = UILabel()
    private let shine = CAGradientLayer()
    private var token = 0

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        alpha = 0
        // App hỗ trợ từ iOS 12: material của iOS 13 phải bọc kiểm tra phiên bản.
        let style: UIBlurEffect.Style
        if #available(iOS 13.0, *) { style = .systemThinMaterialDark } else { style = .dark }
        let blur = UIVisualEffectView(effect: UIBlurEffect(style: style))
        blur.layer.cornerRadius = 24
        blur.clipsToBounds = true
        blur.frame = bounds
        blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(blur)
        for (cover, x) in [(outCover, CGFloat(12)), (inCover, CGFloat(32))] {
            cover.frame = CGRect(x: x, y: 8, width: 32, height: 32)
            cover.layer.cornerRadius = 8
            cover.clipsToBounds = true
            cover.contentMode = .scaleAspectFill
            cover.backgroundColor = .darkGray
            addSubview(cover)
        }
        label.text = L("Đang hoà âm")
        label.font = Theme.bold(15)
        label.textColor = .white
        label.frame = CGRect(x: 76, y: 0, width: 120, height: 48)
        addSubview(label)
        shine.colors = [0.35, 1, 0.35].map { UIColor.white.withAlphaComponent($0).cgColor }
        shine.startPoint = CGPoint(x: 0, y: 0.5)
        shine.endPoint = CGPoint(x: 1, y: 0.5)
        shine.locations = [-0.6, -0.3, 0]
        shine.frame = CGRect(x: 0, y: 0, width: 120, height: 48)
        label.layer.mask = shine
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize { return CGSize(width: 206, height: 48) }

    func show(_ mix: (from: Song, to: Song)?) {
        token += 1
        guard let mix = mix else {
            UIView.animate(withDuration: 0.3, animations: { self.alpha = 0 }) { _ in
                guard self.alpha == 0 else { return }
                self.outCover.layer.removeAllAnimations()
                self.inCover.layer.removeAllAnimations()
                self.shine.removeAllAnimations()
            }
            return
        }
        let current = token
        for (view, song) in [(outCover, mix.from), (inCover, mix.to)] {
            view.image = nil
            guard let url = song.largeThumbnailURL else { continue }
            ImageLoader.shared.load(url) { [weak self, weak view] image in
                if self?.token == current { view?.image = image }
            }
        }
        if !UIAccessibility.isReduceMotionEnabled {
            swapAnimation(outCover.layer, dx: 20, front: [1, 0])
            swapAnimation(inCover.layer, dx: -20, front: [0, 1])
            let sweep = CABasicAnimation(keyPath: "locations")
            sweep.fromValue = [-0.6, -0.3, 0]
            sweep.toValue = [1, 1.3, 1.6]
            sweep.duration = 1.4
            sweep.repeatCount = .infinity
            sweep.isRemovedOnCompletion = false
            shine.add(sweep, forKey: "sweep")
        }
        UIView.animate(withDuration: 0.45) { self.alpha = 1 }
    }

    private func swapAnimation(_ layer: CALayer, dx: CGFloat, front: [CGFloat]) {
        let move = CAKeyframeAnimation(keyPath: "transform.translation.x")
        move.values = [0, dx, 0]
        let depth = CAKeyframeAnimation(keyPath: "zPosition")
        depth.values = [front[0], front[1], front[0]]
        let scale = CAKeyframeAnimation(keyPath: "transform.scale")
        scale.values = front[0] > 0 ? [1, 0.85, 1] : [0.85, 1, 0.85]
        let group = CAAnimationGroup()
        group.animations = [move, depth, scale]
        group.duration = 1.8
        group.repeatCount = .infinity
        group.isRemovedOnCompletion = false
        layer.add(group, forKey: "swap")
    }
}
