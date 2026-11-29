import UIKit

/// Cấu hình nguồn phát trực tiếp: Deezer (dùng tài khoản đã liên kết) và Tidal (Client ID/Secret riêng).
final class MusicSourcesViewController: UIViewController {
    private let deezerStatus = UILabel()
    private let deezerButton = UIButton(type: .system)
    private let tidalId = UITextField()
    private let tidalSecret = UITextField()
    private let status = UILabel()
    private let save = UIButton(type: .system)
    private let check = UIButton(type: .system)
    private let note = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = L("Nguồn nhạc")
        view.backgroundColor = Theme.background
        navigationItem.largeTitleDisplayMode = .never

        deezerStatus.numberOfLines = 0
        deezerStatus.font = Theme.regular(14)
        deezerStatus.textColor = Theme.secondaryText
        deezerButton.titleLabel?.font = Theme.bold(15)
        deezerButton.setTitleColor(Theme.accent, for: .normal)
        deezerButton.contentHorizontalAlignment = .left
        deezerButton.addTarget(self, action: #selector(linkDeezer), for: .touchUpInside)
        refreshDeezer()

        for (f, p) in [(tidalId, "Tidal Client ID"), (tidalSecret, "Tidal Client Secret")] {
            f.placeholder = p
            f.font = Theme.regular(15)
            f.textColor = Theme.primaryText
            f.backgroundColor = Theme.card
            f.layer.cornerRadius = 10
            f.autocapitalizationType = .none
            f.autocorrectionType = .no
            f.clearButtonMode = .whileEditing
            f.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 10))
            f.leftViewMode = .always
            f.heightAnchor.constraint(equalToConstant: 46).isActive = true
        }
        tidalId.text = TidalProvider.shared.clientId
        tidalSecret.text = TidalProvider.shared.clientSecret

        status.numberOfLines = 0
        status.font = Theme.regular(14)
        status.textColor = Theme.secondaryText
        status.text = L("Tidal cần Client ID/Secret của riêng app (tạo miễn phí tại developer.tidal.com). Deezer dùng cookie tài khoản đã liên kết ở Cài đặt → Tài khoản nhạc.")

        for (b, t) in [(save, L("Lưu")), (check, L("Lưu & kiểm tra"))] {
            b.setTitle(t, for: .normal)
            b.titleLabel?.font = Theme.bold(17)
            b.setTitleColor(.white, for: .normal)
            b.backgroundColor = Theme.accent
            b.layer.cornerRadius = 12
            b.heightAnchor.constraint(equalToConstant: 48).isActive = true
        }
        save.addTarget(self, action: #selector(saveTapped), for: .touchUpInside)
        check.addTarget(self, action: #selector(checkTapped), for: .touchUpInside)

        note.numberOfLines = 0
        note.font = Theme.regular(13)
        note.textColor = Theme.secondaryText
        note.text = L("Chất lượng MP3/Lossless/Hi-Res chọn ở Cài đặt → Âm thanh. Deezer: tài khoản thường cho MP3, HiFi cho FLAC lossless (không có Hi-Res). Tidal: tuỳ gói có thể tới Hi-Res 24-bit/192 kHz; Tidal không có MP3 nên mức MP3 sẽ dùng AAC nén.")

        let tidalTitle = UILabel()
        tidalTitle.text = "Tidal"
        tidalTitle.font = Theme.heavy(17)
        tidalTitle.textColor = Theme.primaryText
        let deezerTitle = UILabel()
        deezerTitle.text = "Deezer"
        deezerTitle.font = Theme.heavy(17)
        deezerTitle.textColor = Theme.primaryText

        let stack = UIStackView(arrangedSubviews: [deezerTitle, deezerStatus, deezerButton,
                                                   tidalTitle, tidalId, tidalSecret, save, check, status, note])
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16)
        ])
        view.addGestureRecognizer(UITapGestureRecognizer(target: view, action: #selector(UIView.endEditing(_:))))
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshDeezer()
    }

    private func refreshDeezer() {
        if DeezerProvider.shared.isLinked {
            let name = AccountSync.shared.accountName(.deezer)
            deezerStatus.text = name.map { Lf("Đã liên kết: %@", $0) } ?? L("Đã liên kết")
            deezerButton.setTitle(L("Quản lý tài khoản Deezer"), for: .normal)
        } else {
            deezerStatus.text = L("Chưa liên kết. Phát Deezer cần đăng nhập tài khoản (cookie arl); tài khoản HiFi mới có FLAC lossless.")
            deezerButton.setTitle(L("Liên kết tài khoản Deezer"), for: .normal)
        }
    }

    @objc private func linkDeezer() {
        AccountsSheetViewController.present(from: self)
    }

    private func saveFields() {
        view.endEditing(true)
        TidalProvider.shared.clientId = (tidalId.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        TidalProvider.shared.clientSecret = (tidalSecret.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @objc private func saveTapped() {
        saveFields()
        Toast.show(L("Đã lưu"))
    }

    @objc private func checkTapped() {
        saveFields()
        status.text = L("Đang kiểm tra Tidal…")
        TidalProvider.shared.validate { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .success:
                    self?.status.text = L("Tidal OK — đã lấy được token.")
                case .failure(let error):
                    self?.status.text = Lf("Tidal lỗi: %@", error.localizedDescription)
                }
            }
        }
    }
}
