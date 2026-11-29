import UIKit

/// Tab "Cài đặt": giao diện, âm thanh, dữ liệu, thông tin bản dựng, giới thiệu.
final class SettingsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate, UIDocumentPickerDelegate {
    private enum Row {
        case theme
        case uiStyle
        case quality
        case musicSources
        case reverb
        case translateLang
        case crossfade
        case hidePast
        case language
        case videoBackdrop
        case dynamicAccent
        case accentColor
        case downloadsInfo
        case clearDownloads
        case clearHistory
        case backup
        case restore
        case lastfm
        case accounts
        case mochyAccount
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

    override func viewDidLoad() {
        super.viewDidLoad()
        title = L("Cài đặt")
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = Theme.groupedBackground

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = Theme.groupedBackground
        tableView.separatorStyle = .none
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
                                               name: .reverbChanged, object: nil)
        rebuild()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        rebuild()
        tableView.reloadData()
    }

    @objc private func settingsChanged() {
        rebuild()
        tableView.reloadData()
    }

    private func rebuild() {
        let installKind = AppInfo.isJailbreakInstall ? "Jailbreak (.deb)" : "Sideload (.ipa)"
        let builtChannel = AppInfo.builtChannel == "dev" ? L("Nhà phát triển") : L("Ổn định")
        var accountSections: [Section] = []
        if MochyCloud.shared.isConfigured {
            accountSections = [Section(title: L("Tài khoản"), footer: L("Đăng nhập để đồng bộ yêu thích, playlist, lịch sử nghe, cài đặt và danh sách bài đã tải giữa các máy."), rows: [.mochyAccount])]
        }
        sections = accountSections + [
            Section(title: L("Giao diện"), footer: L("\"Tự động\" theo chế độ sáng/tối của hệ thống (iOS 13 trở lên). Trên iOS 12 chế độ tự động dùng giao diện tối."),
                    rows: [.theme, .uiStyle, .dynamicAccent, .accentColor, .language]),
            Section(title: L("Âm thanh"), footer: L("\"Tự động\" chọn mức cao nhất nguồn đó có. \"MP3\"/\"Lossless\"/\"Hi-Res\" áp dụng cho nguồn phát trực tiếp (Deezer, Tidal); YouTube Music chỉ có âm thanh nén nên vẫn dùng mức cao nhất/tiết kiệm. Nguồn không có đúng mức sẽ tự xuống mức gần nhất. Áp dụng từ bài kế tiếp."),
                    rows: [.quality, .crossfade, .reverb, .translateLang, .hidePast, .videoBackdrop]),
            Section(title: L("Nguồn nhạc"), footer: L("YouTube Music luôn có sẵn. Deezer phát trực tiếp bằng tài khoản đã liên kết ở \"Tài khoản nhạc\" (HiFi cho FLAC lossless, Deezer không có Hi-Res). Tidal cần Client ID/Secret tạo miễn phí tại developer.tidal.com và là nguồn duy nhất có Hi-Res tuỳ tài khoản."),
                    rows: [.musicSources]),
            Section(title: L("Tính năng"), footer: nil, rows: [.recap, .importList, .advanced]),
            Section(title: L("Bộ nhớ"), footer: nil, rows: [.downloadsInfo, .clearDownloads, .clearHistory]),
            Section(title: L("Dữ liệu"), footer: L("Sao lưu gồm yêu thích, playlist, lịch sử nghe và cài đặt (không gồm tệp nhạc đã tải). Tệp nằm trong Tệp ▸ MilYan ▸ MilYanBackup. Khôi phục luôn là gộp, không xoá dữ liệu đang có. App tự sao lưu mỗi khi mở app."),
                    rows: [.backup, .restore]),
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

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        guard let title = sections[section].title else { return nil }
        return M3.headerView(title)
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        return sections[section].title == nil ? 12 : 40
    }

    func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? {
        guard let footer = sections[section].footer else { return nil }
        return M3.footerView(footer)
    }

    func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat {
        guard let footer = sections[section].footer else { return 8 }
        return M3.footerHeight(footer, width: tableView.bounds.width)
    }

    func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        guard let m3 = cell as? M3Cell else { return }
        let count = sections[indexPath.section].rows.count
        if count == 1 { m3.position = .single }
        else if indexPath.row == 0 { m3.position = .top }
        else if indexPath.row == count - 1 { m3.position = .bottom }
        else { m3.position = .middle }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let row = sections[indexPath.section].rows[indexPath.row]
        let cell: UITableViewCell
        switch row {
        case .theme:
            cell = M3Cell(style: .default, reuseIdentifier: nil)
            let control = M3Segmented(items: [ThemeMode.system.title, ThemeMode.light.title, ThemeMode.dark.title], selected: Theme.mode.rawValue)
            control.addTarget(self, action: #selector(themeChanged(_:)), for: .valueChanged)
            cell.accessoryView = control
            cell.textLabel?.text = L("Chế độ")
            cell.selectionStyle = .none

        case .uiStyle:
            cell = M3Cell(style: .default, reuseIdentifier: nil)
            let control = M3Segmented(items: [L("Gốc"), "Material 3"], selected: UIStyle.material ? 1 : 0)
            control.addTarget(self, action: #selector(uiStyleChanged(_:)), for: .valueChanged)
            cell.accessoryView = control
            cell.textLabel?.text = L("Kiểu giao diện")
            cell.selectionStyle = .none

        case .quality:
            cell = M3Cell(style: .value1, reuseIdentifier: nil)
            cell.textLabel?.text = L("Chất lượng")
            cell.detailTextLabel?.text = AppSettings.audioQuality.title
            cell.accessoryType = .disclosureIndicator

        case .musicSources:
            cell = M3Cell(style: .value1, reuseIdentifier: nil)
            cell.textLabel?.text = L("Nguồn nhạc")
            cell.detailTextLabel?.text = musicSourcesSummary()
            cell.accessoryType = .disclosureIndicator

        case .reverb:
            cell = M3Cell(style: .value1, reuseIdentifier: nil)
            cell.textLabel?.text = L("Reverb (độ vang)")
            cell.detailTextLabel?.text = ReverbSettings.enabled ? Lf("Bật · %@%", Int(round(ReverbSettings.amount * 100))) : L("Tắt")
            cell.accessoryType = .disclosureIndicator

        case .language:
            cell = M3Cell(style: .value1, reuseIdentifier: nil)
            cell.textLabel?.text = L("Ngôn ngữ")
            cell.detailTextLabel?.text = Lang.setting.title
            cell.accessoryType = .disclosureIndicator

        case .crossfade:
            cell = M3Cell(style: .value1, reuseIdentifier: nil)
            cell.textLabel?.text = L("Chuyển bài mượt")
            cell.detailTextLabel?.text = SettingsViewController.crossfadeTitle(CrossfadeSettings.seconds)
            cell.accessoryType = .disclosureIndicator

        case .hidePast:
            cell = M3Cell(style: .value1, reuseIdentifier: nil)
            cell.textLabel?.text = L("Ẩn lời đã hát")
            cell.detailTextLabel?.text = SettingsViewController.hidePastTitle(AppSettings.hidePastLyrics)
            cell.accessoryType = .disclosureIndicator

        case .translateLang:
            cell = M3Cell(style: .value1, reuseIdentifier: nil)
            cell.textLabel?.text = L("Dịch lời sang")
            cell.detailTextLabel?.text = TranslateSettings.targetName
            cell.accessoryType = .disclosureIndicator

        case .downloadsInfo:
            cell = M3Cell(style: .value1, reuseIdentifier: nil)
            cell.textLabel?.text = L("Bài đã tải xuống")
            let size = ByteCountFormatter.string(fromByteCount: Library.shared.totalDownloadBytes(), countStyle: .file)
            cell.detailTextLabel?.text = Lf("%@ bài · %@", Library.shared.downloads.count, size)
            cell.selectionStyle = .none

        case .clearDownloads:
            cell = M3Cell(style: .default, reuseIdentifier: nil)
            cell.textLabel?.text = L("Xoá tất cả bài đã tải")
            cell.textLabel?.textColor = Theme.accent

        case .clearHistory:
            cell = M3Cell(style: .default, reuseIdentifier: nil)
            cell.textLabel?.text = L("Xoá lịch sử nghe")
            cell.textLabel?.textColor = Theme.accent

        case .backup:
            cell = M3Cell(style: .default, reuseIdentifier: nil)
            cell.textLabel?.text = L("Sao lưu dữ liệu ngay…")
            cell.textLabel?.textColor = Theme.accent

        case .restore:
            cell = M3Cell(style: .default, reuseIdentifier: nil)
            cell.textLabel?.text = L("Khôi phục từ tệp sao lưu…")
            cell.textLabel?.textColor = Theme.accent

        case .accounts, .mochyAccount, .recap, .importList, .lastfm, .advanced:
            cell = M3Cell(style: .value1, reuseIdentifier: nil)
            switch row {
            case .accounts:
                cell.textLabel?.text = L("Tài khoản nhạc (đồng bộ playlist)")
                let n = AccountSync.shared.linkedServices.count
                cell.detailTextLabel?.text = n == 0 ? L("Chưa liên kết") : Lf("%@ tài khoản", n)
            case .mochyAccount:
                cell.textLabel?.text = L("Tài khoản MilYan")
                cell.detailTextLabel?.text = MochyCloud.shared.isLoggedIn ? "@" + (MochyCloud.shared.username ?? "") : L("Chưa đăng nhập")
            case .advanced: cell.textLabel?.text = L("Nguồn nâng cao (Canvas, Spicy Lyrics)")
            case .recap: cell.textLabel?.text = "Recap"
            case .importList: cell.textLabel?.text = L("Nhập playlist từ link")
            default:
                cell.textLabel?.text = "Last.fm"
                cell.detailTextLabel?.text = LastFM.shared.isLoggedIn ? LastFM.shared.username : L("Chưa đăng nhập")
            }
            cell.accessoryType = .disclosureIndicator

        case .credits:
            cell = M3Cell(style: .value1, reuseIdentifier: nil)
            cell.textLabel?.text = L("Credit và giấy phép")
            cell.detailTextLabel?.text = "Mochy Music"
            cell.accessoryType = .disclosureIndicator

        case .version:
            cell = M3Cell(style: .value1, reuseIdentifier: nil)
            cell.textLabel?.text = L("Phiên bản hiện tại")
            cell.detailTextLabel?.text = "\(AppInfo.version) (build \(AppInfo.build))"
            cell.selectionStyle = .none

        case .accentColor:
            cell = M3Cell(style: .value1, reuseIdentifier: nil)
            cell.textLabel?.text = L("Màu nhấn")
            cell.detailTextLabel?.text = currentAccentName()
            cell.accessoryType = .disclosureIndicator

        case .dynamicAccent:
            cell = M3Cell(style: .default, reuseIdentifier: nil)
            cell.textLabel?.text = L("Màu nhấn theo bài hát")
            let toggle = M3Switch()
            toggle.isOn = AppSettings.dynamicAccent
            toggle.addTarget(self, action: #selector(dynamicAccentChanged(_:)), for: .valueChanged)
            cell.accessoryView = toggle
            cell.selectionStyle = .none

        case .videoBackdrop:
            cell = M3Cell(style: .default, reuseIdentifier: nil)
            cell.textLabel?.text = L("Video làm nền khi phát (nếu có)")
            let toggle = M3Switch()
            toggle.isOn = AppSettings.videoBackdrop
            toggle.addTarget(self, action: #selector(videoBackdropChanged(_:)), for: .valueChanged)
            cell.accessoryView = toggle
            cell.selectionStyle = .none

        case .info(let title, let value):
            cell = M3Cell(style: .value1, reuseIdentifier: nil)
            cell.textLabel?.text = title
            cell.detailTextLabel?.text = value
            cell.selectionStyle = .none

        case .link(let title, let value, _):
            cell = M3Cell(style: .value1, reuseIdentifier: nil)
            cell.textLabel?.text = title
            cell.detailTextLabel?.text = value
            cell.accessoryType = .disclosureIndicator
        }
        let keepColor = cell.textLabel?.textColor
        Theme.style(cell: cell, grouped: true)
        cell.backgroundColor = Theme.cellBackground
        cell.detailTextLabel?.font = Theme.regular(14)
        switch row {
        case .clearDownloads, .clearHistory, .backup, .restore:
            cell.textLabel?.textColor = keepColor
        default:
            break
        }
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
        case .accounts:
            AccountsSheetViewController.present(from: self)
        case .mochyAccount:
            navigationController?.pushViewController(MochyAccountViewController(), animated: true)
        case .reverb:
            ReverbPanelViewController.present(from: self)
        case .translateLang:
            chooseTranslateLanguage()
        case .crossfade:
            chooseCrossfade()
        case .hidePast:
            chooseHidePast()
        case .accentColor:
            chooseAccent()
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

    @objc private func themeChanged(_ sender: M3Segmented) {
        guard let mode = ThemeMode(rawValue: sender.selectedSegmentIndex) else { return }
        Theme.mode = mode
        NotificationCenter.default.post(name: .themeChanged, object: nil)
    }

    @objc private func uiStyleChanged(_ sender: M3Segmented) {
        UIStyle.material = sender.selectedSegmentIndex == 1
        NotificationCenter.default.post(name: .themeChanged, object: nil)
    }

    private func chooseLanguage() {
        let sheet = UIAlertController(title: L("Ngôn ngữ"), message: L("Áp dụng đầy đủ sau khi mở lại app."), preferredStyle: .actionSheet)
        for lang in [AppLanguage.auto, .vietnamese, .english] {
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

    static func crossfadeTitle(_ seconds: Int) -> String {
        if seconds < 0 { return L("Tắt") }
        if seconds == 0 { return L("Liền mạch") }
        return Lf("%@ giây", seconds)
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

    private func chooseCrossfade() {
        let sheet = UIAlertController(title: L("Chuyển bài mượt"),
                                      message: L("Tải sẵn bài kế tiếp để không bị im giữa hai bài. \"Liền mạch\" nối ngay khi hết bài; số giây là thời gian hai bài hoà vào nhau."),
                                      preferredStyle: .actionSheet)
        for value in CrossfadeSettings.options {
            let title = (value == CrossfadeSettings.seconds ? "✓ " : "") + SettingsViewController.crossfadeTitle(value)
            sheet.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                CrossfadeSettings.seconds = value
                self?.tableView.reloadData()
            })
        }
        sheet.addAction(UIAlertAction(title: L("Huỷ"), style: .cancel, handler: nil))
        if let pop = sheet.popoverPresentationController { pop.sourceView = view; pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1); pop.permittedArrowDirections = [] }
        present(sheet, animated: true, completion: nil)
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

    private func musicSourcesSummary() -> String {
        var parts: [String] = []
        parts.append(DeezerProvider.shared.isLinked ? L("Deezer ✓") : L("Deezer chưa liên kết"))
        parts.append(TidalProvider.shared.isConfigured ? L("Tidal ✓") : L("Tidal chưa cấu hình"))
        return parts.joined(separator: " · ")
    }

    private func confirm(_ message: String, button: String, _ action: @escaping () -> Void) {
        let alert = UIAlertController(title: message, message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L("Huỷ"), style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: button, style: .destructive) { _ in action() })
        present(alert, animated: true, completion: nil)
    }

    @objc private func dynamicAccentChanged(_ sender: M3Switch) {
        AppSettings.dynamicAccent = sender.isOn
        NotificationCenter.default.post(name: .accentChanged, object: nil)
    }

    @objc private func videoBackdropChanged(_ sender: M3Switch) {
        AppSettings.videoBackdrop = sender.isOn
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
