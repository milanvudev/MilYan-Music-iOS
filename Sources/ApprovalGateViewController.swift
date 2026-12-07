import UIKit

/// Màn chặn khi tài khoản chưa được chủ app duyệt: tự kiểm tra lại mỗi 15 giây,
/// có nút "Kiểm tra lại" thủ công và "Đăng xuất". Không có nút đóng —
/// phải được duyệt mới dùng được app.
final class ApprovalGateViewController: UIViewController {
    private var timer: Timer?
    private let statusLabel = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background

        let icon = UIImageView(image: Icons.sfsymbol("hourglass", size: 60))
        icon.tintColor = Theme.accent
        icon.contentMode = .scaleAspectFit
        icon.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(icon)

        let titleLabel = UILabel()
        titleLabel.text = L("Đang chờ duyệt")
        titleLabel.font = Theme.heavy(30)
        titleLabel.textColor = Theme.primaryText
        titleLabel.textAlignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(titleLabel)

        let email = UILabel()
        email.text = SupabaseAuth.shared.currentEmail
        email.font = Theme.semibold(16)
        email.textColor = Theme.accent
        email.textAlignment = .center
        email.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(email)

        let message = UILabel()
        message.text = L("Tài khoản của bạn đang chờ chủ app duyệt. Sau khi được duyệt, app sẽ tự mở — hoặc bấm \"Kiểm tra lại\".")
        message.font = Theme.regular(15)
        message.textColor = Theme.secondaryText
        message.textAlignment = .center
        message.numberOfLines = 0
        message.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(message)

        statusLabel.font = Theme.regular(13)
        statusLabel.textColor = Theme.secondaryText
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statusLabel)

        let recheck = UIButton(type: .system)
        recheck.setTitle(L("Kiểm tra lại"), for: .normal)
        recheck.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        recheck.setTitleColor(.white, for: .normal)
        recheck.backgroundColor = Theme.accent
        recheck.layer.cornerRadius = 16
        recheck.addTarget(self, action: #selector(recheckTapped), for: .touchUpInside)
        recheck.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(recheck)

        let logout = UIButton(type: .system)
        logout.setTitle(L("Đăng xuất"), for: .normal)
        logout.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        logout.setTitleColor(.systemRed, for: .normal)
        logout.layer.cornerRadius = 14
        logout.layer.borderWidth = 1
        logout.layer.borderColor = UIColor.systemRed.withAlphaComponent(0.4).cgColor
        logout.addTarget(self, action: #selector(logoutTapped), for: .touchUpInside)
        logout.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(logout)

        NSLayoutConstraint.activate([
            icon.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 120),
            icon.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            icon.widthAnchor.constraint(equalToConstant: 72),
            icon.heightAnchor.constraint(equalToConstant: 72),
            titleLabel.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 20),
            titleLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            titleLabel.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -48),
            email.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8),
            email.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            message.topAnchor.constraint(equalTo: email.bottomAnchor, constant: 14),
            message.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            message.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -56),
            statusLabel.topAnchor.constraint(equalTo: message.bottomAnchor, constant: 10),
            statusLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            statusLabel.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -56),
            recheck.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 28),
            recheck.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            recheck.widthAnchor.constraint(equalToConstant: 240),
            recheck.heightAnchor.constraint(equalToConstant: 52),
            logout.topAnchor.constraint(equalTo: recheck.bottomAnchor, constant: 14),
            logout.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            logout.widthAnchor.constraint(equalToConstant: 240),
            logout.heightAnchor.constraint(equalToConstant: 48)
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            self?.recheck()
        }
        recheck()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        timer?.invalidate()
        timer = nil
    }

    private func recheck() {
        statusLabel.text = L("Đang kiểm tra…")
        SupabaseAuth.shared.checkApproval { [weak self] status in
            guard let self = self else { return }
            switch status {
            case .approved:
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                self.dismiss(animated: true)
            case .pending:
                self.statusLabel.text = L("Vẫn đang chờ — chủ app sẽ duyệt sớm.")
            case .unreachable:
                self.statusLabel.text = L("Không kết nối được máy chủ — thử lại sau.")
            }
        }
    }

    @objc private func recheckTapped() { recheck() }

    @objc private func logoutTapped() {
        SupabaseAuth.shared.signOut()
        // RootViewController nghe .supabaseAuthChanged → hiện lại màn đăng nhập bắt buộc.
    }
}
