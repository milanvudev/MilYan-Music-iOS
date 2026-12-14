import UIKit

/// Đăng nhập Supabase → kiểm tra email có trong bảng `admins` không → vào dashboard.
final class LoginViewController: UIViewController {
    private let emailField = UITextField()
    private let passField = UITextField()
    private let loginButton = UIButton(type: .system)
    private let statusLabel = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "MilYan Admin"
        view.backgroundColor = .milBackground

        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false

        let logo = UILabel()
        logo.text = "🛠"
        logo.font = .systemFont(ofSize: 52)
        logo.textAlignment = .center

        emailField.placeholder = "Email admin"
        emailField.borderStyle = .roundedRect
        emailField.keyboardType = .emailAddress
        emailField.autocapitalizationType = .none
        emailField.autocorrectionType = .no
        emailField.textContentType = .username

        passField.placeholder = "Mật khẩu"
        passField.borderStyle = .roundedRect
        passField.isSecureTextEntry = true
        passField.textContentType = .password

        loginButton.setTitle("Đăng nhập", for: .normal)
        loginButton.titleLabel?.font = .boldSystemFont(ofSize: 17)
        loginButton.backgroundColor = .milRed
        loginButton.setTitleColor(.white, for: .normal)
        loginButton.layer.cornerRadius = 12
        loginButton.heightAnchor.constraint(equalToConstant: 48).isActive = true
        loginButton.addTarget(self, action: #selector(loginTapped), for: .touchUpInside)

        statusLabel.font = .systemFont(ofSize: 13)
        statusLabel.textColor = .milSecondaryLabel
        statusLabel.numberOfLines = 0
        statusLabel.textAlignment = .center

        [logo, emailField, passField, loginButton, statusLabel].forEach { stack.addArrangedSubview($0) }
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -60),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -32)
        ])

        // Đã có session còn hạn → thử vào thẳng dashboard.
        if AdminAuth.shared.isSignedIn { checkAdminAndEnter() }
    }

    @objc private func loginTapped() {
        let email = emailField.text?.trimmingCharacters(in: .whitespaces) ?? ""
        let pass = passField.text ?? ""
        guard !email.isEmpty, !pass.isEmpty else {
            statusLabel.text = "Nhập email và mật khẩu."
            return
        }
        statusLabel.text = "Đang đăng nhập…"
        loginButton.isEnabled = false
        AdminAuth.shared.signIn(email: email, password: pass) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.loginButton.isEnabled = true
                switch result {
                case .success:
                    self.checkAdminAndEnter()
                case .failure(let e):
                    self.statusLabel.text = e.localizedDescription
                }
            }
        }
    }

    /// Gọi /rest/v1/admins — RLS chỉ trả row khi email thuộc danh sách admin.
    private func checkAdminAndEnter() {
        statusLabel.text = "Đang kiểm tra quyền admin…"
        AdminAuth.shared.api(path: "/rest/v1/admins?select=email&limit=1") { [weak self] status, obj in
            DispatchQueue.main.async {
                guard let self = self else { return }
                let rows = obj as? [[String: Any]] ?? []
                if status == 200, !rows.isEmpty {
                    self.statusLabel.text = ""
                    let dash = DashboardViewController(style: .grouped)
                    self.navigationController?.setViewControllers([dash], animated: true)
                } else {
                    AdminAuth.shared.signOut()
                    self.statusLabel.text = "Tài khoản này không có quyền admin."
                }
            }
        }
    }
}
