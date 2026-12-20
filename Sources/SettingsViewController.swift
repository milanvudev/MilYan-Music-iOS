import UIKit

/// Ô cài đặt kiểu iOS Settings: icon SF Symbol màu đầu hàng + tiêu đề + giá trị + phụ kiện.
private final class SettingsCell: UITableViewCell {
    static let reuseId = "SettingsCell"

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: .value1, reuseIdentifier: reuseIdentifier)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// Tab "Cài đặt": giao diện, âm thanh, dữ liệu, thông tin bản dựng, giới thiệu.
final class SettingsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate, UIDocumentPickerDelegate {
    private enum Row {
        case theme
        case uiStyle
        case quality
        case musicSources
        case musicAccount(MusicAccountService)
        case equalizer
        case musicHaptics
        case translateLang
        case crossfade
        case hidePast
        case lyricGlow
        case lyricOffset
        case landscapeStyle
        case language
        case videoBackdrop
        case glassFX
        case dynamicAccent
        case accentColor
        case downloadsInfo
        case clearDownloads
        case clearHistory
        case autoBackupFiles
        case backup
        case restore
        case lastfm
        case accounts
        case googleAccount
        case ytMusic
        case verifyYouTube
        case advanced
        case importList
        case recap
        case credits
        case version
        case info(String, String)
        case link(String, String, String)
    }

    private struct Section {
        let title: String?
        let footer: String?
        let rows: [Row]
    }

    private let tableView = UITableView(frame: .zero, style: .grouped)
    private var sections: [Section] = []
    /// Thẻ hồ sơ đầu trang cài đặt: avatar + tên, chạm mở màn Hồ sơ.
    private let profileHeader = UIView()
    private let profileAvatar = UIImageView()
    private let profileName = UILabel()
    private let profileChevron = UIImageView()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = L("Cài đặt")
        navigationItem.largeTitleDisplayMode = .automatic
        view.backgroundColor = Theme.groupedBackground

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = Theme.groupedBackground
        tableView.separatorStyle = .singleLine
        tableView.register(SettingsCell.self, forCellReuseIdentifier: SettingsCell.reuseId)
        tableView.dataSource = self
        tableView.delegate = self
        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged),
                                               name: .libraryChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged),
                                               name: .musicHapticsChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged),
                                               name: EQManager.changed, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged),
                                               name: GlassSettings.changed, object: nil)
        buildProfileHeader()
        rebuild()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshProfileHeader()
        rebuild()
        tableView.reloadData()
    }

    /// Thẻ hồ sơ kiểu SimpMusic: avatar tròn + tên hiển thị + chevron, chạm vào Hồ sơ.
    private func buildProfileHeader() {
        profileHeader.backgroundColor = .clear
        let card = UIView()
        card.backgroundColor = Theme.card
        card.layer.cornerRadius = 16
        if #available(iOS 13.0, *) { card.layer.cornerCurve = .continuous }
        card.translatesAutoresizingMaskIntoConstraints = false
        let tap = UITapGestureRecognizer(target: self, action: #selector(profileTapped))
        card.addGestureRecognizer(tap)
        profileHeader.addSubview(card)

        profileAvatar.contentMode = .scaleAspectFill
        profileAvatar.clipsToBounds = true
        profileAvatar.layer.cornerRadius = 24
        profileAvatar.backgroundColor = Theme.chip
        profileAvatar.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(profileAvatar)

        profileName.font = Theme.bold(17)
        profileName.textColor = Theme.primaryText
        profileName.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(profileName)

        let sub = UILabel()
        sub.text = L("Hồ sơ của bạn")
        sub.font = Theme.regular(13)
        sub.textColor = Theme.secondaryText
        sub.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(sub)

        profileChevron.image = Icons.sfsymbol("chevron.right", size: 13)?.withRenderingMode(.alwaysTemplate)
        profileChevron.tintColor = Theme.secondaryText
        profileChevron.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(profileChevron)

        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: profileHeader.topAnchor, constant: 4),
            card.bottomAnchor.constraint(equalTo: profileHeader.bottomAnchor, constant: -10),
            card.leadingAnchor.constraint(equalTo: profileHeader.leadingAnchor, constant: 16),
            card.trailingAnchor.constraint(equalTo: profileHeader.trailingAnchor, constant: -16),
            profileAvatar.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            profileAvatar.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            profileAvatar.widthAnchor.constraint(equalToConstant: 48),
            profileAvatar.heightAnchor.constraint(equalToConstant: 48),
            profileName.leadingAnchor.constraint(equalTo: profileAvatar.trailingAnchor, constant: 14),
            profileName.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            profileName.trailingAnchor.constraint(lessThanOrEqualTo: profileChevron.leadingAnchor, constant: -8),
            sub.leadingAnchor.constraint(equalTo: profileName.leadingAnchor),
            sub.topAnchor.constraint(equalTo: profileName.bottomAnchor, constant: 2),
            sub.trailingAnchor.constraint(lessThanOrEqualTo: profileChevron.leadingAnchor, constant: -8),
            profileChevron.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            profileChevron.centerYAnchor.constraint(equalTo: card.centerYAnchor)
        ])
        profileHeader.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: 92)
        tableView.tableHeaderView = profileHeader
        refreshProfileHeader()
    }

    private func refreshProfileHeader() {
        profileName.text = UserProfile.resolvedName
        if let img = UserProfile.avatarImage {
            profileAvatar.image = img
        } else {
            // Chưa đặt ảnh: vẽ chữ cái đầu tên lên nền màu nhấn (kiểu App Store).
            let s: CGFloat = 96
            profileAvatar.image = UIGraphicsImageRenderer(size: CGSize(width: s, height: s)).image { ctx in
                Theme.accent.setFill()
                ctx.fill(CGRect(x: 0, y: 0, width: s, height: s))
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: Theme.bold(44), .foregroundColor: UIColor.white]
                let str = UserProfile.letter as NSString
                let sz = str.size(withAttributes: attrs)
                str.draw(at: CGPoint(x: (s - sz.width) / 2, y: (s - sz.height) / 2), withAttributes: attrs)
            }
        }
    }

    @objc private func profileTapped() {
        Haptics.tap()
        navigationController?.pushViewController(ProfileViewController(), animated: true)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Header hồ sơ dựng lúc viewDidLoad có thể rộng 0 — chỉnh lại theo bounds thật.
        if profileHeader.frame.width != view.bounds.width {
            profileHeader.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: 92)
            tableView.tableHeaderView = profileHeader
        }
    }

    @objc private func settingsChanged() {
        rebuild()
        tableView.reloadData()
    }

    private func rebuild() {
        let installKind = AppInfo.isJailbreakInstall ? "Jailbreak (.deb)" : "Sideload (.ipa)"
        let builtChannel = AppInfo.builtChannel == "dev" ? L("Nhà phát triển") : L("Ổn định")
        let accountSections: [Section] = [Section(title: L("Tài khoản"), footer: L("Tài khoản MilYan đăng nhập qua Supabase."), rows: [.googleAccount, .ytMusic, .verifyYouTube])]
        // Nhóm theo kiểu SimpMusic: tài khoản → phát lại → lời → giao diện → dữ liệu → tích hợp.
        let musicRows: [Row] = MusicAccountService.allCases.map { .musicAccount($0) }
        sections = accountSections + [
            Section(title: L("Phát lại"), footer: nil, rows:
                    [.quality, .musicSources] + musicRows + [.crossfade, .equalizer, .musicHaptics]),
            Section(title: L("Lời bài hát"), footer: nil, rows:
                    [.translateLang, .hidePast, .lyricGlow, .lyricOffset, .landscapeStyle]),
            Section(title: L("Giao diện"), footer: L("\"Tự động\" theo chế độ sáng/tối của hệ thống (iOS 13 trở lên). Trên iOS 12 chế độ tự động dùng giao diện tối."),
                    rows: [.theme, .uiStyle, .dynamicAccent, .accentColor, .language, .videoBackdrop, .glassFX]),
            Section(title: L("Dữ liệu"), footer: nil, rows:
                    [.downloadsInfo, .clearDownloads, .clearHistory, .autoBackupFiles, .backup, .restore, .importList]),
            Section(title: L("Liên kết & tích hợp"), footer: nil, rows:
                    [.accounts, .lastfm, .advanced, .recap]),
            Section(title: L("Thông tin bản dựng"), footer: nil, rows: [
                .version,
                .info(L("Kênh của bản dựng"), builtChannel),
                .info("Commit", AppInfo.commit.isEmpty ? "—" : AppInfo.commit),
                .info(L("Cách cài"), installKind),
                .info("iOS", AppInfo.osVersion)
            ]),
            Section(title: L("Giới thiệu"), footer: nil, rows: [
                .credits
            ])
        ]
    }

    // MARK: - Bảng

    func numberOfSections(in tableView: UITableView) -> Int {
        return sections.count
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return sections[section].rows.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return sections[section].title
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        return sections[section].footer
    }

    func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        guard let header = view as? UITableViewHeaderFooterView else { return }
        header.textLabel?.font = Theme.semibold(13)
        header.textLabel?.textColor = Theme.secondaryText
    }

    func tableView(_ tableView: UITableView, willDisplayFooterView view: UIView, forSection section: Int) {
        guard let footer = view as? UITableViewHeaderFooterView else { return }
        footer.textLabel?.font = Theme.regular(13)
        footer.textLabel?.textColor = Theme.secondaryText
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let row = sections[indexPath.section].rows[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: SettingsCell.reuseId, for: indexPath)
        // Cell được tái dùng: reset phụ kiện trước khi gán theo hàng.
        cell.accessoryType = .none
        cell.accessoryView = nil
        cell.selectionStyle = .default
        cell.textLabel?.textColor = Theme.primaryText
        // Icon SF Symbol màu đầu hàng kiểu iOS Settings (hàng thông tin không icon).
        if let icon = SettingsViewController.rowIcon(row) {
            cell.imageView?.image = Icons.sfsymbol(icon.name, size: 22)?.withRenderingMode(.alwaysTemplate)
            cell.imageView?.tintColor = icon.color
        } else {
            cell.imageView?.image = nil
        }
        cell.textLabel?.font = Theme.regular(17)
        cell.detailTextLabel?.font = Theme.regular(15)
        switch row {
        case .theme:
            cell.textLabel?.text = L("Chế độ")
            // Thêm UISegmentedControl để chọn chế độ
            let control = UISegmentedControl(items: [ThemeMode.system.title, ThemeMode.light.title, ThemeMode.dark.title])
            control.selectedSegmentIndex = Theme.mode.rawValue
            control.addTarget(self, action: #selector(themeChanged(_:)), for: .valueChanged)
            cell.accessoryView = control
            cell.selectionStyle = .none

        case .uiStyle:
            cell.textLabel?.text = L("Kiểu giao diện")
            // Thêm UISegmentedControl để chọn kiểu giao diện
            let control = UISegmentedControl(items: [L("MilYan"), L("Apple Music")])
            control.selectedSegmentIndex = UIStyle.appleMusic ? 1 : 0
            control.addTarget(self, action: #selector(uiStyleChanged(_:)), for: .valueChanged)
            cell.accessoryView = control
            cell.selectionStyle = .none

        case .quality:
            cell.textLabel?.text = L("Chất lượng")
            cell.detailTextLabel?.text = AppSettings.audioQuality.title
            cell.accessoryType = .disclosureIndicator

        case .musicSources:
            cell.textLabel?.text = L("Nguồn nhạc")
            cell.detailTextLabel?.text = musicSourcesSummary()
            cell.accessoryType = .disclosureIndicator

        case .musicAccount(let service):
            cell.textLabel?.text = service.title
            cell.detailTextLabel?.text = MusicAccountManager.shared.isLinked(service) ? L("Đã liên kết") : L("Chưa liên kết")
            cell.accessoryType = .disclosureIndicator

        case .musicHaptics:
            cell.textLabel?.text = L("Cảm ứng nhạc")
            if !MusicHapticsSettings.supported {
                cell.detailTextLabel?.text = L("Không hỗ trợ")
            } else {
                cell.detailTextLabel?.text = MusicHapticsSettings.enabled ? L("Bật") : L("Tắt")
            }
            cell.accessoryType = .disclosureIndicator

        case .equalizer:
            cell.textLabel?.text = L("Bộ chỉnh âm (EQ)")
            cell.detailTextLabel?.text = EQManager.enabled ? EQManager.activePresetName : L("Tắt")
            cell.accessoryType = .disclosureIndicator

        case .language:
            cell.textLabel?.text = L("Ngôn ngữ")
            cell.detailTextLabel?.text = Lang.setting.title
            cell.accessoryType = .disclosureIndicator

        case .crossfade:
            cell.textLabel?.text = L("Chuyển bài mượt")
            cell.detailTextLabel?.text = SettingsViewController.crossfadeTitle(CrossfadeSettings.effectiveSeconds)
            cell.accessoryType = .disclosureIndicator

        case .hidePast:
            cell.textLabel?.text = L("Ẩn lời đã hát")
            cell.detailTextLabel?.text = SettingsViewController.hidePastTitle(AppSettings.hidePastLyrics)
            cell.accessoryType = .disclosureIndicator

        case .lyricGlow:
            cell.textLabel?.text = L("Màu phát sáng lời bài hát")
            cell.detailTextLabel?.text = LyricGlow.title
            cell.accessoryType = .disclosureIndicator

        case .lyricOffset:
            cell.textLabel?.text = L("Chỉnh thời gian lời")
            let offset = AppSettings.lyricOffset
            cell.detailTextLabel?.text = offset == 0 ? L("Mặc định") : String(format: "%.1f giây", offset)
            cell.accessoryType = .disclosureIndicator

        case .landscapeStyle:
            cell.textLabel?.text = L("Kiểu lời khi xoay ngang")
            cell.detailTextLabel?.text = [L("Cổ điển"), L("Wave")][min(1, max(0, AppSettings.landscapeLyricStyle))]
            cell.accessoryType = .disclosureIndicator

        case .translateLang:
            cell.textLabel?.text = L("Dịch lời sang")
            cell.detailTextLabel?.text = TranslateSettings.targetName
            cell.accessoryType = .disclosureIndicator

        case .downloadsInfo:
            cell.textLabel?.text = L("Bài đã tải xuống")
            let size = ByteCountFormatter.string(fromByteCount: Library.shared.totalDownloadBytes(), countStyle: .file)
            cell.detailTextLabel?.text = Lf("%@ bài · %@", Library.shared.downloads.count, size)
            cell.selectionStyle = .none

        case .clearDownloads:
            cell.textLabel?.text = L("Xoá tất cả bài đã tải")
            cell.textLabel?.textColor = .systemRed

        case .clearHistory:
            cell.textLabel?.text = L("Xoá lịch sử nghe")
            cell.textLabel?.textColor = .systemRed

        case .autoBackupFiles:
            cell.textLabel?.text = L("Sao lưu tự động lên Tệp")
            cell.detailTextLabel?.text = AutoBackup.isEnabled ? L("Đang bật — còn sau khi cài lại") : L("Giữ dữ liệu khi xoá app")
            let toggle = UISwitch()
            toggle.isOn = AutoBackup.isEnabled
            toggle.addTarget(self, action: #selector(autoBackupChanged(_:)), for: .valueChanged)
            cell.accessoryView = toggle
            cell.selectionStyle = .none

        case .backup:
            cell.textLabel?.text = L("Sao lưu dữ liệu ngay…")
            cell.textLabel?.textColor = Theme.accent

        case .restore:
            cell.textLabel?.text = L("Khôi phục từ tệp sao lưu…")
            cell.textLabel?.textColor = Theme.accent

        case .accounts, .googleAccount, .ytMusic, .verifyYouTube, .recap, .importList, .lastfm, .advanced:
            switch row {
            case .accounts:
                cell.textLabel?.text = L("Tài khoản nhạc (đồng bộ playlist)")
                let n = AccountSync.shared.linkedServices.count
                cell.detailTextLabel?.text = n == 0 ? L("Chưa liên kết") : Lf("%@ tài khoản", n)
            case .googleAccount:
                cell.textLabel?.text = L("Tài khoản MilYan")
                if let email = SupabaseAuth.shared.currentEmail, !email.isEmpty {
                    cell.detailTextLabel?.text = email
                } else {
                    cell.detailTextLabel?.text = SupabaseAuth.shared.isSignedIn ? L("Đã đăng nhập") : L("Chưa đăng nhập")
                }
            case .ytMusic:
                cell.textLabel?.text = "YouTube Music"
                cell.detailTextLabel?.text = AccountSync.shared.isLinked(.youtubeMusic) ? L("Đã liên kết") : L("Chưa liên kết")
            case .verifyYouTube:
                cell.textLabel?.text = L("Xác minh YouTube")
                cell.detailTextLabel?.text = L("Mở YouTube để giải xác minh")
            case .advanced: cell.textLabel?.text = L("Nguồn nâng cao (Canvas, Spicy Lyrics)")
            case .recap: cell.textLabel?.text = "Recap"
            case .importList: cell.textLabel?.text = L("Nhập playlist từ link")
            default:
                cell.textLabel?.text = "Last.fm"
                cell.detailTextLabel?.text = LastFM.shared.isLoggedIn ? LastFM.shared.username : L("Chưa đăng nhập")
            }
            cell.accessoryType = .disclosureIndicator

        case .credits:
            cell.textLabel?.text = L("Credit và giấy phép")
            cell.detailTextLabel?.text = "Mochy Music"
            cell.accessoryType = .disclosureIndicator

        case .version:
            cell.textLabel?.text = L("Phiên bản hiện tại")
            cell.detailTextLabel?.text = "\(AppInfo.version) (build \(AppInfo.build))"
            cell.selectionStyle = .none

        case .accentColor:
            cell.textLabel?.text = L("Màu nhấn")
            cell.detailTextLabel?.text = currentAccentName()
            cell.accessoryType = .disclosureIndicator

        case .dynamicAccent:
            cell.textLabel?.text = L("Màu nhấn theo bài hát")
            let toggle = UISwitch()
            toggle.isOn = AppSettings.dynamicAccent
            toggle.addTarget(self, action: #selector(dynamicAccentChanged(_:)), for: .valueChanged)
            cell.accessoryView = toggle
            cell.selectionStyle = .none

        case .videoBackdrop:
            cell.textLabel?.text = L("Video làm nền khi phát (nếu có)")
            let toggle = UISwitch()
            toggle.isOn = AppSettings.videoBackdrop
            toggle.addTarget(self, action: #selector(videoBackdropChanged(_:)), for: .valueChanged)
            cell.accessoryView = toggle
            cell.selectionStyle = .none

        case .glassFX:
            cell.textLabel?.text = L("Hiệu ứng kính")
            cell.detailTextLabel?.text = GlassSettings.enabled
                ? Lf("Bật · %@%%", Int(round(GlassSettings.intensity * 100))) : L("Tắt")
            cell.accessoryType = .disclosureIndicator

        case .info(let title, let value):
            cell.textLabel?.text = title
            cell.detailTextLabel?.text = value
            cell.selectionStyle = .none

        case .link(let title, let value, _):
            cell.textLabel?.text = title
            cell.detailTextLabel?.text = value
            cell.accessoryType = .disclosureIndicator
        }
        cell.detailTextLabel?.font = Theme.regular(15)
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let row = sections[indexPath.section].rows[indexPath.row]
        switch row {
        case .quality:
            chooseQuality()
        case .musicSources:
            navigationController?.pushViewController(MusicSourcesViewController(), animated: true)
        case .musicAccount(let service):
            linkMusicAccount(service)
        case .accounts:
            AccountsSheetViewController.present(from: self)
        case .googleAccount:
            let vc = SupabaseLoginViewController()
            vc.modalPresentationStyle = .fullScreen
            present(vc, animated: true)
        case .ytMusic:
            navigationController?.pushViewController(YouTubeMusicSettingsViewController(), animated: true)
        case .verifyYouTube:
            // Mở YouTube trên Safari — giải captcha/đăng nhập tại đó (gắn với IP),
            // xong quay lại app là request hết bị nghi robot.
            let videoId = PlayerEngine.shared.currentSong?.videoId ?? ""
            let url = URL(string: videoId.isEmpty
                ? "https://music.youtube.com"
                : "https://music.youtube.com/watch?v=\(videoId)")!
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        case .equalizer:
            navigationController?.pushViewController(EqualizerViewController(), animated: true)
        case .musicHaptics:
            chooseMusicHaptics()
        case .translateLang:
            chooseTranslateLanguage()
        case .theme, .uiStyle, .dynamicAccent, .videoBackdrop:
            break   // hàng có control (switch/segmented), không mở gì khi chạm
        case .crossfade:
            chooseCrossfade()
        case .hidePast:
            chooseHidePast()
        case .lyricGlow:
            chooseLyricGlow()
        case .lyricOffset:
            chooseLyricOffset()
        case .landscapeStyle:
            chooseLandscapeStyle()
        case .accentColor:
            chooseAccent()
        case .glassFX:
            GlassSettingsViewController.present(from: self)
        case .language:
            chooseLanguage()
        case .recap:
            navigationController?.pushViewController(RecapViewController(), animated: true)
        case .importList:
            navigationController?.pushViewController(ImportViewController(), animated: true)
        case .advanced:
            navigationController?.pushViewController(SourcesViewController(), animated: true)
        case .lastfm:
            navigationController?.pushViewController(LastFMViewController(), animated: true)
        case .credits:
            navigationController?.pushViewController(CreditsViewController(), animated: true)
        case .clearDownloads:
            confirm(L("Xoá tất cả bài đã tải xuống?"), button: L("Xoá")) { Library.shared.removeAllDownloads() }
        case .clearHistory:
            confirm(L("Xoá toàn bộ lịch sử nghe?"), button: L("Xoá")) { Library.shared.clearHistory() }
        case .backup:
            backupNow()
        case .restore:
            pickBackup()
        case .link(_, _, let urlString):
            open(urlString)
        default:
            break
        }
    }


    // MARK: - Hành động

    @objc private func themeChanged(_ sender: UISegmentedControl) {
        guard let mode = ThemeMode(rawValue: sender.selectedSegmentIndex) else { return }
        Theme.mode = mode
        NotificationCenter.default.post(name: .themeChanged, object: nil)
    }

    @objc private func uiStyleChanged(_ sender: UISegmentedControl) {
        // Chỉ còn 2 kiểu: Mochy (gốc) và Apple Music — Material 3 đã gỡ khỏi giao diện.
        UIStyle.material = false
        UIStyle.appleMusic = sender.selectedSegmentIndex == 1
        NotificationCenter.default.post(name: .themeChanged, object: nil)
    }

    private func chooseLanguage() {
        let sheet = UIAlertController(title: L("Ngôn ngữ"), message: L("Áp dụng đầy đủ sau khi mở lại app."), preferredStyle: .actionSheet)
        for lang in [AppLanguage.auto, .vietnamese, .english, .chinese] {
            let title = (lang == Lang.setting ? "✓ " : "") + lang.title
            sheet.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                Lang.setting = lang
                self?.tableView.reloadData()
            })
        }
        sheet.addAction(UIAlertAction(title: L("Huỷ"), style: .cancel, handler: nil))
        if let pop = sheet.popoverPresentationController { pop.sourceView = view; pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1); pop.permittedArrowDirections = [] }
        present(sheet, animated: true, completion: nil)
    }

    private func chooseLyricOffset() {
        let sheet = UIAlertController(title: L("Chỉnh thời gian lời"), message: L("Dùng khi lời không khớp nhạc (đặc biệt nhạc nước ngoài). Dương = lời chậm hơn, âm = lời nhanh hơn."), preferredStyle: .actionSheet)
        let options: [(Double, String)] = [
            (-2.0, "-2.0s"), (-1.0, "-1.0s"), (-0.5, "-0.5s"), (0, L("Mặc định")),
            (0.5, "+0.5s"), (1.0, "+1.0s"), (2.0, "+2.0s")
        ]
        for (value, title) in options {
            let mark = AppSettings.lyricOffset == value ? "✓ " : ""
            sheet.addAction(UIAlertAction(title: mark + title, style: .default) { [weak self] _ in
                AppSettings.lyricOffset = value
                self?.tableView.reloadData()
            })
        }
        sheet.addAction(UIAlertAction(title: L("Huỷ"), style: .cancel, handler: nil))
        if let pop = sheet.popoverPresentationController { pop.sourceView = view; pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1); pop.permittedArrowDirections = [] }
        present(sheet, animated: true, completion: nil)
    }

    static func crossfadeTitle(_ seconds: Int) -> String {
        if seconds < 0 { return L("Tắt") }
        if seconds == 0 { return L("Liền mạch") }
        return Lf("Hoà âm %@ giây", seconds)
    }

    static func hidePastTitle(_ v: Int) -> String {
        switch v {
        case 1: return L("Luôn ẩn")
        case 2: return L("Luôn hiện")
        default: return L("Tự động (xoay ngang)")
        }
    }

    private func chooseHidePast() {
        let sheet = UIAlertController(title: L("Ẩn lời đã hát"), message: L("Các dòng lời đã trôi qua sẽ biến mất, chỉ còn dòng đang hát và các dòng sắp tới."), preferredStyle: .actionSheet)
        for value in [0, 1, 2] {
            let title = (value == AppSettings.hidePastLyrics ? "✓ " : "") + SettingsViewController.hidePastTitle(value)
            sheet.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                AppSettings.hidePastLyrics = value
                self?.tableView.reloadData()
            })
        }
        sheet.addAction(UIAlertAction(title: L("Huỷ"), style: .cancel, handler: nil))
        if let pop = sheet.popoverPresentationController { pop.sourceView = view; pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1); pop.permittedArrowDirections = [] }
        present(sheet, animated: true, completion: nil)
    }

    /// Chọn kiểu giao diện lời khi xoay ngang: cổ điển hoặc Wave.
    private func chooseLandscapeStyle() {
        let sheet = UIAlertController(title: L("Kiểu lời khi xoay ngang"),
                                      message: L("Wave: nền gradient + gợn sóng, câu hát serif hiện dần, chạm để tua tới câu đó."),
                                      preferredStyle: .actionSheet)
        for (value, title) in [(0, L("Cổ điển")), (1, L("Wave"))] {
            let mark = AppSettings.landscapeLyricStyle == value ? "✓ " : ""
            sheet.addAction(UIAlertAction(title: mark + title, style: .default) { [weak self] _ in
                AppSettings.landscapeLyricStyle = value
                self?.tableView.reloadData()
            })
        }
        sheet.addAction(UIAlertAction(title: L("Huỷ"), style: .cancel, handler: nil))
        if let pop = sheet.popoverPresentationController { pop.sourceView = view; pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1); pop.permittedArrowDirections = [] }
        present(sheet, animated: true, completion: nil)
    }

    /// Chọn màu vầng sáng của lời bài hát (và dòng đang hát, kể cả bản dịch).
    private func chooseLyricGlow() {
        let sheet = UIAlertController(title: L("Màu phát sáng lời bài hát"),
                                      message: L("Áp dụng cho từ đang hát, vầng sáng và bản dịch."),
                                      preferredStyle: .actionSheet)
        for (i, option) in LyricGlow.options.enumerated() {
            let title = (i == LyricGlow.index ? "✓ " : "") + option.0
            sheet.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                LyricGlow.index = i
                NotificationCenter.default.post(name: .lyricGlowChanged, object: nil)
                self?.tableView.reloadData()
            })
        }
        sheet.addAction(UIAlertAction(title: L("Huỷ"), style: .cancel, handler: nil))
        if let pop = sheet.popoverPresentationController { pop.sourceView = view; pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1); pop.permittedArrowDirections = [] }
        present(sheet, animated: true, completion: nil)
    }

    /// Icon + màu cho từng hàng cài đặt (kiểu iOS Settings). Hàng thông tin trả nil.
    private static func rowIcon(_ row: Row) -> (name: String, color: UIColor)? {
        switch row {
        case .theme: return ("circle.lefthalf.filled", .systemBlue)
        case .uiStyle: return ("app", .systemTeal)
        case .quality: return ("waveform", .systemBlue)
        case .musicSources: return ("music.note.list", .systemRed)
        case .musicAccount: return ("person.2", .systemGreen)
        case .equalizer: return ("slider.horizontal.3", .systemBlue)
        case .musicHaptics: return ("dot.radiowaves.left.and.right", .systemOrange)
        case .translateLang: return ("text.bubble", .systemTeal)
        case .crossfade: return ("arrow.left.arrow.right", .systemOrange)
        case .hidePast: return ("eye.slash", .systemGray)
        case .lyricGlow: return ("textformat", .systemPink)
        case .lyricOffset: return ("timelapse", .systemPurple)
        case .landscapeStyle: return ("water.waves", .systemBlue)
        case .language: return ("globe", .systemBlue)
        case .videoBackdrop: return ("film", .systemPurple)
        case .glassFX: return ("drop", .systemTeal)
        case .dynamicAccent: return ("circle.dotted", .systemPink)
        case .accentColor: return ("circle.fill", .systemRed)
        case .downloadsInfo: return ("square.and.arrow.down", .systemBlue)
        case .clearDownloads: return ("trash", .systemRed)
        case .clearHistory: return ("clock", .systemOrange)
        case .backup: return ("square.and.arrow.up", .systemGreen)
        case .autoBackupFiles: return ("externaldrive", .systemTeal)
        case .restore: return ("tray.and.arrow.down", .systemGreen)
        case .lastfm: return ("chart.bar", .systemRed)
        case .accounts: return ("person.2", .systemTeal)
        case .googleAccount: return ("person.crop.circle.badge.checkmark", .systemBlue)
        case .ytMusic: return ("music.note", .systemRed)
        case .verifyYouTube: return ("checkmark.shield", .systemGreen)
        case .advanced: return ("hammer", .systemOrange)
        case .importList: return ("link", .systemBlue)
        case .recap: return ("calendar", .systemRed)
        case .credits: return ("info.circle", .systemGray)
        case .version: return ("tag", .systemGray)
        case .info, .link: return nil
        }
    }

    private func currentAccentName() -> String {
        let hex = AppSettings.customAccentHex
        if let i = Theme.accentPalette.firstIndex(where: { $0.hex == hex }) {
            return L(Theme.accentPalette[i].name)
        }
        return L("Mặc định")
    }

    private func chooseAccent() {
        let sheet = UIAlertController(title: L("Màu nhấn"),
                                      message: L("Màu nhấn cố định của app. Nếu bật \"Màu nhấn theo bài hát\" thì màu lấy từ ảnh bìa vẫn được ưu tiên."),
                                      preferredStyle: .actionSheet)
        let hex = AppSettings.customAccentHex
        for (index, item) in Theme.accentPalette.enumerated() {
            let stored = index == 0 ? "" : item.hex
            let title = (stored == hex ? "✓ " : "") + L(item.name)
            sheet.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                AppSettings.customAccentHex = stored
                NotificationCenter.default.post(name: .accentChanged, object: nil)
                self?.tableView.reloadData()
            })
        }
        sheet.addAction(UIAlertAction(title: L("Huỷ"), style: .cancel, handler: nil))
        if let pop = sheet.popoverPresentationController { pop.sourceView = view; pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1); pop.permittedArrowDirections = [] }
        present(sheet, animated: true, completion: nil)
    }

    /// Chọn kiểu chuyển bài: Tắt / Liền mạch (gapless) / hoà âm chồng tiếng N giây.
    private var crossfadePanel: CrossfadePanel?

    private func chooseCrossfade() {
        guard crossfadePanel == nil else { return }
        let panel = CrossfadePanel(mode: CrossfadeSettings.effectiveSeconds, automix: AutomixSettings.enabled)
        panel.onChange = { [weak self] seconds, automix in
            CrossfadeSettings.enabled = seconds >= 0
            CrossfadeSettings.seconds = max(0, seconds)
            AutomixSettings.enabled = automix
            self?.tableView.reloadData()
        }
        panel.onClose = { [weak self] in self?.hideCrossfadePanel() }
        panel.translatesAutoresizingMaskIntoConstraints = false
        panel.alpha = 0
        view.addSubview(panel)
        NSLayoutConstraint.activate([
            panel.topAnchor.constraint(equalTo: view.topAnchor),
            panel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            panel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            panel.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        crossfadePanel = panel
        UIView.animate(withDuration: 0.25) { panel.alpha = 1 }
    }

    private func hideCrossfadePanel() {
        guard let panel = crossfadePanel else { return }
        crossfadePanel = nil
        UIView.animate(withDuration: 0.2, animations: { panel.alpha = 0 }) { _ in panel.removeFromSuperview() }
    }

    private func chooseTranslateLanguage() {
        let sheet = UIAlertController(title: L("Dịch lời sang"), message: L("Nút dịch nằm cạnh tên bài trong màn hình lời."), preferredStyle: .actionSheet)
        for lang in TranslateSettings.languages {
            let title = (lang.code == TranslateSettings.target ? "✓ " : "") + lang.name
            sheet.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                TranslateSettings.target = lang.code
                self?.tableView.reloadData()
            })
        }
        sheet.addAction(UIAlertAction(title: L("Huỷ"), style: .cancel, handler: nil))
        if let pop = sheet.popoverPresentationController { pop.sourceView = view; pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1); pop.permittedArrowDirections = [] }
        present(sheet, animated: true, completion: nil)
    }

    private func chooseQuality() {
        let sheet = UIAlertController(title: L("Chất lượng"), message: L("Áp dụng cho nguồn phát trực tiếp; YouTube Music chỉ có âm thanh nén."), preferredStyle: .actionSheet)
        for quality in [AudioQuality.best, .mp3, .lossless, .hiRes, .saver] {
            let title = (quality == AppSettings.audioQuality ? "✓ " : "") + quality.title
            sheet.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                AppSettings.audioQuality = quality
                self?.tableView.reloadData()
            })
        }
        sheet.addAction(UIAlertAction(title: L("Huỷ"), style: .cancel, handler: nil))
        if let pop = sheet.popoverPresentationController { pop.sourceView = view; pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1); pop.permittedArrowDirections = [] }
        present(sheet, animated: true, completion: nil)
    }

    /// Liên kết tài khoản nghe nhạc (Spotify, Apple Music, Tidal, Deezer).
    private func linkMusicAccount(_ service: MusicAccountService) {
        if MusicAccountManager.shared.isLinked(service) {
            // Đã liên kết: hỏi có muốn huỷ liên kết không
            let alert = UIAlertController(title: service.title, message: L("Đã liên kết tài khoản. Bạn có muốn huỷ liên kết?"), preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: L("Huỷ liên kết"), style: .destructive) { [weak self] _ in
                MusicAccountManager.shared.unlink(service)
                self?.tableView.reloadData()
            })
            alert.addAction(UIAlertAction(title: L("Đóng"), style: .cancel))
            present(alert, animated: true)
        } else {
            // Chưa liên kết: mở web player để đăng nhập
            MusicAccountManager.shared.linkAccount(service, from: self) { [weak self] result in
                switch result {
                case .success(let user):
                    Toast.show(Lf("Đã liên kết %@ thành công", service.title))
                    self?.tableView.reloadData()
                case .failure(let error):
                    Toast.show(error.localizedDescription)
                }
            }
        }
    }

    /// Công tắc chung của cảm ứng nhạc (rung theo nhịp bài hát).
    private func chooseMusicHaptics() {
        guard MusicHapticsSettings.supported else {
            showMessage(L("Cảm ứng nhạc"), L("Thiết bị này không hỗ trợ rung theo nhịp (cần iPhone 8 trở lên, iOS 13+)."))
            return
        }
        let sheet = UIAlertController(title: L("Cảm ứng nhạc"),
                                      message: L("Điện thoại sẽ rung nhẹ theo năng lượng và nhịp của bài hát. Có thể bật/tắt riêng cho từng bài trong menu ⋯ ở màn hình đang phát."),
                                      preferredStyle: .actionSheet)
        for (value, name) in [(false, L("Tắt")), (true, L("Bật"))] {
            let title = (value == MusicHapticsSettings.enabled ? "✓ " : "") + name
            sheet.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                MusicHapticsSettings.enabled = value
                MusicHapticsSettings.refresh()
                self?.tableView.reloadData()
            })
        }
        sheet.addAction(UIAlertAction(title: L("Huỷ"), style: .cancel, handler: nil))
        if let pop = sheet.popoverPresentationController { pop.sourceView = view; pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1); pop.permittedArrowDirections = [] }
        present(sheet, animated: true, completion: nil)
    }

    private func musicSourcesSummary() -> String {
        var parts: [String] = []
        parts.append(L(AppSettings.searchSource.title))
        parts.append(DeezerProvider.shared.isLinked ? L("Deezer HiFi ✓") : "Deezer")
        parts.append(TidalProvider.shared.isConfigured ? L("Tidal ✓") : L("Tidal chưa cấu hình"))
        return parts.joined(separator: " · ")
    }

    private func confirm(_ message: String, button: String, _ action: @escaping () -> Void) {
        let alert = UIAlertController(title: message, message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L("Huỷ"), style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: button, style: .destructive) { _ in action() })
        present(alert, animated: true, completion: nil)
    }

    @objc private func dynamicAccentChanged(_ sender: UISwitch) {
        AppSettings.dynamicAccent = sender.isOn
        NotificationCenter.default.post(name: .accentChanged, object: nil)
    }

    @objc private func videoBackdropChanged(_ sender: UISwitch) {
        AppSettings.videoBackdrop = sender.isOn
    }

    /// Bật/tắt sao lưu tự động lên Tệp. Bật lần đầu mở bộ chọn để user chọn chỗ lưu
    /// (iCloud Drive / On My iPhone); tắt chỉ ngừng ghi, file trong Tệp vẫn còn.
    @objc private func autoBackupChanged(_ sender: UISwitch) {
        if sender.isOn {
            AutoBackup.chooseLocation(from: self) { [weak self] ok in
                if !ok { AutoBackup.disable() }
                self?.tableView.reloadData()
            }
        } else {
            AutoBackup.disable()
        }
    }

    private func open(_ string: String) {
        guard let url = URL(string: string), let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "sileo" else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    private func showMessage(_ title: String, _ message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L("Đóng"), style: .cancel, handler: nil))
        present(alert, animated: true, completion: nil)
    }

    // MARK: - Sao lưu / khôi phục

    private func backupNow() {
        guard let url = BackupManager.backup(name: BackupManager.timestampName()) else {
            showMessage(L("Không sao lưu được"), L("Không ghi được tệp sao lưu."))
            return
        }
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let popover = controller.popoverPresentationController {
            popover.sourceView = view
            popover.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        present(controller, animated: true, completion: nil)
    }

    private func pickBackup() {
        let picker = UIDocumentPickerViewController(documentTypes: ["public.json", "public.data", "public.text"], in: .import)
        picker.delegate = self
        present(picker, animated: true, completion: nil)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        switch BackupManager.restore(from: url) {
        case .success(let added):
            showMessage(L("Đã khôi phục"), added == 0 ? L("Không có mục nào mới, dữ liệu hiện tại đã đủ.") : Lf("Đã gộp thêm %@ mục vào thư viện.", added))
        case .failure(let error):
            showMessage(L("Không khôi phục được"), error.message)
        }
    }
}
