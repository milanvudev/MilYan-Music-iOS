import UIKit

/// Onboarding 3 trang, hiện một lần đầu mở app:
/// 1) chọn ngôn ngữ (English / Tiếng Việt / 中文 — mặc định English)
/// 2) lời chào
/// 3) đăng nhập hoặc đăng ký — bắt buộc, không đăng nhập thì đứng im.
/// Đăng ký/đăng nhập xong → hiệu ứng chào mừng → mới vào app chính.
final class OnboardingViewController: UIViewController, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
    private let pageVC = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal)
    private let pageControl = UIPageControl()
    private let langPage = LanguagePageVC()
    private let welcomePage = WelcomePageVC()
    private let authPage = AuthPageVC()
    private lazy var pages: [UIViewController] = [langPage, welcomePage, authPage]
    private var welcomeOverlay: UIView?

    init() {
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder aDecoder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background

        pageVC.dataSource = self
        pageVC.delegate = self
        addChild(pageVC)
        pageVC.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pageVC.view)
        pageVC.didMove(toParent: self)

        pageControl.numberOfPages = pages.count
        pageControl.currentPage = 0
        pageControl.currentPageIndicatorTintColor = Theme.accent
        pageControl.pageIndicatorTintColor = Theme.secondaryText.withAlphaComponent(0.3)
        pageControl.addTarget(self, action: #selector(pageControlTapped(_:)), for: .valueChanged)
        pageControl.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pageControl)

        NSLayoutConstraint.activate([
            pageVC.view.topAnchor.constraint(equalTo: view.topAnchor),
            pageVC.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            pageVC.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            pageVC.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            pageControl.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12),
            pageControl.centerXAnchor.constraint(equalTo: view.centerXAnchor)
        ])

        langPage.onContinue = { [weak self] in self?.goTo(1) }
        welcomePage.onContinue = { [weak self] in self?.goTo(2) }
        authPage.onEnter = { [weak self] in self?.finishWithWelcome() }
        authPage.onLoginRequest = { [weak self] in self?.presentLogin() }

        NotificationCenter.default.addObserver(self, selector: #selector(authChanged),
                                               name: .supabaseAuthChanged, object: nil)
        pageVC.setViewControllers([pages[0]], direction: .forward, animated: false)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    private func goTo(_ index: Int) {
        guard index < pages.count else { return }
        pageVC.setViewControllers([pages[index]], direction: .forward, animated: true) { [weak self] _ in
            self?.pageControl.currentPage = index
        }
    }

    @objc private func pageControlTapped(_ sender: UIPageControl) {
        goTo(sender.currentPage)
    }

    func pageViewController(_ pageViewController: UIPageViewController, viewControllerBefore viewController: UIViewController) -> UIViewController? {
        guard let i = pages.firstIndex(where: { $0 === viewController }), i > 0 else { return nil }
        return pages[i - 1]
    }

    func pageViewController(_ pageViewController: UIPageViewController, viewControllerAfter viewController: UIViewController) -> UIViewController? {
        guard let i = pages.firstIndex(where: { $0 === viewController }), i < pages.count - 1 else { return nil }
        return pages[i + 1]
    }

    func pageViewController(_ pageViewController: UIPageViewController, didFinishAnimating finished: Bool,
                            previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
        guard completed, let vc = pageViewController.viewControllers?.first,
              let i = pages.firstIndex(where: { $0 === vc }) else { return }
        pageControl.currentPage = i
    }

    // MARK: - Đăng nhập

    private func presentLogin() {
        var top: UIViewController = self
        while let p = top.presentedViewController { top = p }
        guard !(top is SupabaseLoginViewController) else { return }
        let vc = SupabaseLoginViewController()
        vc.requiresLogin = true
        vc.modalPresentationStyle = .fullScreen
        top.present(vc, animated: true)
    }

    @objc private func authChanged() {
        // Đăng nhập xong từ màn login: gỡ màn login rồi chạy hiệu ứng chào mừng.
        if SupabaseAuth.shared.isSignedIn {
            var top: UIViewController = self
            while let p = top.presentedViewController { top = p }
            if top is SupabaseLoginViewController {
                top.dismiss(animated: true) { [weak self] in self?.finishWithWelcome() }
            } else {
                authPage.refresh()
            }
        } else {
            authPage.refresh()
        }
    }

    // MARK: - Hiệu ứng chào mừng → vào app

    private func finishWithWelcome() {
        guard welcomeOverlay == nil else { return }
        let overlay = UIView()
        overlay.backgroundColor = Theme.background
        overlay.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(overlay)
        NSLayoutConstraint.activate([
            overlay.topAnchor.constraint(equalTo: view.topAnchor),
            overlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            overlay.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        welcomeOverlay = overlay

        let logo = UIImageView(image: UIImage(named: "MilYanLogo"))
        logo.contentMode = .scaleAspectFit
        logo.layer.cornerRadius = 26
        logo.clipsToBounds = true
        logo.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(logo)

        let title = UILabel()
        title.text = OnboardText.tr("Chào mừng đến với MilYan!", "Welcome to MilYan!", "欢迎使用 MilYan！")
        title.font = Theme.heavy(32)
        title.textColor = Theme.primaryText
        title.textAlignment = .center
        title.alpha = 0
        title.transform = CGAffineTransform(translationX: 0, y: 24)
        title.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(title)

        let sub = UILabel()
        sub.text = SupabaseAuth.shared.currentEmail
        sub.font = Theme.regular(15)
        sub.textColor = Theme.accent
        sub.textAlignment = .center
        sub.alpha = 0
        sub.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(sub)

        NSLayoutConstraint.activate([
            logo.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
            logo.centerYAnchor.constraint(equalTo: overlay.centerYAnchor, constant: -70),
            logo.widthAnchor.constraint(equalToConstant: 96),
            logo.heightAnchor.constraint(equalToConstant: 96),
            title.topAnchor.constraint(equalTo: logo.bottomAnchor, constant: 22),
            title.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
            title.widthAnchor.constraint(equalTo: overlay.widthAnchor, constant: -48),
            sub.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 8),
            sub.centerXAnchor.constraint(equalTo: overlay.centerXAnchor)
        ])

        // Hạt accent bay lên — hiệu ứng chào mừng nhẹ.
        for _ in 0..<14 {
            let dot = UIView()
            dot.backgroundColor = Theme.accent.withAlphaComponent(0.7)
            dot.layer.cornerRadius = 3
            dot.frame = CGRect(x: 0, y: 0, width: 6, height: 6)
            dot.center = CGPoint(x: CGFloat.random(in: 30...(view.bounds.width - 30)),
                                 y: view.bounds.height + 10)
            overlay.addSubview(dot)
            UIView.animate(withDuration: Double.random(in: 1.2...2.0),
                           delay: Double.random(in: 0...0.6), options: [.curveEaseOut]) {
                dot.center.y -= CGFloat.random(in: 200...self.view.bounds.height * 0.8)
                dot.alpha = 0
            }
        }

        logo.transform = CGAffineTransform(scaleX: 0.5, y: 0.5)
        UIView.animate(withDuration: 0.7, delay: 0.1, usingSpringWithDamping: 0.7,
                       initialSpringVelocity: 0.4, options: [], animations: {
            logo.transform = .identity
        })
        UIView.animate(withDuration: 0.55, delay: 0.35, options: [.curveEaseOut], animations: {
            title.alpha = 1
            title.transform = .identity
            sub.alpha = 1
        })

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.9) { [weak self] in
            self?.finish()
        }
    }

    private func finish() {
        UserDefaults.standard.set(true, forKey: "onboarding.done")
        dismiss(animated: true)
    }
}

// MARK: - Chuỗi 3 ngôn ngữ cho riêng onboarding

/// Tra chuỗi theo ngôn ngữ user chọn ở trang 1 (auto/mặc định → English).
enum OnboardText {
    static func tr(_ vi: String, _ en: String, _ zh: String) -> String {
        switch AppLanguage(rawValue: UserDefaults.standard.integer(forKey: "ui.language")) ?? .auto {
        case .vietnamese: return vi
        case .chinese: return zh
        case .auto, .english: return en
        }
    }
}

// MARK: - Trang 1: chọn ngôn ngữ

private final class LanguagePageVC: UIViewController {
    var onContinue: (() -> Void)?
    private let options: [(AppLanguage, String)] = [(.english, "English"), (.vietnamese, "Tiếng Việt"), (.chinese, "中文")]
    private var buttons: [UIButton] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background

        let logo = UIImageView(image: UIImage(named: "MilYanLogo"))
        logo.contentMode = .scaleAspectFit
        logo.layer.cornerRadius = 30
        logo.clipsToBounds = true
        logo.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(logo)

        let title = UILabel()
        title.text = OnboardText.tr("Chào mừng đến MilYan", "Welcome to MilYan", "欢迎使用 MilYan")
        title.font = Theme.heavy(32)
        title.textColor = Theme.primaryText
        title.textAlignment = .center
        title.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(title)

        let subtitle = UILabel()
        subtitle.text = OnboardText.tr("Chọn ngôn ngữ bạn muốn dùng", "Choose your language", "选择您的语言")
        subtitle.font = Theme.regular(15)
        subtitle.textColor = Theme.secondaryText
        subtitle.textAlignment = .center
        subtitle.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(subtitle)

        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        for (i, option) in options.enumerated() {
            let b = UIButton(type: .system)
            b.setTitle(option.1, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
            b.layer.cornerRadius = 16
            b.layer.borderWidth = 1.5
            b.tag = i
            b.addTarget(self, action: #selector(pick(_:)), for: .touchUpInside)
            b.heightAnchor.constraint(equalToConstant: 56).isActive = true
            buttons.append(b)
            stack.addArrangedSubview(b)
        }

        let next = UIButton(type: .system)
        next.setTitle(OnboardText.tr("Tiếp tục", "Continue", "继续"), for: .normal)
        next.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        next.setTitleColor(.white, for: .normal)
        next.backgroundColor = Theme.accent
        next.layer.cornerRadius = 16
        next.addTarget(self, action: #selector(continueTapped), for: .touchUpInside)
        next.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(next)

        NSLayoutConstraint.activate([
            logo.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 70),
            logo.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            logo.widthAnchor.constraint(equalToConstant: 92),
            logo.heightAnchor.constraint(equalToConstant: 92),
            title.topAnchor.constraint(equalTo: logo.bottomAnchor, constant: 20),
            title.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            title.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -48),
            subtitle.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 8),
            subtitle.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stack.topAnchor.constraint(equalTo: subtitle.bottomAnchor, constant: 40),
            stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stack.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -64),
            next.topAnchor.constraint(equalTo: stack.bottomAnchor, constant: 32),
            next.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            next.widthAnchor.constraint(equalTo: stack.widthAnchor),
            next.heightAnchor.constraint(equalToConstant: 56)
        ])
        refreshSelection()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshSelection()
    }

    private func refreshSelection() {
        let current = AppLanguage(rawValue: UserDefaults.standard.integer(forKey: "ui.language")) ?? .auto
        // Chưa từng chọn (auto) → mặc định English.
        let effective = current == .auto ? AppLanguage.english : current
        for (i, b) in buttons.enumerated() {
            let selected = options[i].0 == effective
            b.layer.borderColor = (selected ? Theme.accent : Theme.separator).cgColor
            b.backgroundColor = selected ? Theme.accent.withAlphaComponent(0.12) : Theme.card
            b.setTitleColor(selected ? Theme.accent : Theme.primaryText, for: .normal)
        }
    }

    @objc private func pick(_ sender: UIButton) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        Lang.setting = options[sender.tag].0
        refreshSelection()
    }

    @objc private func continueTapped() {
        // Chưa từng chọn ngôn ngữ → chốt English làm mặc định.
        if (AppLanguage(rawValue: UserDefaults.standard.integer(forKey: "ui.language")) ?? .auto) == .auto {
            Lang.setting = .english
        }
        onContinue?()
    }
}

// MARK: - Trang 2: lời chào

private final class WelcomePageVC: UIViewController {
    var onContinue: (() -> Void)?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background

        let logo = UIImageView(image: UIImage(named: "MilYanLogo"))
        logo.contentMode = .scaleAspectFit
        logo.layer.cornerRadius = 34
        logo.clipsToBounds = true
        logo.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(logo)

        let title = UILabel()
        title.text = OnboardText.tr("Chào mừng bạn đến với MilYan", "Welcome to MilYan", "欢迎来到 MilYan")
        title.font = Theme.heavy(32)
        title.textColor = Theme.primaryText
        title.textAlignment = .center
        title.numberOfLines = 0
        title.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(title)

        let body = UILabel()
        body.text = OnboardText.tr(
            "Một ứng dụng nghe nhạc YouTube Music — tìm bài, phát ngay, lời bài hát chạy theo từng từ, tải về nghe offline. Miễn phí, không quảng cáo.",
            "A YouTube Music player — search, press play, word-by-word lyrics, offline downloads. Free, no ads.",
            "一款 YouTube Music 播放器 — 搜索、播放、逐字歌词、离线下载。免费，无广告。")
        body.font = Theme.regular(16)
        body.textColor = Theme.secondaryText
        body.textAlignment = .center
        body.numberOfLines = 0
        body.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(body)

        let perks = UILabel()
        perks.text = OnboardText.tr(
            "♪ Nghe nhạc YouTube Music\n♪ Playlist & bài hát yêu thích đồng bộ\n♪ Lời bài hát karaoke từng từ",
            "♪ YouTube Music playback\n♪ Synced playlists & liked songs\n♪ Word-by-word karaoke lyrics",
            "♪ YouTube Music 播放\n♪ 歌单与收藏同步\n♪ 逐字卡拉 OK 歌词")
        perks.font = Theme.semibold(15)
        perks.textColor = Theme.primaryText
        perks.textAlignment = .left
        perks.numberOfLines = 0
        perks.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(perks)

        let next = UIButton(type: .system)
        next.setTitle(OnboardText.tr("Tiếp tục", "Continue", "继续"), for: .normal)
        next.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        next.setTitleColor(.white, for: .normal)
        next.backgroundColor = Theme.accent
        next.layer.cornerRadius = 16
        next.addTarget(self, action: #selector(continueTapped), for: .touchUpInside)
        next.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(next)

        NSLayoutConstraint.activate([
            logo.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 80),
            logo.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            logo.widthAnchor.constraint(equalToConstant: 100),
            logo.heightAnchor.constraint(equalToConstant: 100),
            title.topAnchor.constraint(equalTo: logo.bottomAnchor, constant: 24),
            title.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            title.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -48),
            body.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 14),
            body.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            body.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -56),
            perks.topAnchor.constraint(equalTo: body.bottomAnchor, constant: 26),
            perks.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            perks.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -72),
            next.topAnchor.constraint(equalTo: perks.bottomAnchor, constant: 36),
            next.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            next.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -64),
            next.heightAnchor.constraint(equalToConstant: 56)
        ])
    }

    @objc private func continueTapped() { onContinue?() }
}

// MARK: - Trang 3: đăng nhập / đăng ký bắt buộc

private final class AuthPageVC: UIViewController {
    var onEnter: (() -> Void)?
    var onLoginRequest: (() -> Void)?

    private let statusLabel = UILabel()
    private let actionButton = UIButton(type: .system)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background

        let icon = UIImageView(image: Icons.sfsymbol("person.crop.circle.badge.checkmark", size: 64))
        icon.tintColor = Theme.accent
        icon.contentMode = .scaleAspectFit
        icon.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(icon)

        let title = UILabel()
        title.font = Theme.heavy(30)
        title.textColor = Theme.primaryText
        title.textAlignment = .center
        title.numberOfLines = 0
        title.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(title)
        title.text = OnboardText.tr("Đăng nhập để tiếp tục", "Sign in to continue", "登录以继续")

        let body = UILabel()
        body.font = Theme.regular(15)
        body.textColor = Theme.secondaryText
        body.textAlignment = .center
        body.numberOfLines = 0
        body.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(body)
        body.text = OnboardText.tr(
            "MilYan cần một tài khoản để đồng bộ thư viện và bảo vệ trải nghiệm của bạn. Chưa có tài khoản? Đăng ký ngay — hoàn toàn miễn phí.",
            "MilYan needs an account to sync your library and keep your experience safe. No account yet? Sign up — completely free.",
            "MilYan 需要账号来同步您的资料库并保障使用安全。还没有账号？立即注册——完全免费。")

        statusLabel.font = Theme.semibold(14)
        statusLabel.textColor = Theme.accent
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statusLabel)

        actionButton.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        actionButton.layer.cornerRadius = 16
        actionButton.addTarget(self, action: #selector(actionTapped), for: .touchUpInside)
        actionButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(actionButton)

        NSLayoutConstraint.activate([
            icon.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 90),
            icon.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            icon.widthAnchor.constraint(equalToConstant: 84),
            icon.heightAnchor.constraint(equalToConstant: 84),
            title.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 22),
            title.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            title.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -48),
            body.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 12),
            body.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            body.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -56),
            statusLabel.topAnchor.constraint(equalTo: body.bottomAnchor, constant: 18),
            statusLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            statusLabel.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -56),
            actionButton.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 26),
            actionButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            actionButton.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -64),
            actionButton.heightAnchor.constraint(equalToConstant: 56)
        ])
        refresh()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refresh()
    }

    func refresh() {
        if SupabaseAuth.shared.isSignedIn {
            statusLabel.text = SupabaseAuth.shared.currentEmail
            actionButton.setTitle(OnboardText.tr("Vào app", "Continue", "继续"), for: .normal)
            actionButton.setTitleColor(.white, for: .normal)
            actionButton.backgroundColor = Theme.accent
        } else {
            statusLabel.text = ""
            actionButton.setTitle(OnboardText.tr("Đăng nhập / Đăng ký", "Sign in / Sign up", "登录 / 注册"), for: .normal)
            actionButton.setTitleColor(.white, for: .normal)
            actionButton.backgroundColor = Theme.accent
        }
    }

    @objc private func actionTapped() {
        if SupabaseAuth.shared.isSignedIn {
            onEnter?()
        } else {
            onLoginRequest?()
        }
    }
}



