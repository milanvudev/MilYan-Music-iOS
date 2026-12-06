import UIKit

/// Tab "Hồ sơ" (góc phải thanh tab, kiểu tab "You" của Apple Music):
/// danh tính app + lối tắt thư viện + nút Cài đặt (icon bánh răng) mở màn cài đặt.
final class ProfileViewController: UIViewController, UITableViewDataSource, UITableViewDelegate,
    UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    private enum Row {
        case liked, downloads, history
        case google, settings, credits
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
        NotificationCenter.default.addObserver(self, selector: #selector(profileChanged), name: .cloudStateChanged, object: nil)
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

    // MARK: - Đầu trang: ảnh bìa + avatar + tên + nút Chỉnh sửa

    private enum PickKind { case avatar, cover }
    private var pickKind: PickKind = .avatar

    private func makeHeader() -> UIView {
        let width = UIScreen.main.bounds.width
        let coverH: CGFloat = 132
        let header = UIView(frame: CGRect(x: 0, y: 0, width: width, height: coverH + 76))
        header.backgroundColor = Theme.groupedBackground
        header.clipsToBounds = true
        // Tài khoản khách (chưa đăng nhập Google): làm mờ toàn bộ phần hồ sơ,
        // tên hiển thị "Khách", ẩn các nút chỉnh sửa.
        let guest = !GoogleAuth.hasCookies
        let dim: CGFloat = guest ? 0.45 : 1

        // Ảnh bìa tiểu sử; chưa chọn thì nền gradient màu nhấn (khách: xám).
        let cover = UIImageView(frame: CGRect(x: 0, y: 0, width: width, height: coverH))
        cover.contentMode = .scaleAspectFill
        cover.clipsToBounds = true
        if !guest, let photo = UserProfile.coverImage {
            cover.image = photo
        } else {
            let g = CAGradientLayer()
            g.frame = cover.bounds
            if guest {
                g.colors = [UIColor(white: 0.55, alpha: 1).cgColor, UIColor(white: 0.4, alpha: 1).cgColor]
            } else {
                g.colors = [Theme.accent.cgColor, Theme.accent.withAlphaComponent(0.55).cgColor]
            }
            cover.layer.addSublayer(g)
        }
        cover.alpha = dim
        header.addSubview(cover)

        // Avatar tròn chồng lên mép dưới ảnh bìa, viền trắng mảnh.
        let avatar = UIImageView(frame: CGRect(x: 16, y: coverH - 38, width: 76, height: 76))
        avatar.backgroundColor = guest ? UIColor(white: 0.6, alpha: 1) : Theme.accent
        avatar.layer.cornerRadius = 38
        avatar.layer.borderWidth = 3
        avatar.layer.borderColor = UIColor.white.cgColor
        avatar.clipsToBounds = true
        avatar.contentMode = .scaleAspectFill
        avatar.alpha = dim
        if !guest, let photo = UserProfile.avatarImage {
            avatar.image = photo
        } else {
            let letter = UILabel()
            letter.text = guest ? "K" : UserProfile.letter
            letter.font = Theme.heavy(30)
            letter.textColor = .white
            letter.textAlignment = .center
            letter.frame = avatar.bounds
            avatar.addSubview(letter)
        }
        header.addSubview(avatar)

        if !guest {
            // Bút chì nhỏ ở góc avatar → chạm là đổi ảnh đại diện luôn.
            let avatarPencil = UIButton(type: .system)
            avatarPencil.setImage(Icons.sfsymbol("pencil", size: 11) ?? Icons.music(11), for: .normal)
            avatarPencil.tintColor = Theme.primaryText
            avatarPencil.backgroundColor = UIColor(white: 0, alpha: 0.4)
            avatarPencil.layer.cornerRadius = 11
            avatarPencil.frame = CGRect(x: avatar.frame.maxX - 24, y: avatar.frame.maxY - 24, width: 22, height: 22)
            avatarPencil.addTarget(self, action: #selector(editAvatar), for: .touchUpInside)
            header.addSubview(avatarPencil)
        }

        let name = UILabel()
        name.text = guest ? L("Khách") : UserProfile.resolvedName
        name.font = Theme.heavy(24)
        name.textColor = Theme.primaryText
        name.alpha = dim
        name.sizeToFit()
        name.frame = CGRect(x: 104, y: coverH + 8, width: min(name.bounds.width, width - 200), height: name.bounds.height)
        header.addSubview(name)

        let version = UILabel()
        version.text = guest ? L("Chưa đăng nhập") : "\(L("Phiên bản")) \(AppInfo.version) (build \(AppInfo.build))"
        version.font = Theme.regular(14)
        version.textColor = Theme.secondaryText
        version.alpha = dim
        version.sizeToFit()
        version.frame = CGRect(x: 104, y: coverH + 42, width: version.bounds.width, height: version.bounds.height)
        header.addSubview(version)

        if !guest {
            // Nút bút chì nổi trên ảnh bìa góc phải → vào giao diện tuỳ chỉnh hồ sơ.
            let edit = UIButton(type: .system)
            edit.setImage(Icons.sfsymbol("square.and.pencil", size: 15) ?? Icons.music(15), for: .normal)
            edit.tintColor = .white
            edit.backgroundColor = UIColor(white: 0, alpha: 0.35)
            edit.layer.cornerRadius = 15
            edit.frame = CGRect(x: width - 46, y: 12, width: 30, height: 30)
            edit.addTarget(self, action: #selector(editProfile), for: .touchUpInside)
            header.addSubview(edit)
        }
        return header
    }

    // MARK: - Bảng

    private var sections: [(title: String?, rows: [Row])] {
        return [
            (L("Thư viện của tôi"), [.liked, .downloads, .history]),
            (L("Tài khoản"), [.google]),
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
        case .google:
            cell.textLabel?.text = L("Tài khoản Google")
            cell.detailTextLabel?.text = GoogleAuth.hasCookies ? L("Đã đăng nhập") : L("Chưa đăng nhập")
            setIcon(cell, "person.crop.circle.badge.checkmark", .systemBlue)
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
        case .google:
            let vc = GoogleLoginViewController()
            vc.modalPresentationStyle = .fullScreen
            present(vc, animated: true)
        case .settings: push(SettingsViewController())
        case .credits: push(CreditsViewController())
        }
    }

    // MARK: - Sửa hồ sơ: tên + ảnh đại diện

    /// Bút chì trên avatar: vào thẳng chọn ảnh đại diện.
    @objc private func editAvatar() {
        pickKind = .avatar
        pickPhoto()
    }

    @objc private func editProfile() {
        let sheet = UIAlertController(title: UserProfile.resolvedName, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: L("Đổi tên"), style: .default) { [weak self] _ in self?.editName() })
        sheet.addAction(UIAlertAction(title: L("Ảnh đại diện"), style: .default) { [weak self] _ in
            self?.pickKind = .avatar
            self?.pickPhoto()
        })
        sheet.addAction(UIAlertAction(title: L("Ảnh bìa tiểu sử"), style: .default) { [weak self] _ in
            self?.pickKind = .cover
            self?.pickPhoto()
        })
        if UserProfile.hasAvatar {
            sheet.addAction(UIAlertAction(title: L("Xoá ảnh đại diện"), style: .destructive) { _ in
                UserProfile.setAvatar(nil)
            })
        }
        if UserProfile.hasCover {
            sheet.addAction(UIAlertAction(title: L("Xoá ảnh bìa"), style: .destructive) { _ in
                UserProfile.setCover(nil)
            })
        }
        sheet.addAction(UIAlertAction(title: L("Huỷ"), style: .cancel, handler: nil))
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = view
            popover.sourceRect = CGRect(x: view.bounds.midX, y: 140, width: 0, height: 0)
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

    private func pickPhoto() {
        guard UIImagePickerController.isSourceTypeAvailable(.photoLibrary) else { return }
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.allowsEditing = pickKind == .avatar   // avatar cắt vuông; ảnh bìa giữ nguyên tỉ lệ
        picker.delegate = self
        present(picker, animated: true)
    }

    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        let image = (info[.editedImage] as? UIImage) ?? (info[.originalImage] as? UIImage)
        picker.dismiss(animated: true)
        guard let image = image else { return }
        switch pickKind {
        case .avatar: UserProfile.setAvatar(image)
        case .cover: UserProfile.setCover(image)
        }
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true)
    }

    private func push(_ vc: UIViewController) {
        navigationController?.pushViewController(vc, animated: true)
    }
}
