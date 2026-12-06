import UIKit

/// Tab "Hồ sơ" (góc phải thanh tab, kiểu tab "You" của Apple Music):
/// danh tính app + lối tắt thư viện + nút Cài đặt (icon bánh răng) mở màn cài đặt.
final class ProfileViewController: UIViewController, UITableViewDataSource, UITableViewDelegate,
    UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    private enum Row {
        case liked, downloads, history
        case settings, credits
    }

    private let tableView = UITableView(frame: .zero, style: .grouped)

    override func viewDidLoad() {
        super.viewDidLoad()
        title = L("Hồ sơ")
        view.backgroundColor = Theme.groupedBackground
        navigationItem.largeTitleDisplayMode = .never

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = Theme.groupedBackground
        tableView.separatorStyle = .none
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        tableView.dataSource = self
        tableView.delegate = self
        tableView.tableHeaderView = makeHeader()
        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: .libraryChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(profileChanged), name: .userProfileChanged, object: nil)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tableView.tableHeaderView = makeHeader()
        tableView.reloadData()
    }

    @objc private func reload() {
        tableView.reloadData()
    }

    @objc private func profileChanged() {
        tableView.tableHeaderView = makeHeader()
    }

    // MARK: - Đầu trang: avatar + tên + phiên bản

    private func makeHeader() -> UIView {
        let width = UIScreen.main.bounds.width
        let header = UIView(frame: CGRect(x: 0, y: 0, width: width, height: 96))
        header.backgroundColor = Theme.groupedBackground

        // Avatar tròn: ảnh tự chọn nếu có, không thì chữ cái đầu tên trên nền nhấn.
        let avatar = UIImageView(frame: CGRect(x: 16, y: 10, width: 76, height: 76))
        avatar.backgroundColor = Theme.accent
        avatar.layer.cornerRadius = 38
        avatar.clipsToBounds = true
        avatar.contentMode = .scaleAspectFill
        if let photo = UserProfile.avatarImage {
            avatar.image = photo
        } else {
            let letter = UILabel()
            letter.text = UserProfile.letter
            letter.font = Theme.heavy(30)
            letter.textColor = .white
            letter.textAlignment = .center
            letter.frame = avatar.bounds
            avatar.addSubview(letter)
        }
        avatar.isUserInteractionEnabled = true
        avatar.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(editProfile)))
        header.addSubview(avatar)

        let name = UILabel()
        name.text = UserProfile.resolvedName
        name.font = Theme.heavy(24)
        name.textColor = Theme.primaryText
        name.sizeToFit()
        name.frame = CGRect(x: 104, y: 26, width: name.bounds.width, height: name.bounds.height)
        name.isUserInteractionEnabled = true
        name.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(editProfile)))
        header.addSubview(name)

        let version = UILabel()
        version.text = "\(L("Phiên bản")) \(AppInfo.version) (build \(AppInfo.build))"
        version.font = Theme.regular(14)
        version.textColor = Theme.secondaryText
        version.sizeToFit()
        version.frame = CGRect(x: 104, y: 58, width: version.bounds.width, height: version.bounds.height)
        header.addSubview(version)
        return header
    }

    // MARK: - Bảng

    private var sections: [(title: String?, rows: [Row])] {
        return [
            (L("Thư viện của tôi"), [.liked, .downloads, .history]),
            (nil, [.settings, .credits])
        ]
    }

    func numberOfSections(in tableView: UITableView) -> Int { return sections.count }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return sections[section].rows.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return sections[section].title
    }

    func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        (view as? UITableViewHeaderFooterView)?.textLabel?.textColor = Theme.secondaryText
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let row = sections[indexPath.section].rows[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        cell.accessoryType = .none
        cell.accessoryView = nil
        cell.selectionStyle = .default
        cell.textLabel?.textColor = Theme.primaryText
        cell.textLabel?.font = Theme.semibold(16)
        cell.detailTextLabel?.font = Theme.regular(14)
        let library = Library.shared
        switch row {
        case .liked:
            cell.textLabel?.text = L("Yêu thích")
            cell.detailTextLabel?.text = Lf("%@ bài", library.liked.count)
            setIcon(cell, "heart.fill", .systemPink)
        case .downloads:
            cell.textLabel?.text = L("Đã tải xuống")
            let size = ByteCountFormatter.string(fromByteCount: library.totalDownloadBytes(), countStyle: .file)
            cell.detailTextLabel?.text = Lf("%@ bài · %@", library.downloads.count, size)
            setIcon(cell, "arrow.down.circle.fill", .systemBlue)
        case .history:
            cell.textLabel?.text = L("Lịch sử nghe")
            cell.detailTextLabel?.text = Lf("%@ lượt nghe", library.history.count)
            setIcon(cell, "clock.fill", .systemPurple)
        case .settings:
            cell.textLabel?.text = L("Cài đặt")
            setIcon(cell, "gearshape.fill", .systemGray)
        case .credits:
            cell.textLabel?.text = L("Credit và giấy phép")
            cell.detailTextLabel?.text = "Mochy Music"
            setIcon(cell, "info.circle.fill", .systemGray)
        }
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    private func setIcon(_ cell: UITableViewCell, _ name: String, _ color: UIColor) {
        let image = Icons.sfsymbol(name, size: 22) ?? Icons.music(22)
        cell.imageView?.image = image.withRenderingMode(.alwaysTemplate)
        cell.imageView?.tintColor = color
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let row = sections[indexPath.section].rows[indexPath.row]
        switch row {
        case .liked: push(SongListViewController(source: .liked))
        case .downloads: push(SongListViewController(source: .downloads))
        case .history: push(SongListViewController(source: .history))
        case .settings: push(SettingsViewController())
        case .credits: push(CreditsViewController())
        }
    }

    // MARK: - Sửa hồ sơ: tên + ảnh đại diện

    @objc private func editProfile() {
        let sheet = UIAlertController(title: UserProfile.resolvedName, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: L("Đổi tên"), style: .default) { [weak self] _ in self?.editName() })
        sheet.addAction(UIAlertAction(title: L("Chọn ảnh đại diện"), style: .default) { [weak self] _ in self?.pickAvatar() })
        if UserProfile.hasAvatar {
            sheet.addAction(UIAlertAction(title: L("Xoá ảnh đại diện"), style: .destructive) { _ in
                UserProfile.setAvatar(nil)
            })
        }
        sheet.addAction(UIAlertAction(title: L("Huỷ"), style: .cancel, handler: nil))
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = view
            popover.sourceRect = CGRect(x: view.bounds.midX, y: 120, width: 0, height: 0)
        }
        present(sheet, animated: true)
    }

    private func editName() {
        let alert = UIAlertController(title: L("Tên hiển thị"), message: nil, preferredStyle: .alert)
        alert.addTextField { field in
            field.text = UserProfile.displayName
            field.placeholder = "MilYan"
            field.autocapitalizationType = .words
        }
        alert.addAction(UIAlertAction(title: L("Lưu"), style: .default) { _ in
            UserProfile.displayName = alert.textFields?.first?.text ?? ""
        })
        alert.addAction(UIAlertAction(title: L("Huỷ"), style: .cancel, handler: nil))
        present(alert, animated: true)
    }

    private func pickAvatar() {
        guard UIImagePickerController.isSourceTypeAvailable(.photoLibrary) else { return }
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.allowsEditing = true   // cắt vuông ngay trong bộ chọn
        picker.delegate = self
        present(picker, animated: true)
    }

    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        let image = (info[.editedImage] as? UIImage) ?? (info[.originalImage] as? UIImage)
        picker.dismiss(animated: true)
        guard let image = image else { return }
        UserProfile.setAvatar(image)
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true)
    }

    private func push(_ vc: UIViewController) {
        navigationController?.pushViewController(vc, animated: true)
    }
}
