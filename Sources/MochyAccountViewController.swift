import UIKit

/// Màn hình tài khoản Mochy: đăng nhập / đăng ký, và khi đã đăng nhập thì xem trạng thái đồng bộ, đổi mật khẩu, đăng xuất, xoá tài khoản.
final class MochyAccountViewController: UIViewController, UITextFieldDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    private let scroll = UIScrollView()
    private let headerBg = GradientView()
    private let stack = UIStackView()
    private let mode = UISegmentedControl(items: [L("Đăng nhập"), L("Đăng ký")])
    private let userField = UITextField()
    private let passField = UITextField()
    private let confirmField = UITextField()
    private let actionButton = UIButton(type: .custom)
    private let messageLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: Theme.spinnerStyle())
    private var busy = false
    // Multi-account local: tối đa 4 tài khoản, lưu UserDefaults.
    private var localAccounts: [(name: String, avatar: String?, cover: String?)] = []
    private var pendingLocalCoverIndex: Int = -1

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        loadLocalAccounts()
        if MochyCloud.shared.isLoggedIn && !busy { rebuild() }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = L("Tài khoản MilYan")
        // Dùng nền mặc định của iOS, không custom màu
        view.backgroundColor = Theme.isDark ? .black : .white
        if #available(iOS 11.0, *) { navigationItem.largeTitleDisplayMode = .never }
        
        // Ẩn header gradient
        headerBg.isHidden = true
        
        // Thêm liquid glass panel cho form đăng nhập
        let glassPanel = GlassPanel()
        glassPanel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(glassPanel)
        NSLayoutConstraint.activate([
            glassPanel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            glassPanel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            glassPanel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 20),
            glassPanel.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -20)
        ])
        
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.alwaysBounceVertical = true
        scroll.keyboardDismissMode = .interactive
        glassPanel.addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: glassPanel.topAnchor, constant: 20),
            scroll.bottomAnchor.constraint(equalTo: glassPanel.bottomAnchor, constant: -20),
            scroll.leadingAnchor.constraint(equalTo: glassPanel.leadingAnchor, constant: 20),
            scroll.trailingAnchor.constraint(equalTo: glassPanel.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: scroll.topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: scroll.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: scroll.trailingAnchor, constant: -20),
            stack.bottomAnchor.constraint(equalTo: scroll.bottomAnchor, constant: -20)
        ])
        
        mode.addTarget(self, action: #selector(modeChanged), for: .valueChanged)
        configure(userField, placeholder: L("Tên đăng nhập"), secure: false)
        configure(passField, placeholder: L("Mật khẩu"), secure: true)
        configure(confirmField, placeholder: L("Nhập lại mật khẩu"), secure: true)
        // Nút đăng nhập với liquid glass
        let buttonGlass = GlassBackdrop()
        buttonGlass.translatesAutoresizingMaskIntoConstraints = false
        actionButton.backgroundColor = .clear
        actionButton.layer.cornerRadius = 12
        actionButton.clipsToBounds = true
        actionButton.addSubview(buttonGlass)
        NSLayoutConstraint.activate([
            buttonGlass.leadingAnchor.constraint(equalTo: actionButton.leadingAnchor),
            buttonGlass.trailingAnchor.constraint(equalTo: actionButton.trailingAnchor),
            buttonGlass.topAnchor.constraint(equalTo: actionButton.topAnchor),
            buttonGlass.bottomAnchor.constraint(equalTo: actionButton.bottomAnchor)
        ])
        actionButton.sendSubviewToBack(buttonGlass)
        actionButton.titleLabel?.font = UIFont.systemFont(ofSize: 17, weight: .semibold)
        actionButton.setTitleColor(.white, for: .normal)
        actionButton.heightAnchor.constraint(equalToConstant: 50).isActive = true
        actionButton.addTarget(self, action: #selector(submit), for: .touchUpInside)
        messageLabel.numberOfLines = 0
        messageLabel.font = UIFont.systemFont(ofSize: 14)
        messageLabel.textAlignment = .center
        spinner.hidesWhenStopped = true
        
        NotificationCenter.default.addObserver(self, selector: #selector(stateChanged), name: .cloudStateChanged, object: nil)
        rebuild()
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    // MARK: - Multi-account local (tối đa 4 tài khoản)

    private func loadLocalAccounts() {
        let d = UserDefaults.standard
        guard let data = d.data(forKey: "local.accounts"),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            localAccounts = []
            return
        }
        localAccounts = arr.compactMap { item in
            guard let name = item["name"] as? String else { return nil }
            return (name: name, avatar: item["avatar"] as? String, cover: item["cover"] as? String)
        }
    }

    private func saveLocalAccounts() {
        let arr: [[String: Any]] = localAccounts.map { ["name": $0.name, "avatar": $0.avatar ?? "", "cover": $0.cover ?? ""] }
        if let data = try? JSONSerialization.data(withJSONObject: arr) {
            UserDefaults.standard.set(data, forKey: "local.accounts")
        }
    }

    private func configure(_ field: UITextField, placeholder: String, secure: Bool) {
        field.placeholder = placeholder
        field.isSecureTextEntry = secure
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.returnKeyType = secure ? .go : .next
        // UITextField với liquid glass
        field.font = UIFont.systemFont(ofSize: 17)
        field.backgroundColor = .clear
        field.layer.cornerRadius = 12
        field.clipsToBounds = true
        let glass = GlassBackdrop()
        glass.translatesAutoresizingMaskIntoConstraints = false
        field.addSubview(glass)
        NSLayoutConstraint.activate([
            glass.leadingAnchor.constraint(equalTo: field.leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: field.trailingAnchor),
            glass.topAnchor.constraint(equalTo: field.topAnchor),
            glass.bottomAnchor.constraint(equalTo: field.bottomAnchor)
        ])
        field.sendSubviewToBack(glass)
        field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 16, height: 1))
        field.leftViewMode = .always
        field.heightAnchor.constraint(equalToConstant: 50).isActive = true
        field.delegate = self
    }

    private func label(_ text: String, font: UIFont, color: UIColor, align: NSTextAlignment = .natural) -> UILabel {
        let l = UILabel()
        l.text = text
        l.font = font
        l.textColor = color
        l.numberOfLines = 0
        l.textAlignment = align
        return l
    }

    private func rebuild() {
        for v in stack.arrangedSubviews { stack.removeArrangedSubview(v); v.removeFromSuperview() }
        let cloud = MochyCloud.shared
        if !cloud.isConfigured {
            stack.addArrangedSubview(label(L("Tài khoản MilYan"), font: Theme.heavy(30), color: Theme.primaryText))
            stack.addArrangedSubview(label(L("Máy chủ tài khoản chưa được cấu hình trong bản này."), font: Theme.regular(16), color: Theme.secondaryText))
            return
        }
        // Thêm phần tài khoản local (tối đa 4) trước khi cloud.
        buildLocalAccountsSection()
        if cloud.isLoggedIn { buildLoggedIn(cloud) } else { buildLoggedOut() }
    }

    /// Phần tài khoản local: danh sách tài khoản + nút thêm mới.
    private func buildLocalAccountsSection() {
        if localAccounts.isEmpty && !MochyCloud.shared.isLoggedIn { return }
        stack.addArrangedSubview(sectionLabel(L("Tài khoản trên máy")))
        // Danh sách tài khoản local.
        for (i, acc) in localAccounts.enumerated() {
            let row = accountRow("\(acc.name)  \(i + 1)/4", danger: false, action: #selector(showLocalAccountMenu(_:)))
            row.tag = i
            stack.addArrangedSubview(row)
        }
        // Nút thêm tài khoản mới (nếu chưa đủ 4).
        if localAccounts.count < 4 {
            let add = accountRow(L("+ Thêm tài khoản"), danger: false, action: #selector(addLocalAccount))
            add.backgroundColor = Theme.accent.withAlphaComponent(0.1)
            stack.addArrangedSubview(add)
        }
    }

    @objc private func addLocalAccount() {
        guard localAccounts.count < 4 else {
            Toast.show(L("Tối đa 4 tài khoản"))
            return
        }
        let alert = UIAlertController(title: L("Thêm tài khoản"), message: L("Nhập tên tài khoản (không cần mật khẩu)."), preferredStyle: .alert)
        alert.addTextField { tf in tf.placeholder = L("Tên tài khoản") }
        alert.addAction(UIAlertAction(title: L("Huỷ"), style: .cancel))
        alert.addAction(UIAlertAction(title: L("Thêm"), style: .default) { [weak self] _ in
            guard let self = self, let name = alert.textFields?.first?.text?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return }
            self.localAccounts.append((name: name, avatar: nil, cover: nil))
            self.saveLocalAccounts()
            self.rebuild()
            Toast.show(L("Đã thêm tài khoản"))
        })
        present(alert, animated: true)
    }

    @objc private func showLocalAccountMenu(_ sender: UIButton) {
        let index = sender.tag
        guard index < localAccounts.count else { return }
        let acc = localAccounts[index]
        let sheet = UIAlertController(title: acc.name, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: L("Đổi tên"), style: .default) { [weak self] _ in
            self?.renameLocalAccount(at: index)
        })
        sheet.addAction(UIAlertAction(title: L("Đổi ảnh bìa"), style: .default) { [weak self] _ in
            self?.pickLocalCover(at: index)
        })
        sheet.addAction(UIAlertAction(title: L("Xoá tài khoản"), style: .destructive) { [weak self] _ in
            self?.localAccounts.remove(at: index)
            self?.saveLocalAccounts()
            self?.rebuild()
        })
        sheet.addAction(UIAlertAction(title: L("Huỷ"), style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = sender
            pop.sourceRect = sender.bounds
        }
        present(sheet, animated: true)
    }

    private func renameLocalAccount(at index: Int) {
        let alert = UIAlertController(title: L("Đổi tên"), message: nil, preferredStyle: .alert)
        alert.addTextField { tf in tf.text = self.localAccounts[index].name }
        alert.addAction(UIAlertAction(title: L("Huỷ"), style: .cancel))
        alert.addAction(UIAlertAction(title: L("Lưu"), style: .default) { [weak self] _ in
            guard let self = self, let name = alert.textFields?.first?.text?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return }
            self.localAccounts[index].name = name
            self.saveLocalAccounts()
            self.rebuild()
        })
        present(alert, animated: true)
    }

    private func pickLocalCover(at index: Int) {
        pendingLocalCoverIndex = index
        let picker = UIImagePickerController()
        picker.delegate = self
        picker.sourceType = .photoLibrary
        picker.allowsEditing = true
        picker.modalPresentationStyle = .fullScreen
        present(picker, animated: true)
    }

    private func buildLoggedOut() {
        stack.addArrangedSubview(label(L("Tài khoản MilYan"), font: Theme.heavy(30), color: Theme.primaryText))
        stack.addArrangedSubview(label(L("Đăng nhập để lưu yêu thích, playlist, lịch sử nghe, cài đặt và danh sách bài đã tải, rồi dùng trên mọi máy."),
                                       font: Theme.regular(15), color: Theme.secondaryText))
        let holder = UIView()
        mode.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(mode)
        NSLayoutConstraint.activate([
            mode.leadingAnchor.constraint(equalTo: holder.leadingAnchor),
            mode.topAnchor.constraint(equalTo: holder.topAnchor),
            mode.bottomAnchor.constraint(equalTo: holder.bottomAnchor),
            mode.heightAnchor.constraint(equalToConstant: 32),
            mode.widthAnchor.constraint(equalToConstant: max(180, mode.bounds.width))
        ])
        stack.addArrangedSubview(holder)
        stack.addArrangedSubview(userField)
        stack.addArrangedSubview(passField)
        stack.addArrangedSubview(confirmField)
        stack.addArrangedSubview(actionButton)
        stack.addArrangedSubview(spinner)
        stack.addArrangedSubview(messageLabel)
        stack.addArrangedSubview(label(L("Mật khẩu được băm trên máy chủ, không ai (kể cả nhà phát triển) đọc được."),
                                       font: Theme.regular(12), color: Theme.secondaryText, align: .center))
        applyMode()
    }

    /// Trang cá nhân kiểu mạng xã hội: ảnh tròn bên trái, tên + huy hiệu, số liệu, hàng nút.
    private func buildLoggedIn(_ cloud: MochyCloud) {
        let big: CGFloat = 92
        let avatar = UIButton(type: .custom)
        avatar.setImage(AccountAvatarButton.render(letter: String((cloud.username ?? "?").prefix(1)).uppercased(), photo: cloud.avatarImage, side: big), for: .normal)
        avatar.layer.cornerRadius = big / 2
        avatar.layer.borderWidth = 3
        avatar.layer.borderColor = Theme.accent.cgColor
        avatar.layer.shadowColor = Theme.accent.cgColor
        avatar.layer.shadowOpacity = 0.45
        avatar.layer.shadowRadius = 14
        avatar.layer.shadowOffset = CGSize(width: 0, height: 5)
        avatar.clipsToBounds = false
        avatar.widthAnchor.constraint(equalToConstant: big).isActive = true
        avatar.heightAnchor.constraint(equalToConstant: big).isActive = true
        avatar.addTarget(self, action: #selector(pickAvatar), for: .touchUpInside)

        let stats = UIStackView(arrangedSubviews: [
            statButton(number: Library.shared.liked.count, caption: L("Yêu thích"), action: nil),
            statButton(number: Library.shared.playlists.count, caption: "Playlist", action: nil)
        ])
        stats.axis = .horizontal
        stats.spacing = 16
        stats.alignment = .leading

        let info = UIStackView(arrangedSubviews: [nameRow(cloud), stats])
        info.axis = .vertical
        info.spacing = 8
        info.alignment = .leading

        let head = UIStackView(arrangedSubviews: [avatar, info])
        head.axis = .horizontal
        head.spacing = 16
        head.alignment = .center
        stack.addArrangedSubview(head)

        var status = L("Chưa đồng bộ")
        if let t = cloud.lastSync {
            let f = DateFormatter()
            f.dateFormat = "HH:mm dd/MM"
            status = L("Đồng bộ lần cuối lúc ") + f.string(from: t)
        }
        if let e = cloud.lastError { status += "\n" + e }
        stack.addArrangedSubview(label(status, font: Theme.regular(13), color: cloud.lastError == nil ? Theme.secondaryText : M3.danger))

        let actions = UIStackView(arrangedSubviews: [
            pill(L("Đổi ảnh"), #selector(pickAvatar), prominent: true),
            pill(L("Đồng bộ"), #selector(syncTapped), prominent: false)
        ])
        actions.axis = .horizontal
        actions.spacing = 8
        actions.distribution = .fill
        stack.addArrangedSubview(actions)
        stack.addArrangedSubview(spinner)

        // "Thư viện của bạn" — các ô màu mở thẳng tới danh sách tương ứng (kiểu Apple Music).
        stack.addArrangedSubview(sectionLabel(L("Thư viện của bạn")))
        let libraryCard = UIStackView(arrangedSubviews: [
            libraryRow(icon: "heart.fill", title: L("Yêu thích"), color: UIColor(red: 1.0, green: 0.23, blue: 0.19, alpha: 1), action: #selector(openLiked)),
            libraryRow(icon: "square.stack.fill", title: "Playlist", color: UIColor(red: 0.98, green: 0.52, blue: 0.04, alpha: 1), action: #selector(openPlaylists)),
            libraryRow(icon: "clock.fill", title: L("Lịch sử nghe"), color: UIColor(red: 0.05, green: 0.55, blue: 0.96, alpha: 1), action: #selector(openHistory)),
            libraryRow(icon: "arrow.down.circle.fill", title: L("Đã tải xuống"), color: UIColor(red: 0.20, green: 0.78, blue: 0.35, alpha: 1), action: #selector(openDownloads))
        ])
        libraryCard.axis = .vertical
        libraryCard.spacing = 8
        stack.addArrangedSubview(libraryCard)

        // Các thao tác tài khoản gom xuống cuối trang, dạng thẻ bo lớn kiểu iOS 26.
        stack.addArrangedSubview(sectionLabel(L("Tài khoản")))
        var accountRows: [UIView] = [
            accountRow(L("Đổi mật khẩu"), action: #selector(changePasswordTapped)),
            accountRow(L("Đăng xuất"), action: #selector(logoutTapped))
        ]
        if cloud.avatarImage != nil {
            accountRows.insert(accountRow(L("Xoá ảnh đại diện"), action: #selector(removeAvatarTapped)), at: 1)
        }
        accountRows.append(accountRow(L("Xoá tài khoản"), danger: true, action: #selector(deleteTapped)))
        let accountCard = UIStackView(arrangedSubviews: accountRows)
        accountCard.axis = .vertical
        accountCard.spacing = 8
        stack.addArrangedSubview(accountCard)
    }

    private func sectionLabel(_ text: String) -> UILabel {
        let l = label(text, font: Theme.bold(13), color: Theme.secondaryText)
        l.text = text.uppercased()
        return l
    }

    /// Một hàng thao tác trong thẻ tài khoản: nền thẻ bo lớn, chữ trái; mục nguy hiểm tô đỏ.
    private func accountRow(_ title: String, danger: Bool = false, action: Selector) -> UIButton {
        let b = UIButton(type: .custom)
        b.setTitle(title, for: .normal)
        b.titleLabel?.font = Theme.bold(16)
        b.setTitleColor(danger ? M3.danger : Theme.primaryText, for: .normal)
        b.backgroundColor = Theme.card
        b.layer.cornerRadius = 20
        b.layer.borderWidth = 0.5
        b.layer.borderColor = Theme.separator.cgColor
        b.contentHorizontalAlignment = .left
        b.titleEdgeInsets = UIEdgeInsets(top: 0, left: 18, bottom: 0, right: 18)
        b.heightAnchor.constraint(equalToConstant: 52).isActive = true
        b.addTarget(self, action: action, for: .touchUpInside)
        return b
    }

    /// Hàng thư viện màu mè: ô icon bo góc màu riêng + tên + chevron, mở danh sách tương ứng.
    private func libraryRow(icon: String, title: String, color: UIColor, action: Selector) -> UIView {
        let b = PressableButton(type: .custom)
        b.backgroundColor = Theme.card
        b.layer.cornerRadius = 20
        b.layer.borderWidth = 0.5
        b.layer.borderColor = Theme.separator.cgColor
        b.heightAnchor.constraint(equalToConstant: 56).isActive = true

        let tile = UIView()
        tile.backgroundColor = color
        tile.layer.cornerRadius = 12
        tile.translatesAutoresizingMaskIntoConstraints = false
        b.addSubview(tile)
        let iv = UIImageView()
        if #available(iOS 13.0, *) {
            iv.image = UIImage(systemName: icon)?.withTintColor(.white, renderingMode: .alwaysOriginal)
        }
        iv.contentMode = .scaleAspectFit
        iv.translatesAutoresizingMaskIntoConstraints = false
        tile.addSubview(iv)
        let name = UILabel()
        name.text = title
        name.font = Theme.bold(16)
        name.textColor = Theme.primaryText
        name.translatesAutoresizingMaskIntoConstraints = false
        b.addSubview(name)
        let chevron = UIImageView(image: Icons.chevronDown(14).withRenderingMode(.alwaysTemplate))
        chevron.transform = CGAffineTransform(rotationAngle: -.pi / 2)
        chevron.tintColor = Theme.secondaryText
        chevron.contentMode = .scaleAspectFit
        chevron.translatesAutoresizingMaskIntoConstraints = false
        b.addSubview(chevron)
        NSLayoutConstraint.activate([
            tile.leadingAnchor.constraint(equalTo: b.leadingAnchor, constant: 12),
            tile.centerYAnchor.constraint(equalTo: b.centerYAnchor),
            tile.widthAnchor.constraint(equalToConstant: 36),
            tile.heightAnchor.constraint(equalToConstant: 36),
            iv.centerXAnchor.constraint(equalTo: tile.centerXAnchor),
            iv.centerYAnchor.constraint(equalTo: tile.centerYAnchor),
            iv.widthAnchor.constraint(equalToConstant: 20),
            iv.heightAnchor.constraint(equalToConstant: 20),
            name.leadingAnchor.constraint(equalTo: tile.trailingAnchor, constant: 14),
            name.centerYAnchor.constraint(equalTo: b.centerYAnchor),
            chevron.trailingAnchor.constraint(equalTo: b.trailingAnchor, constant: -14),
            chevron.centerYAnchor.constraint(equalTo: b.centerYAnchor),
            chevron.widthAnchor.constraint(equalToConstant: 14),
            chevron.heightAnchor.constraint(equalToConstant: 14)
        ])
        b.addTarget(self, action: action, for: .touchUpInside)
        return b
    }

    @objc private func openLiked() {
        navigationController?.pushViewController(SongListViewController(source: .liked), animated: true)
    }
    @objc private func openHistory() {
        navigationController?.pushViewController(SongListViewController(source: .history), animated: true)
    }
    @objc private func openDownloads() {
        navigationController?.pushViewController(SongListViewController(source: .downloads), animated: true)
    }
    @objc private func openPlaylists() {
        let playlists = Library.shared.playlists
        guard !playlists.isEmpty else {
            let a = UIAlertController(title: L("Playlist"), message: L("Chưa có playlist nào — tạo trong mục Thư viện."), preferredStyle: .alert)
            a.addAction(UIAlertAction(title: L("OK"), style: .default))
            present(a, animated: true)
            return
        }
        if playlists.count == 1 {
            navigationController?.pushViewController(SongListViewController(source: .playlist(playlists[0].id)), animated: true)
            return
        }
        let sheet = UIAlertController(title: L("Chọn playlist"), message: nil, preferredStyle: .actionSheet)
        for p in playlists {
            sheet.addAction(UIAlertAction(title: p.name, style: .default) { [weak self] _ in
                self?.navigationController?.pushViewController(SongListViewController(source: .playlist(p.id)), animated: true)
            })
        }
        sheet.addAction(UIAlertAction(title: L("Huỷ"), style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
            pop.permittedArrowDirections = []
        }
        present(sheet, animated: true)
    }

    private func statButton(number: Int, caption: String, action: Selector?) -> UIView {
        let b = UIButton(type: .custom)
        let text = NSMutableAttributedString(string: "\(number) ", attributes: [.font: Theme.heavy(16), .foregroundColor: Theme.primaryText])
        text.append(NSAttributedString(string: caption, attributes: [.font: Theme.regular(14), .foregroundColor: Theme.secondaryText]))
        b.setAttributedTitle(text, for: .normal)
        if let action = action { b.addTarget(self, action: action, for: .touchUpInside) }
        b.isUserInteractionEnabled = action != nil
        b.setContentCompressionResistancePriority(.required, for: .horizontal)
        return b
    }

    private func pill(_ title: String, _ action: Selector, prominent: Bool, compact: Bool = false) -> UIButton {
        let b = UIButton(type: .custom)
        b.setTitle(title, for: .normal)
        b.titleLabel?.font = Theme.bold(15)
        b.layer.cornerRadius = 12
        b.heightAnchor.constraint(equalToConstant: 44).isActive = true
        if compact { b.widthAnchor.constraint(equalToConstant: 48).isActive = true }
        else { b.setContentHuggingPriority(.defaultLow, for: .horizontal) }
        if prominent {
            b.backgroundColor = Theme.accent
            b.setTitleColor(.white, for: .normal)
            b.layer.shadowColor = Theme.accent.cgColor
            b.layer.shadowOpacity = 0.4
            b.layer.shadowRadius = 10
            b.layer.shadowOffset = CGSize(width: 0, height: 4)
        } else {
            b.backgroundColor = Theme.card
            b.setTitleColor(Theme.primaryText, for: .normal)
            b.layer.borderWidth = 0.5
            b.layer.borderColor = Theme.separator.cgColor
        }
        b.addTarget(self, action: action, for: .touchUpInside)
        return b
    }

    /// Tên tài khoản kèm huy hiệu: tick đen (đã xác minh), tick xanh và nhãn Owner.
    private func nameRow(_ cloud: MochyCloud) -> UIView {
        let name = label(cloud.username ?? "", font: Theme.heavy(24), color: Theme.primaryText)
        name.numberOfLines = 1
        name.adjustsFontSizeToFitWidth = true
        name.minimumScaleFactor = 0.6
        let row = UIStackView(arrangedSubviews: [name])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 8
        if cloud.isVerified || cloud.isBlue {
            let tick = UIImageView(image: AccountAvatarButton.verifiedTick(size: 24, color: cloud.isBlue && !cloud.isVerified ? AccountAvatarButton.blueTick : .black))
            tick.setContentHuggingPriority(.required, for: .horizontal)
            tick.widthAnchor.constraint(equalToConstant: 24).isActive = true
            tick.heightAnchor.constraint(equalToConstant: 24).isActive = true
            row.addArrangedSubview(tick)
        }
        if cloud.isOwner {
            let pill = UILabel()
            pill.text = "  👑 OWNER  "
            pill.font = Theme.bold(12)
            pill.textColor = Theme.isDark ? .black : .white
            pill.backgroundColor = Theme.isDark ? .white : .black
            pill.layer.cornerRadius = 11
            pill.clipsToBounds = true
            pill.setContentHuggingPriority(.required, for: .horizontal)
            pill.heightAnchor.constraint(equalToConstant: 22).isActive = true
            row.addArrangedSubview(pill)
        }
        row.addArrangedSubview(UIView())
        return row
    }

    private func makeButton(_ title: String, filled: Bool, action: Selector, danger: Bool = false) -> UIButton {
        let b = UIButton(type: .custom)
        b.setTitle(title, for: .normal)
        b.titleLabel?.font = Theme.bold(17)
        b.layer.cornerRadius = 26
        b.heightAnchor.constraint(equalToConstant: 52).isActive = true
        if filled {
            b.backgroundColor = Theme.accent
            b.setTitleColor(.white, for: .normal)
        } else {
            b.backgroundColor = Theme.card
            b.setTitleColor(danger ? M3.danger : Theme.accent, for: .normal)
        }
        b.addTarget(self, action: action, for: .touchUpInside)
        return b
    }

    private func applyMode() {
        let register = mode.selectedSegmentIndex == 1
        confirmField.isHidden = !register
        passField.returnKeyType = register ? .next : .go
        actionButton.setTitle(register ? L("Tạo tài khoản") : L("Đăng nhập"), for: .normal)
        messageLabel.text = nil
    }

    private func setBusy(_ on: Bool) {
        busy = on
        on ? spinner.startAnimating() : spinner.stopAnimating()
        view.isUserInteractionEnabled = !on
    }

    private func show(_ text: String?, error: Bool = true) {
        messageLabel.text = text
        messageLabel.textColor = error ? M3.danger : Theme.secondaryText
    }

    @objc private func modeChanged() { applyMode() }

    @objc private func stateChanged() { if !busy { rebuild() } }

    @objc private func submit() {
        guard !busy else { return }
        view.endEditing(true)
        let register = mode.selectedSegmentIndex == 1
        let name = (userField.text ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        let pass = passField.text ?? ""
        if name.isEmpty || pass.isEmpty { show(L("Nhập tên đăng nhập và mật khẩu.")); return }
        if register && pass != (confirmField.text ?? "") { show(L("Hai lần nhập mật khẩu không khớp.")); return }
        setBusy(true)
        show(nil)
        MochyCloud.shared.authenticate(register: register, username: name, password: pass) { [weak self] error in
            guard let self = self else { return }
            self.setBusy(false)
            if let error = error { self.show(error) } else { self.rebuild() }
        }
    }

    @objc private func syncTapped() {
        guard !busy else { return }
        setBusy(true)
        MochyCloud.shared.syncNow { [weak self] _ in
            self?.setBusy(false)
            self?.rebuild()
        }
    }

    @objc private func pickAvatar() {
        guard UIImagePickerController.isSourceTypeAvailable(.photoLibrary) else { info(L("Không mở được thư viện ảnh.")); return }
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.allowsEditing = true   // cắt vuông ngay trong bộ chọn
        picker.delegate = self
        present(picker, animated: true)
    }

    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        let image = (info[.editedImage] as? UIImage) ?? (info[.originalImage] as? UIImage)
        picker.dismiss(animated: true)
        guard let picked = image else { return }

        // Nếu đang chọn ảnh bìa local account.
        if pendingLocalCoverIndex >= 0 {
            let index = pendingLocalCoverIndex
            pendingLocalCoverIndex = -1
            guard index < localAccounts.count else { return }
            if let data = picked.pngData(), let b64 = String(data: data, encoding: .utf8) {
                localAccounts[index].cover = b64
                saveLocalAccounts()
                rebuild()
                Toast.show(L("Đã đổi ảnh bìa"))
            }
            return
        }

        // Mặc định: upload avatar cloud.
        setBusy(true)
        MochyCloud.shared.uploadAvatar(picked) { [weak self] error in
            self?.setBusy(false)
            if let error = error { self?.info(error) }
            self?.rebuild()
        }
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true)
    }

    @objc private func removeAvatarTapped() {
        setBusy(true)
        MochyCloud.shared.removeAvatar { [weak self] error in
            self?.setBusy(false)
            if let error = error { self?.info(error) }
            self?.rebuild()
        }
    }


    @objc private func logoutTapped() {
        MochyCloud.shared.logout()
        rebuild()
    }

    @objc private func changePasswordTapped() {
        let alert = UIAlertController(title: L("Đổi mật khẩu"), message: nil, preferredStyle: .alert)
        alert.addTextField { $0.placeholder = L("Mật khẩu hiện tại"); $0.isSecureTextEntry = true }
        alert.addTextField { $0.placeholder = L("Mật khẩu mới (từ 6 ký tự)"); $0.isSecureTextEntry = true }
        alert.addAction(UIAlertAction(title: L("Huỷ"), style: .cancel))
        alert.addAction(UIAlertAction(title: L("Đổi"), style: .default) { [weak self, weak alert] _ in
            guard let self = self, let f = alert?.textFields else { return }
            self.setBusy(true)
            MochyCloud.shared.changePassword(old: f[0].text ?? "", new: f[1].text ?? "") { error in
                self.setBusy(false)
                self.info(error ?? L("Đã đổi mật khẩu."))
            }
        })
        present(alert, animated: true)
    }

    @objc private func deleteTapped() {
        DeleteDialogViewController.present(from: self, title: L("Xoá tài khoản MilYan?"),
                                           message: L("Dữ liệu trên máy chủ sẽ bị xoá vĩnh viễn. Dữ liệu trên máy này vẫn còn."),
                                           onConfirm: { [weak self] in
            self?.setBusy(true)
            MochyCloud.shared.deleteAccount { error in
                self?.setBusy(false)
                if let error = error { self?.info(error) } else { self?.rebuild() }
            }
        }, onCancel: nil)
    }

    private func info(_ text: String) {
        let a = UIAlertController(title: nil, message: text, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default))
        present(a, animated: true)
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if textField === userField { passField.becomeFirstResponder() }
        else if textField === passField && mode.selectedSegmentIndex == 1 { confirmField.becomeFirstResponder() }
        else { submit() }
        return true
    }
}
