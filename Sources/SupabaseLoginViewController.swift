import UIKit

/// Cổng đăng nhập Supabase: màn chào MilYan + form email/mật khẩu.
/// Đăng nhập hoặc đăng ký tuỳ chọn "Để sau" — phiên lưu Keychain, tự refresh.
final class SupabaseLoginViewController: UIViewController {
    private let gateView = UIView()
    private let statusLabel = UILabel()
    private let emailField = UITextField()
    private let passField = UITextField()
    private let primaryButton = UIButton(type: .system)
    private let toggleButton = UIButton(type: .system)
    private let errorLabel = UILabel()
    private var signingUp = false
    private var busy = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background

        let bar = UIView()
        bar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bar)

        let titleLabel = UILabel()
        titleLabel.text = L("Tài khoản")
        titleLabel.font = .systemFont(ofSize: 20, weight: .bold)
        titleLabel.textColor = Theme.primaryText
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(titleLabel)

        let close = UIButton(type: .system)
        close.setTitle(L("Đóng"), for: .normal)
        close.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        close.tintColor = Theme.accent
        close.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        close.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(close)

        titleLabel.centerYAnchor.constraint(equalTo: bar.centerYAnchor).isActive = true
        titleLabel.leadingAnchor.constraint(equalTo: bar.leadingAnchor).isActive = true
        close.trailingAnchor.constraint(equalTo: bar.trailingAnchor)
        close.centerYAnchor.constraint(equalTo: bar.centerYAnchor).isActive = true

        statusLabel.font = .systemFont(ofSize: 13)
        statusLabel.textColor = Theme.secondaryText
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statusLabel)

        gateView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(gateView)
        buildGate()

        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            bar.heightAnchor.constraint(equalToConstant: 40),
            statusLabel.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 8),
            statusLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            statusLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            gateView.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 10),
            gateView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            gateView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            gateView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        statusLabel.text = SupabaseAuth.shared.isSignedIn
            ? L("Đã đăng nhập tài khoản MilYan.")
            : L("Đăng nhập để đồng bộ tài khoản MilYan của bạn.")
    }

    // MARK: - Màn chào + form

    private func styleField(_ f: UITextField, placeholder: String, secure: Bool = false) {
        f.placeholder = placeholder
        f.font = .systemFont(ofSize: 16)
        f.textColor = Theme.primaryText
        f.backgroundColor = Theme.secondaryText.withAlphaComponent(0.08)
        f.layer.cornerRadius = 12
        f.autocorrectionType = .no
        f.autocapitalizationType = .none
        f.keyboardType = secure ? .default : .emailAddress
        f.isSecureTextEntry = secure
        f.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 14, height: 1))
        f.leftViewMode = .always
        f.translatesAutoresizingMaskIntoConstraints = false
    }

    private func buildGate() {
        gateView.subviews.forEach { $0.removeFromSuperview() }

        if SupabaseAuth.shared.isSignedIn {
            buildSignedIn()
            return
        }

        let logo = UIImageView(image: UIImage(named: "MilYanLogo"))
        logo.contentMode = .scaleAspectFit
        logo.layer.cornerRadius = 26
        logo.clipsToBounds = true
        logo.translatesAutoresizingMaskIntoConstraints = false
        gateView.addSubview(logo)

        let appName = UILabel()
        appName.text = "MilYan"
        appName.font = Theme.heavy(34)
        appName.textColor = Theme.primaryText
        appName.textAlignment = .center
        appName.translatesAutoresizingMaskIntoConstraints = false
        gateView.addSubview(appName)

        let tagline = UILabel()
        tagline.text = L("Nghe nhạc YouTube Music")
        tagline.font = Theme.regular(16)
        tagline.textColor = Theme.secondaryText
        tagline.textAlignment = .center
        tagline.translatesAutoresizingMaskIntoConstraints = false
        gateView.addSubview(tagline)

        styleField(emailField, placeholder: L("Email"))
        styleField(passField, placeholder: L("Mật khẩu"), secure: true)
        passField.returnKeyType = .go
        passField.addTarget(self, action: #selector(primaryTapped), for: .editingDidEndOnExit)
        gateView.addSubview(emailField)
        gateView.addSubview(passField)

        errorLabel.font = Theme.regular(13)
        errorLabel.textColor = .systemRed
        errorLabel.textAlignment = .center
        errorLabel.numberOfLines = 0
        errorLabel.isHidden = true
        errorLabel.translatesAutoresizingMaskIntoConstraints = false
        gateView.addSubview(errorLabel)

        primaryButton.backgroundColor = Theme.accent
        primaryButton.layer.cornerRadius = 12
        primaryButton.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        primaryButton.setTitleColor(.white, for: .normal)
        primaryButton.addTarget(self, action: #selector(primaryTapped), for: .touchUpInside)
        primaryButton.translatesAutoresizingMaskIntoConstraints = false
        gateView.addSubview(primaryButton)

        toggleButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
        toggleButton.tintColor = Theme.accent
        toggleButton.addTarget(self, action: #selector(toggleTapped), for: .touchUpInside)
        toggleButton.translatesAutoresizingMaskIntoConstraints = false
        gateView.addSubview(toggleButton)

        let later = UIButton(type: .system)
        later.setTitle(L("Để sau"), for: .normal)
        later.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        later.tintColor = Theme.secondaryText
        later.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        later.translatesAutoresizingMaskIntoConstraints = false
        gateView.addSubview(later)

        NSLayoutConstraint.activate([
            logo.centerXAnchor.constraint(equalTo: gateView.centerXAnchor),
            logo.centerYAnchor.constraint(equalTo: gateView.centerYAnchor, constant: -210),
            logo.widthAnchor.constraint(equalToConstant: 96),
            logo.heightAnchor.constraint(equalToConstant: 96),
            appName.topAnchor.constraint(equalTo: logo.bottomAnchor, constant: 20),
            appName.centerXAnchor.constraint(equalTo: gateView.centerXAnchor),
            tagline.topAnchor.constraint(equalTo: appName.bottomAnchor, constant: 6),
            tagline.centerXAnchor.constraint(equalTo: gateView.centerXAnchor),
            emailField.topAnchor.constraint(equalTo: tagline.bottomAnchor, constant: 40),
            emailField.centerXAnchor.constraint(equalTo: gateView.centerXAnchor),
            emailField.widthAnchor.constraint(equalToConstant: 300),
            emailField.heightAnchor.constraint(equalToConstant: 48),
            passField.topAnchor.constraint(equalTo: emailField.bottomAnchor, constant: 12),
            passField.centerXAnchor.constraint(equalTo: gateView.centerXAnchor),
            passField.widthAnchor.constraint(equalToConstant: 300),
            passField.heightAnchor.constraint(equalToConstant: 48),
            errorLabel.topAnchor.constraint(equalTo: passField.bottomAnchor, constant: 8),
            errorLabel.centerXAnchor.constraint(equalTo: gateView.centerXAnchor),
            errorLabel.widthAnchor.constraint(equalTo: gateView.widthAnchor, constant: -64),
            primaryButton.topAnchor.constraint(equalTo: errorLabel.bottomAnchor, constant: 14),
            primaryButton.centerXAnchor.constraint(equalTo: gateView.centerXAnchor),
            primaryButton.widthAnchor.constraint(equalToConstant: 300),
            primaryButton.heightAnchor.constraint(equalToConstant: 50),
            toggleButton.topAnchor.constraint(equalTo: primaryButton.bottomAnchor, constant: 14),
            toggleButton.centerXAnchor.constraint(equalTo: gateView.centerXAnchor),
            later.topAnchor.constraint(equalTo: toggleButton.bottomAnchor, constant: 20),
            later.centerXAnchor.constraint(equalTo: gateView.centerXAnchor)
        ])
        refreshModeLabels()
    }

    /// Trạng thái đã đăng nhập: hiện email + nút đăng xuất.
    private func buildSignedIn() {
        let logo = UIImageView(image: UIImage(named: "MilYanLogo"))
        logo.contentMode = .scaleAspectFit
        logo.layer.cornerRadius = 26
        logo.clipsToBounds = true
        logo.translatesAutoresizingMaskIntoConstraints = false
        gateView.addSubview(logo)

        let appName = UILabel()
        appName.text = "MilYan"
        appName.font = Theme.heavy(34)
        appName.textColor = Theme.primaryText
        appName.textAlignment = .center
        appName.translatesAutoresizingMaskIntoConstraints = false
        gateView.addSubview(appName)

        let email = UILabel()
        email.text = SupabaseAuth.shared.currentEmail
        email.font = Theme.semibold(17)
        email.textColor = Theme.primaryText
        email.textAlignment = .center
        email.translatesAutoresizingMaskIntoConstraints = false
        gateView.addSubview(email)

        let done = UILabel()
        done.text = L("Đã đăng nhập — tài khoản MilYan của bạn đã sẵn sàng.")
        done.font = Theme.regular(14)
        done.textColor = Theme.accent
        done.textAlignment = .center
        done.numberOfLines = 0
        done.translatesAutoresizingMaskIntoConstraints = false
        gateView.addSubview(done)

        let logout = UIButton(type: .system)
        logout.setTitle(L("Đăng xuất"), for: .normal)
        logout.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        logout.tintColor = .systemRed
        logout.addTarget(self, action: #selector(logoutTapped), for: .touchUpInside)
        logout.translatesAutoresizingMaskIntoConstraints = false
        gateView.addSubview(logout)

        let done2 = UIButton(type: .system)
        done2.setTitle(L("Xong"), for: .normal)
        done2.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        done2.tintColor = Theme.accent
        done2.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        done2.translatesAutoresizingMaskIntoConstraints = false
        gateView.addSubview(done2)

        NSLayoutConstraint.activate([
            logo.centerXAnchor.constraint(equalTo: gateView.centerXAnchor),
            logo.centerYAnchor.constraint(equalTo: gateView.centerYAnchor, constant: -190),
            logo.widthAnchor.constraint(equalToConstant: 96),
            logo.heightAnchor.constraint(equalToConstant: 96),
            appName.topAnchor.constraint(equalTo: logo.bottomAnchor, constant: 20),
            appName.centerXAnchor.constraint(equalTo: gateView.centerXAnchor),
            email.topAnchor.constraint(equalTo: appName.bottomAnchor, constant: 14),
            email.centerXAnchor.constraint(equalTo: gateView.centerXAnchor),
            done.topAnchor.constraint(equalTo: email.bottomAnchor, constant: 10),
            done.centerXAnchor.constraint(equalTo: gateView.centerXAnchor),
            done.widthAnchor.constraint(equalTo: gateView.widthAnchor, constant: -64),
            logout.topAnchor.constraint(equalTo: done.bottomAnchor, constant: 28),
            logout.centerXAnchor.constraint(equalTo: gateView.centerXAnchor),
            done2.topAnchor.constraint(equalTo: logout.bottomAnchor, constant: 18),
            done2.centerXAnchor.constraint(equalTo: gateView.centerXAnchor)
        ])
    }

    private func refreshModeLabels() {
        primaryButton.setTitle(signingUp ? L("Đăng ký") : L("Đăng nhập"), for: .normal)
        toggleButton.setTitle(signingUp ? L("Đã có tài khoản? Đăng nhập") : L("Chưa có tài khoản? Đăng ký"), for: .normal)
    }

    // MARK: - Actions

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
        primaryButton.alpha = 0.6
        statusLabel.text = signingUp ? L("Đang tạo tài khoản…") : L("Đang đăng nhập…")
        errorLabel.isHidden = true
        view.endEditing(true)

        if signingUp {
            SupabaseAuth.shared.signUp(email: email, password: pass) { [weak self] result in
                DispatchQueue.main.async {
                    self?.busy = false
                    self?.primaryButton.alpha = 1
                    switch result {
                    case .success(let session):
                        if session != nil {
                            self?.finish()
                        } else {
                            // Cần xác nhận email trước.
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
                    self?.primaryButton.alpha = 1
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
        gateView.subviews.forEach { $0.removeFromSuperview() }
        buildSignedIn()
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
        gateView.subviews.forEach { $0.removeFromSuperview() }
        buildGate()
        statusLabel.text = L("Đăng nhập để đồng bộ tài khoản MilYan của bạn.")
    }

    @objc private func closeTapped() { dismiss(animated: true) }
}
