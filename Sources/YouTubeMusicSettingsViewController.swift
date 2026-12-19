import UIKit

/// Cài đặt nguồn YouTube Music: liên kết tài khoản (cookie phiên đăng nhập,
/// giống cách Music Assistant yêu cầu) + địa chỉ PO Token server.
/// PO Token do một server riêng sinh ra (BotGuard không chạy được trên iOS);
/// token gắn với IP công khai nên server phải cùng mạng với iPhone.
final class YouTubeMusicSettingsViewController: UIViewController {
    private let statusLabel = UILabel()
    private let linkButton = UIButton(type: .system)
    private let unlinkButton = UIButton(type: .system)
    private let cookieButton = UIButton(type: .system)
    private let potField = UITextField()
    private let note = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "YouTube Music"
        view.backgroundColor = Theme.background
        navigationItem.largeTitleDisplayMode = .never

        statusLabel.font = Theme.semibold(15)
        statusLabel.textColor = Theme.primaryText
        statusLabel.numberOfLines = 0

        styleButton(linkButton, title: L("Liên kết tài khoản YouTube Music"), filled: true)
        linkButton.addTarget(self, action: #selector(linkTapped), for: .touchUpInside)
        styleButton(unlinkButton, title: L("Ngắt liên kết"), filled: false)
        unlinkButton.addTarget(self, action: #selector(unlinkTapped), for: .touchUpInside)
        styleButton(cookieButton, title: L("Dán cookie thủ công…"), filled: false)
        cookieButton.addTarget(self, action: #selector(cookieTapped), for: .touchUpInside)

        potField.placeholder = L("Địa chỉ PO Token server (tuỳ chọn)")
        potField.font = Theme.regular(15)
        potField.textColor = Theme.primaryText
        potField.backgroundColor = Theme.card
        potField.layer.cornerRadius = 10
        potField.autocapitalizationType = .none
        potField.autocorrectionType = .no
        potField.keyboardType = .URL
        potField.clearButtonMode = .whileEditing
        potField.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 10))
        potField.leftViewMode = .always
        potField.heightAnchor.constraint(equalToConstant: 46).isActive = true
        potField.text = PoToken.server ?? ""

        note.numberOfLines = 0
        note.font = Theme.regular(13)
        note.textColor = Theme.secondaryText
        note.text = L("• Tài khoản: đăng nhập YouTube/YouTube Music trong app — request được coi là \"đã đăng nhập\", ít bị YouTube nghi robot hơn (nên dùng tài khoản YouTube Music Premium). Hoặc dán cookie thủ công: mở music.youtube.com trên trình duyệt, đăng nhập, mở DevTools ▸ Network, reload, click request /browse, tab Headers ▸ Request Headers ▸ copy giá trị Cookie (phải chứa __Secure-3PAPISID; đóng tab ẩn danh ngay sau khi copy).\n• PO Token server: YouTube đôi khi đòi \"bằng chứng nguồn gốc\" (Proof-of-Origin) trước khi trả link phát. Token do một chương trình riêng sinh ra (vd webpo-generator, bgutil-ytdlp-pot-provider) — app không tự tạo được. Token gắn với IP công khai nên server phải chạy CÙNG MẠNG với iPhone (tự host trong nhà, điện thoại cùng Wi-Fi); server trên internet không dùng được.\n• Khi đã điền địa chỉ server và mọi client thường đều thất bại, app sẽ thử thêm client YouTube Music web kèm poToken như Music Assistant.")

        let save = UIButton(type: .system)
        save.setTitle(L("Lưu"), for: .normal)
        save.titleLabel?.font = Theme.bold(17)
        save.setTitleColor(.white, for: .normal)
        save.backgroundColor = Theme.accent
        save.layer.cornerRadius = 12
        save.heightAnchor.constraint(equalToConstant: 48).isActive = true
        save.addTarget(self, action: #selector(saveTapped), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [statusLabel, linkButton, unlinkButton, cookieButton, potField, save, note])
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16)
        ])
        view.addGestureRecognizer(UITapGestureRecognizer(target: view, action: #selector(UIView.endEditing(_:))))
        refreshStatus()
    }

    private func styleButton(_ b: UIButton, title: String, filled: Bool) {
        b.setTitle(title, for: .normal)
        b.titleLabel?.font = Theme.semibold(16)
        if filled {
            b.setTitleColor(.white, for: .normal)
            b.backgroundColor = Theme.accent
            b.layer.cornerRadius = 12
        } else {
            b.setTitleColor(Theme.accent, for: .normal)
            b.layer.cornerRadius = 12
            b.layer.borderWidth = 1
            b.layer.borderColor = Theme.accent.withAlphaComponent(0.4).cgColor
        }
        b.heightAnchor.constraint(equalToConstant: 48).isActive = true
    }

    private func refreshStatus() {
        if AccountSync.shared.isLinked(.youtubeMusic) {
            statusLabel.text = L("Trạng thái: đã liên kết") + (AccountSync.shared.accountName(.youtubeMusic).map { " (\($0))" } ?? "")
            linkButton.isHidden = true
            unlinkButton.isHidden = false
        } else {
            statusLabel.text = L("Trạng thái: chưa liên kết")
            linkButton.isHidden = false
            unlinkButton.isHidden = true
        }
    }

    @objc private func linkTapped() {
        AccountSync.shared.connect(.youtubeMusic, from: self) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let name):
                Toast.show(Lf("Đã liên kết %@", name))
            case .failure(let e):
                if !e.cancelled { Toast.show(e.message) }
            }
            self.refreshStatus()
        }
    }

    @objc private func unlinkTapped() {
        AccountSync.shared.disconnect(.youtubeMusic)
        refreshStatus()
        Toast.show(L("Đã ngắt liên kết"))
    }

    /// Dán cookie thủ công (giống ô "Login Cookie" của Music Assistant) —
    /// lưu vào cùng chỗ authHeaders đọc (Keychain "youtube.cookie").
    @objc private func cookieTapped() {
        AccountSync.prompt(from: self,
                           title: L("Cookie YouTube Music"),
                           message: L("Dán nguyên giá trị header Cookie (vd SAPISID=...; __Secure-3PAPISID=...)"),
                           placeholder: "SAPISID=…",
                           text: Keychain.get("youtube.cookie"),
                           action: L("Lưu")) { [weak self] value in
            guard let self = self, let cookie = value else { return }
            guard cookie.contains("SAPISID") else {
                Toast.show(L("Cookie không hợp lệ — phải chứa SAPISID"))
                return
            }
            Keychain.set(cookie, for: "youtube.cookie")
            // Đánh dấu đã liên kết để authHeaders/status nhận cookie này
            // (isLinked đọc key acct.youtube_music.name).
            UserDefaults.standard.set(L("Cookie thủ công"), forKey: "acct.youtube_music.name")
            self.refreshStatus()
            Toast.show(L("Đã lưu cookie"))
        }
    }

    @objc private func saveTapped() {
        view.endEditing(true)
        PoToken.server = potField.text ?? ""
        Toast.show(L("Đã lưu"))
    }
}
