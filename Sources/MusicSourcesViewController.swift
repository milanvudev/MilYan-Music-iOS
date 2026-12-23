import UIKit

/// Cấu hình nguồn phát trực tiếp: Deezer (dùng tài khoản đã liên kết) và Tidal (Client ID/Secret riêng).
final class MusicSourcesViewController: UIViewController {
    private let deezerStatus = UILabel()
    private let deezerButton = UIButton(type: .system)
    private let tidalId = UITextField()
    private let tidalSecret = UITextField()
    private let tidalStatus = UILabel()
    private let tidalSave = UIButton(type: .system)
    private let tidalDelete = UIButton(type: .system)
    private let status = UILabel()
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
        // Secret nhập dạng mật khẩu, có nút mắt để xem lại.
        tidalSecret.isSecureTextEntry = true
        tidalSecret.rightView = UIButton(type: .custom)
        (tidalSecret.rightView as? UIButton)?.setImage(Icons.sfsymbol("eye", size: 17), for: .normal)
        (tidalSecret.rightView as? UIButton)?.tintColor = Theme.secondaryText
        (tidalSecret.rightView as? UIButton)?.addTarget(self, action: #selector(toggleTidalSecret), for: .touchUpInside)
        tidalSecret.rightViewMode = .always
        // Key nhúng sẵn thì không đổ vào ô nhập (tránh lộ secret qua nút con mắt).
        if !TidalProvider.shared.isBundled {
            tidalId.text = TidalProvider.shared.clientId
            tidalSecret.text = TidalProvider.shared.clientSecret
        }
        refreshTidalStatus()

        status.numberOfLines = 0
        status.font = Theme.regular(14)
        status.textColor = Theme.secondaryText
        status.text = L("Tìm kiếm & phát mặc định dùng catalog chính thống (Apple Music, có mã ISRC) → audio tự khớp sang Deezer rồi Tidal. Ở đây chỉ cần nhập credential của từng nguồn: Deezer không cần đăng nhập (liên kết HiFi để mở FLAC lossless); Tidal cần Client ID/Secret tạo miễn phí tại developer.tidal.com.")

        check.titleLabel?.font = Theme.bold(17)
        check.setTitle(L("Lưu & kiểm tra Tidal"), for: .normal)
        check.setTitleColor(Theme.accent, for: .normal)
        check.backgroundColor = Theme.chip
        check.layer.cornerRadius = 12
        check.heightAnchor.constraint(equalToConstant: 48).isActive = true
        check.addTarget(self, action: #selector(checkTapped), for: .touchUpInside)

        // Section Tidal (dự phòng tuỳ chọn): trạng thái + Lưu/Xoá riêng.
        tidalStatus.numberOfLines = 0
        tidalStatus.font = Theme.regular(14)
        tidalStatus.textColor = Theme.secondaryText
        for (b, t, filled) in [(tidalSave, L("Lưu Tidal"), true), (tidalDelete, L("Xoá Tidal"), false)] {
            b.setTitle(t, for: .normal)
            b.titleLabel?.font = Theme.bold(15)
            b.setTitleColor(filled ? .white : Theme.accent, for: .normal)
            b.backgroundColor = filled ? Theme.accent : Theme.chip
            b.layer.cornerRadius = 10
            b.heightAnchor.constraint(equalToConstant: 40).isActive = true
        }
        tidalSave.addTarget(self, action: #selector(saveTidal), for: .touchUpInside)
        tidalDelete.addTarget(self, action: #selector(deleteTidal), for: .touchUpInside)
        let tidalButtons = UIStackView(arrangedSubviews: [tidalSave, tidalDelete])
        tidalButtons.axis = .horizontal
        tidalButtons.spacing = 10
        tidalButtons.distribution = .fillEqually

        note.numberOfLines = 0
        note.font = Theme.regular(13)
        note.textColor = Theme.secondaryText
        note.text = L("Chất lượng MP3/Lossless/Hi-Res chọn ở Cài đặt → Âm thanh. Bài nào Deezer/Tidal không có bản khớp sẽ giữ metadata và hiện nút \"Tìm bản phát dự phòng\" (YouTube, chỉ khi bạn bấm). Deezer: không đăng nhập cho MP3, tài khoản HiFi cho FLAC lossless; Tidal: tuỳ gói có thể tới Hi-Res 24-bit/192 kHz, mức MP3 dùng AAC nén.")

        let tidalTitle = UILabel()
        tidalTitle.text = L("Tidal (Dự phòng tuỳ chọn)")
        tidalTitle.font = Theme.heavy(17)
        tidalTitle.textColor = Theme.primaryText
        let deezerTitle = UILabel()
        deezerTitle.text = "Deezer"
        deezerTitle.font = Theme.heavy(17)
        deezerTitle.textColor = Theme.primaryText

        // Tidal đã nhúng sẵn lúc build → ẩn toàn bộ phần nhập tay / lưu / xoá / kiểm tra.
        if TidalProvider.shared.isBundled {
            [tidalId, tidalSecret, tidalButtons, check, status].forEach { $0.isHidden = true }
        }

        let stack = UIStackView(arrangedSubviews: [deezerTitle, deezerStatus, deezerButton,
                                                   tidalTitle, tidalId, tidalSecret, tidalStatus,
                                                   tidalButtons, check, status, note])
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
        refreshTidalStatus()
    }

    private func refreshDeezer() {
        if DeezerProvider.shared.isLinked {
            let name = AccountSync.shared.accountName(.deezer)
            deezerStatus.text = name.map { Lf("Đã liên kết: %@ (có FLAC lossless nếu gói HiFi)", $0) } ?? L("Đã liên kết (có FLAC lossless nếu gói HiFi)")
            deezerButton.setTitle(L("Quản lý tài khoản Deezer"), for: .normal)
        } else {
            deezerStatus.text = L("Không cần đăng nhập — phát MP3. Liên kết tài khoản HiFi để mở khoá FLAC lossless.")
            deezerButton.setTitle(L("Liên kết tài khoản Deezer (HiFi)"), for: .normal)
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

    @objc private func toggleTidalSecret() {
        tidalSecret.isSecureTextEntry.toggle()
        let name = tidalSecret.isSecureTextEntry ? "eye" : "eye.slash"
        (tidalSecret.rightView as? UIButton)?.setImage(Icons.sfsymbol(name, size: 17), for: .normal)
    }

    /// Trạng thái ngắn: đủ 2 trường → đang bật dự phòng; trống → chỉ dùng Deezer.
    private func refreshTidalStatus() {
        if TidalProvider.shared.isBundled {
            tidalStatus.text = L("Tidal đã được tích hợp sẵn trong ứng dụng")
            tidalStatus.textColor = Theme.accent
            return
        }
        tidalStatus.text = TidalProvider.shared.isConfigured
            ? L("Đang bật dự phòng Tidal")
            : L("Chưa cấu hình (chỉ dùng Deezer)")
        tidalStatus.textColor = TidalProvider.shared.isConfigured ? Theme.accent : Theme.secondaryText
    }

    /// Lưu riêng credential Tidal (trim khoảng trắng/xuống dòng trong setter).
    @objc private func saveTidal() {
        view.endEditing(true)
        TidalProvider.shared.clientId = tidalId.text ?? ""
        TidalProvider.shared.clientSecret = tidalSecret.text ?? ""
        tidalId.text = TidalProvider.shared.clientId
        tidalSecret.text = TidalProvider.shared.clientSecret
        refreshTidalStatus()
        Toast.show(L("Đã lưu"))
    }

    /// Xoá credential người dùng nhập — quay về giá trị inject lúc build (nếu có).
    @objc private func deleteTidal() {
        TidalProvider.shared.clearCredentials()
        tidalId.text = ""
        tidalSecret.text = ""
        refreshTidalStatus()
        Toast.show(L("Đã xoá credential Tidal"))
    }

    @objc private func checkTapped() {
        saveFields()
        status.text = L("Đang kiểm tra Tidal…")
        TidalProvider.shared.validate { [weak self] tidalResult in
            DispatchQueue.main.async {
                switch tidalResult {
                case .success: self?.status.text = "Tidal OK"
                case .failure(let e): self?.status.text = Lf("Tidal lỗi: %@", e.localizedDescription)
                }
            }
        }
    }
}
