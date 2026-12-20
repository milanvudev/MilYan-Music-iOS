import UIKit

/// Cấu hình nguồn phát trực tiếp: Deezer (dùng tài khoản đã liên kết) và Tidal (Client ID/Secret riêng).
final class MusicSourcesViewController: UIViewController {
    private let deezerStatus = UILabel()
    private let deezerButton = UIButton(type: .system)
    private let spotifyId = UITextField()
    private let spotifySecret = UITextField()
    private let tidalId = UITextField()
    private let tidalSecret = UITextField()
    private let sourcePicker = M3Segmented(items: MusicSourceKind.allCases.map { $0.title },
                                          selected: MusicSourceKind.allCases.firstIndex(of: AppSettings.searchSource) ?? 0)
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

        spotifyId.placeholder = "Spotify Client ID"
        spotifyId.font = Theme.regular(15)
        spotifyId.textColor = Theme.primaryText
        spotifyId.backgroundColor = Theme.card
        spotifyId.layer.cornerRadius = 10
        spotifyId.autocapitalizationType = .none
        spotifyId.autocorrectionType = .no
        spotifyId.clearButtonMode = .whileEditing
        spotifyId.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 10))
        spotifyId.leftViewMode = .always
        spotifyId.heightAnchor.constraint(equalToConstant: 46).isActive = true
        spotifyId.text = SpotifyProvider.shared.clientId

        for f in [spotifySecret] {
            f.placeholder = "Spotify Client Secret"
            f.font = Theme.regular(15)
            f.textColor = Theme.primaryText
            f.backgroundColor = Theme.card
            f.layer.cornerRadius = 10
            f.autocapitalizationType = .none
            f.autocorrectionType = .no
            f.isSecureTextEntry = true
            f.clearButtonMode = .whileEditing
            f.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 10))
            f.leftViewMode = .always
            f.heightAnchor.constraint(equalToConstant: 46).isActive = true
        }
        spotifySecret.text = SpotifyProvider.shared.clientSecret

        sourcePicker.addTarget(self, action: #selector(sourceChanged(_:)), for: .valueChanged)

        status.numberOfLines = 0
        status.font = Theme.regular(14)
        status.textColor = Theme.secondaryText
        status.text = L("Spotify cần Client ID + Client Secret (tạo miễn phí tại developer.spotify.com/dashboard); nếu tài khoản Spotify của bạn không có Premium, Spotify có thể chặn Web API — khi đó dùng nguồn YouTube Music/Deezer/Tidal. Khi phát, app tự ghép bài Spotify sang audio Deezer (ưu tiên, có thể lossless) rồi YouTube Music. Deezer phát không cần đăng nhập; tài khoản HiFi liên kết thêm cho FLAC lossless. Tidal cần Client ID/Secret tạo miễn phí tại developer.tidal.com.")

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
        note.text = L("Chất lượng MP3/Lossless/Hi-Res chọn ở Cài đặt → Âm thanh. Spotify/YouTube Music audio qua nguồn ghép; Deezer: không đăng nhập cho MP3, tài khoản HiFi cho FLAC lossless; Tidal: tuỳ gói có thể tới Hi-Res 24-bit/192 kHz, mức MP3 dùng AAC nén.")

        let sourceTitle = UILabel()
        sourceTitle.text = L("Nguồn tìm kiếm")
        sourceTitle.font = Theme.heavy(17)
        sourceTitle.textColor = Theme.primaryText
        let spotifyTitle = UILabel()
        spotifyTitle.text = "Spotify"
        spotifyTitle.font = Theme.heavy(17)
        spotifyTitle.textColor = Theme.primaryText
        let tidalTitle = UILabel()
        tidalTitle.text = "Tidal"
        tidalTitle.font = Theme.heavy(17)
        tidalTitle.textColor = Theme.primaryText
        let deezerTitle = UILabel()
        deezerTitle.text = "Deezer"
        deezerTitle.font = Theme.heavy(17)
        deezerTitle.textColor = Theme.primaryText

        let stack = UIStackView(arrangedSubviews: [sourceTitle, sourcePicker,
                                                   spotifyTitle, spotifyId, spotifySecret,
                                                   deezerTitle, deezerStatus, deezerButton,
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

    @objc private func sourceChanged(_ sender: M3Segmented) {
        let kinds = MusicSourceKind.allCases
        guard sender.selectedSegmentIndex >= 0, sender.selectedSegmentIndex < kinds.count else { return }
        AppSettings.searchSource = kinds[sender.selectedSegmentIndex]
    }

    private func saveFields() {
        view.endEditing(true)
        TidalProvider.shared.clientId = (tidalId.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        TidalProvider.shared.clientSecret = (tidalSecret.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        SpotifyProvider.shared.clientId = (spotifyId.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        SpotifyProvider.shared.clientSecret = (spotifySecret.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @objc private func saveTapped() {
        saveFields()
        Toast.show(L("Đã lưu"))
    }

    @objc private func checkTapped() {
        saveFields()
        status.text = L("Đang kiểm tra Tidal & Spotify…")
        TidalProvider.shared.validate { [weak self] tidalResult in
            SpotifyProvider.shared.validate { spotifyResult in
                DispatchQueue.main.async {
                    var parts: [String] = []
                    switch tidalResult {
                    case .success: parts.append("Tidal OK")
                    case .failure(let e): parts.append("Tidal lỗi: \(e.localizedDescription)")
                    }
                    switch spotifyResult {
                    case .success: parts.append("Spotify OK")
                    case .failure(let e): parts.append("Spotify lỗi: \(e.localizedDescription)")
                    }
                    self?.status.text = parts.joined(separator: "\n")
                }
            }
        }
    }
}
