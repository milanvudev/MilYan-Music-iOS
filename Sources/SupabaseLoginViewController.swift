import UIKit

/// Cổng đăng nhập Supabase — màn chào MilYan + form email/mật khẩu.
/// Nền gradient + quầng sáng accent, form nổi trên card kính; đăng nhập
/// hoặc đăng ký tuỳ chọn, "Để sau" bỏ qua. Phiên lưu Keychain, tự refresh.
final class SupabaseLoginViewController: UIViewController {
    private let scrollView = UIScrollView()
    private let content = UIView()
    private let statusLabel = UILabel()

    private let emailField = UITextField()
    private let passField = UITextField()
    private let passToggle = UIButton(type: .system)
    private let primaryButton = UIButton(type: .system)
    private let spinner = UIActivityIndicatorView(style: .white)
    private let toggleButton = UIButton(type: .system)
    private let errorLabel = UILabel()
    private var signingUp = false
    private var busy = false
    private var primaryLabel: UILabel?
    private var closeButton: UIButton?
    private var laterButton: UIButton?
    /// true = cổng bắt buộc (mở app chưa đăng nhập): ẩn "Để sau" và nút X.
    var requiresLogin = false

    func setRequiresLogin(_ value: Bool) {
        requiresLogin = value
        applyGateMode()
    }

    private func applyGateMode() {
        closeButton?.isHidden = requiresLogin
        laterButton?.isHidden = requiresLogin
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        buildBackdrop()

        let bar = UIView()
        bar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bar)

        let titleLabel = UILabel()
        titleLabel.text = L("Tài khoản")
        titleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        titleLabel.textColor = Theme.primaryText
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(titleLabel)

        let close = UIButton(type: .system)
        close.setImage(Icons.sfsymbol("xmark", size: 16), for: .normal)
        close.tintColor = Theme.secondaryText
        close.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        close.translatesAutoresizingMaskIntoConstraints = false
        closeButton = close
        bar.addSubview(close)

        titleLabel.centerYAnchor.constraint(equalTo: bar.centerYAnchor).isActive = true
        titleLabel.centerXAnchor.constraint(equalTo: bar.centerXAnchor).isActive = true
        close.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -8)
        close.centerYAnchor.constraint(equalTo: bar.centerYAnchor).isActive = true
        close.widthAnchor.constraint(equalToConstant: 36).isActive = true
        close.heightAnchor.constraint(equalToConstant: 36).isActive = true

        statusLabel.font = .systemFont(ofSize: 13)
        statusLabel.textColor = Theme.secondaryText
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statusLabel)

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        scrollView.showsVerticalScrollIndicator = false
        scrollView.keyboardDismissMode = .onDrag
        view.addSubview(scrollView)
        content.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(content)

        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            bar.heightAnchor.constraint(equalToConstant: 40),
            statusLabel.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 4),
            statusLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            statusLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            scrollView.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 8),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            content.topAnchor.constraint(equalTo: scrollView.topAnchor),
            content.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
            content.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor),
            content.widthAnchor.constraint(equalTo: scrollView.widthAnchor)
        ])

        statusLabel.text = requiresLogin
            ? L("Đăng nhập để sử dụng MilYan.")
            : (SupabaseAuth.shared.isSignedIn
                ? L("Đã đăng nhập tài khoản MilYan.")
                : L("Đăng nhập để đồng bộ tài khoản MilYan của bạn."))
        buildContent()
        applyGateMode()
    }

    // MARK: - Nền: gradient + 2 quầng sáng accent

    private var bgGradient: CAGradientLayer?

    private func buildBackdrop() {
        let gradient = CAGradientLayer()
        gradient.colors = [
            Theme.card.withAlphaComponent(0.55).cgColor,
            Theme.background.cgColor,
            Theme.background.cgColor
        ]
        gradient.locations = [0, 0.45, 1]
        view.layer.insertSublayer(gradient, at: 0)
        bgGradient = gradient

        // Hai quầng sáng mềm: accent phía trên, tone phụ phía dưới —
        // gradient radial vẽ sẵn một lần, rẻ hơn shadow/blur mỗi frame.
        for (cyFraction, size, alpha) in [(CGFloat(-0.30), CGFloat(300), CGFloat(0.9)),
                                          (CGFloat(0.62), CGFloat(340), CGFloat(0.55))] {
            let glow = UIImageView(image: Self.radialGlow(size: size, color: Theme.accent, alpha: alpha))
            glow.contentMode = .scaleAspectFill
            glow.isUserInteractionEnabled = false
            glow.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(glow)
            view.sendSubviewToBack(glow)
            NSLayoutConstraint.activate([
                glow.centerXAnchor.constraint(equalTo: view.centerXAnchor, constant: cyFraction > 0 ? -110 : 110),
                cyFraction > 0
                    ? glow.topAnchor.constraint(equalTo: view.centerYAnchor, constant: -60)
                    : glow.bottomAnchor.constraint(equalTo: view.centerYAnchor, constant: 40),
                glow.widthAnchor.constraint(equalToConstant: size),
                glow.heightAnchor.constraint(equalToConstant: size)
            ])
        }
    }

    /// Ảnh glow radial: tâm đặc → trong suốt ở rìa.
    private static func radialGlow(size: CGFloat, color: UIColor, alpha: CGFloat) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        return renderer.image { ctx in
            let c = CGPoint(x: size / 2, y: size / 2)
            let colors = [color.withAlphaComponent(alpha).cgColor,
                          color.withAlphaComponent(0).cgColor] as CFArray
            guard let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                     colors: colors, locations: [0, 1]) else { return }
            ctx.cgContext.drawRadialGradient(g, startCenter: c, startRadius: 0,
                                             endCenter: c, endRadius: size / 2, options: [])
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        bgGradient?.frame = view.bounds
    }

    // MARK: - Dựng nội dung

    private func buildContent() {
        content.subviews.forEach { $0.removeFromSuperview() }
        SupabaseAuth.shared.isSignedIn ? buildSignedIn() : buildForm()
        applyGateMode()
    }

    private func headerStack() -> UIStackView {
        let logo = UIImageView(image: UIImage(named: "MilYanLogo"))
        logo.contentMode = .scaleAspectFit
        logo.layer.cornerRadius = 30
        logo.clipsToBounds = true
        logo.layer.borderWidth = 1
        logo.layer.borderColor = Theme.accent.withAlphaComponent(0.35).cgColor
        logo.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            logo.widthAnchor.constraint(equalToConstant: 104),
            logo.heightAnchor.constraint(equalToConstant: 104)
        ])

        let appName = UILabel()
        appName.text = "MilYan"
        appName.font = Theme.heavy(38)
        appName.textColor = Theme.primaryText
        appName.textAlignment = .center

        let tagline = UILabel()
        tagline.text = L("Nghe nhạc YouTube Music")
        tagline.font = Theme.regular(15)
        tagline.textColor = Theme.secondaryText
        tagline.textAlignment = .center

        let stack = UIStackView(arrangedSubviews: [logo, appName, tagline])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 10
        return stack
    }

    /// Ô nhập liệu: icon trái trong nền card bo góc.
    private func field(_ field: UITextField, icon: String, placeholder: String, secure: Bool = false) -> UIView {
        let box = UIView()
        box.backgroundColor = Theme.card
        box.layer.cornerRadius = Theme.Radius.sheet
        box.layer.borderWidth = 0.5
        box.layer.borderColor = Theme.separator.cgColor

        let ic = UIImageView(image: Icons.sfsymbol(icon, size: 17))
        ic.tintColor = Theme.secondaryText
        ic.contentMode = .scaleAspectFit
        ic.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(ic)

        field.font = .systemFont(ofSize: 16)
        field.textColor = Theme.primaryText
        field.attributedPlaceholder = NSAttributedString(
            string: placeholder,
            attributes: [.foregroundColor: Theme.secondaryText,
                         .font: UIFont.systemFont(ofSize: 16)])
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.keyboardType = secure ? .default : .emailAddress
        field.isSecureTextEntry = secure
        field.borderStyle = .none
        field.backgroundColor = .clear
        field.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(field)

        NSLayoutConstraint.activate([
            box.heightAnchor.constraint(equalToConstant: 54),
            ic.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 16),
            ic.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            ic.widthAnchor.constraint(equalToConstant: 22),
            field.leadingAnchor.constraint(equalTo: ic.trailingAnchor, constant: 12),
            field.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -16),
            field.centerYAnchor.constraint(equalTo: box.centerYAnchor)
        ])
        return box
    }

    private func buildForm() {
        let header = headerStack()
        header.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(header)

        let emailBox = field(emailField, icon: "envelope", placeholder: L("Email"))
        emailBox.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(emailBox)

        // Mật khẩu + nút hiện/ẩn.
        let passBox = field(passField, icon: "lock", placeholder: L("Mật khẩu"), secure: true)
        passField.returnKeyType = .go
        passField.addTarget(self, action: #selector(primaryTapped), for: .editingDidEndOnExit)
        passToggle.setImage(Icons.sfsymbol("eye", size: 17), for: .normal)
        passToggle.tintColor = Theme.secondaryText
        passToggle.addTarget(self, action: #selector(togglePassTapped), for: .touchUpInside)
        passToggle.translatesAutoresizingMaskIntoConstraints = false
        passBox.addSubview(passToggle)
        NSLayoutConstraint.activate([
            passToggle.trailingAnchor.constraint(equalTo: passBox.trailingAnchor, constant: -12),
            passToggle.centerYAnchor.constraint(equalTo: passBox.centerYAnchor),
            passToggle.widthAnchor.constraint(equalToConstant: 30),
            passToggle.heightAnchor.constraint(equalToConstant: 30),
            passField.trailingAnchor.constraint(equalTo: passToggle.leadingAnchor, constant: -4)
        ])
        passBox.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(passBox)

        errorLabel.font = Theme.semibold(13)
        errorLabel.textColor = .systemRed
        errorLabel.textAlignment = .center
        errorLabel.numberOfLines = 0
        errorLabel.isHidden = true
        errorLabel.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(errorLabel)

        // Nút chính: gradient accent + bóng nhẹ.
        primaryButton.layer.cornerRadius = 16
        primaryButton.addTarget(self, action: #selector(primaryTapped), for: .touchUpInside)
        primaryButton.translatesAutoresizingMaskIntoConstraints = false
        let btnLabel = UILabel()
        btnLabel.text = L("Đăng nhập")
        btnLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        btnLabel.textColor = .white
        btnLabel.textAlignment = .center
        btnLabel.translatesAutoresizingMaskIntoConstraints = false
        primaryButton.addSubview(btnLabel)
        primaryLabel = btnLabel
        NSLayoutConstraint.activate([
            btnLabel.centerXAnchor.constraint(equalTo: primaryButton.centerXAnchor),
            btnLabel.centerYAnchor.constraint(equalTo: primaryButton.centerYAnchor)
        ])
        paintPrimaryButton()
        primaryButton.layer.shadowColor = Theme.accent.cgColor
        primaryButton.layer.shadowOpacity = 0.35
        primaryButton.layer.shadowRadius = 16
        primaryButton.layer.shadowOffset = CGSize(width: 0, height: 6)
        content.addSubview(primaryButton)

        spinner.color = .white
        spinner.hidesWhenStopped = true
        spinner.translatesAutoresizingMaskIntoConstraints = false
        primaryButton.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: primaryButton.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: primaryButton.centerYAnchor)
        ])

        toggleButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        toggleButton.setTitleColor(Theme.accent, for: .normal)
        toggleButton.addTarget(self, action: #selector(toggleTapped), for: .touchUpInside)
        toggleButton.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(toggleButton)

        let later = UIButton(type: .system)
        later.setTitle(L("Để sau"), for: .normal)
        later.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        later.setTitleColor(Theme.secondaryText, for: .normal)
        later.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        later.translatesAutoresizingMaskIntoConstraints = false
        laterButton = later
        content.addSubview(later)

        let width = view.bounds.width
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: content.topAnchor, constant: 48),
            header.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            header.widthAnchor.constraint(equalToConstant: min(width - 48, 360)),
            emailBox.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 44),
            emailBox.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            emailBox.widthAnchor.constraint(equalTo: content.widthAnchor, constant: -48),
            passBox.topAnchor.constraint(equalTo: emailBox.bottomAnchor, constant: 14),
            passBox.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            passBox.widthAnchor.constraint(equalTo: emailBox.widthAnchor),
            errorLabel.topAnchor.constraint(equalTo: passBox.bottomAnchor, constant: 10),
            errorLabel.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            errorLabel.widthAnchor.constraint(equalTo: content.widthAnchor, constant: -64),
            primaryButton.topAnchor.constraint(equalTo: errorLabel.bottomAnchor, constant: 18),
            primaryButton.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            primaryButton.widthAnchor.constraint(equalTo: emailBox.widthAnchor),
            primaryButton.heightAnchor.constraint(equalToConstant: 56),
            toggleButton.topAnchor.constraint(equalTo: primaryButton.bottomAnchor, constant: 18),
            toggleButton.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            later.topAnchor.constraint(equalTo: toggleButton.bottomAnchor, constant: 26),
            later.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            later.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -40)
        ])
        refreshModeLabels()
    }

    private func paintPrimaryButton() {
        primaryButton.backgroundColor = Theme.accent
    }

    /// Trạng thái đã đăng nhập: checkmark lớn + email + nút đăng xuất.
    private func buildSignedIn() {
        let check = UIImageView(image: Icons.sfsymbol("checkmark.circle.fill", size: 64))
        check.tintColor = .systemGreen
        check.contentMode = .scaleAspectFit
        check.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(check)

        let appName = UILabel()
        appName.text = "MilYan"
        appName.font = Theme.heavy(34)
        appName.textColor = Theme.primaryText
        appName.textAlignment = .center
        appName.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(appName)

        let email = UILabel()
        email.text = SupabaseAuth.shared.currentEmail
        email.font = Theme.semibold(16)
        email.textColor = Theme.secondaryText
        email.textAlignment = .center
        email.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(email)

        let done = UILabel()
        done.text = L("Đã đăng nhập — tài khoản MilYan của bạn đã sẵn sàng.")
        done.font = Theme.regular(14)
        done.textColor = Theme.accent
        done.textAlignment = .center
        done.numberOfLines = 0
        done.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(done)

        let logout = makeGhostButton(title: L("Đăng xuất"), color: .systemRed, action: #selector(logoutTapped))
        let done2 = makePrimarySmallButton(title: L("Xong"), action: #selector(closeTapped))

        NSLayoutConstraint.activate([
            check.topAnchor.constraint(equalTo: content.topAnchor, constant: 72),
            check.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            check.widthAnchor.constraint(equalToConstant: 72),
            check.heightAnchor.constraint(equalToConstant: 72),
            appName.topAnchor.constraint(equalTo: check.bottomAnchor, constant: 18),
            appName.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            email.topAnchor.constraint(equalTo: appName.bottomAnchor, constant: 6),
            email.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            done.topAnchor.constraint(equalTo: email.bottomAnchor, constant: 12),
            done.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            done.widthAnchor.constraint(equalTo: content.widthAnchor, constant: -64),
            logout.topAnchor.constraint(equalTo: done.bottomAnchor, constant: 34),
            logout.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            logout.widthAnchor.constraint(equalToConstant: 220),
            logout.heightAnchor.constraint(equalToConstant: 48),
            done2.topAnchor.constraint(equalTo: logout.bottomAnchor, constant: 14),
            done2.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            done2.widthAnchor.constraint(equalToConstant: 220),
            done2.heightAnchor.constraint(equalToConstant: 48),
            done2.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -40)
        ])
    }

    private func makeGhostButton(title: String, color: UIColor, action: Selector) -> UIButton {
        let b = UIButton(type: .system)
        b.setTitle(title, for: .normal)
        b.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        b.setTitleColor(color, for: .normal)
        b.layer.cornerRadius = 14
        b.layer.borderWidth = 1
        b.layer.borderColor = color.withAlphaComponent(0.4).cgColor
        b.addTarget(self, action: action, for: .touchUpInside)
        b.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(b)
        return b
    }

    private func makePrimarySmallButton(title: String, action: Selector) -> UIButton {
        let b = UIButton(type: .system)
        b.setTitle(title, for: .normal)
        b.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        b.setTitleColor(.white, for: .normal)
        b.backgroundColor = Theme.accent
        b.layer.cornerRadius = 14
        b.addTarget(self, action: action, for: .touchUpInside)
        b.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(b)
        return b
    }

    private func refreshModeLabels() {
        primaryLabel?.text = signingUp ? L("Đăng ký") : L("Đăng nhập")
        toggleButton.setTitle(signingUp ? L("Đã có tài khoản? Đăng nhập") : L("Chưa có tài khoản? Đăng ký"), for: .normal)
    }

    // MARK: - Actions

    @objc private func togglePassTapped() {
        passField.isSecureTextEntry.toggle()
        passToggle.setImage(Icons.sfsymbol(passField.isSecureTextEntry ? "eye" : "eye.slash", size: 17), for: .normal)
    }

    @objc private func toggleTapped() {
        signingUp.toggle()
        errorLabel.isHidden = true
        refreshModeLabels()
    }

    @objc private func primaryTapped() {
        guard !busy else { return }
        let email = emailField.text?.trimmingCharacters(in: .whitespaces) ?? ""
        let pass = passField.text ?? ""
        guard !email.isEmpty, !pass.isEmpty else {
            showError(L("Nhập email và mật khẩu"))
            return
        }
        busy = true
        spinner.startAnimating()
        primaryLabel?.alpha = 0
        statusLabel.text = signingUp ? L("Đang tạo tài khoản…") : L("Đang đăng nhập…")
        errorLabel.isHidden = true
        view.endEditing(true)

        if signingUp {
            SupabaseAuth.shared.signUp(email: email, password: pass) { [weak self] result in
                DispatchQueue.main.async {
                    self?.busy = false
                    self?.spinner.stopAnimating()
                    self?.primaryLabel?.alpha = 1
                    switch result {
                    case .success(let session):
                        if session != nil {
                            self?.finish()
                        } else {
                            self?.statusLabel.text = L("Đã gửi email xác nhận — mở hộp thư rồi đăng nhập.")
                            self?.signingUp = false
                            self?.refreshModeLabels()
                        }
                    case .failure(let e):
                        self?.showError(e.localizedDescription)
                        self?.statusLabel.text = L("Đăng nhập để đồng bộ tài khoản MilYan của bạn.")
                    }
                }
            }
        } else {
            SupabaseAuth.shared.signIn(email: email, password: pass) { [weak self] result in
                DispatchQueue.main.async {
                    self?.busy = false
                    self?.spinner.stopAnimating()
                    self?.primaryLabel?.alpha = 1
                    switch result {
                    case .success: self?.finish()
                    case .failure(let e):
                        self?.showError(e.localizedDescription)
                        self?.statusLabel.text = L("Đăng nhập để đồng bộ tài khoản MilYan của bạn.")
                    }
                }
            }
        }
    }

    private func finish() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        buildContent()
        statusLabel.text = L("Đăng nhập thành công!")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
            self?.dismiss(animated: true)
        }
    }

    private func showError(_ msg: String) {
        errorLabel.text = msg
        errorLabel.isHidden = false
    }

    @objc private func logoutTapped() {
        SupabaseAuth.shared.signOut()
        buildContent()
        statusLabel.text = L("Đăng nhập để đồng bộ tài khoản MilYan của bạn.")
    }

    @objc private func closeTapped() { dismiss(animated: true) }
}

