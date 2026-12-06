import UIKit

/// Tab "Hồ sơ" (góc phải thanh tab, kiểu tab "You" của Apple Music):
/// danh tính app + lối tắt thư viện + nút Cài đặt (icon bánh răng) mở màn cài đặt.
final class ProfileViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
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
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tableView.reloadData()
    }

    @objc private func reload() {
        tableView.reloadData()
    }

    // MARK: - Đầu trang: avatar + tên + phiên bản

    private func makeHeader() -> UIView {
        let width = UIScreen.main.bounds.width
        let header = UIView(frame: CGRect(x: 0, y: 0, width: width, height: 96))
        header.backgroundColor = Theme.groupedBackground

        // Vòng tròn avatar màu nhấn với glyph người trắng.
        let avatar = UIView(frame: CGRect(x: 16, y: 10, width: 76, height: 76))
        avatar.backgroundColor = Theme.accent
        avatar.layer.cornerRadius = 38
        avatar.clipsToBounds = true
        let glyph = UIImageView(image: Icons.person(44))
        glyph.tintColor = .white
        glyph.contentMode = .scaleAspectFit
        glyph.frame = avatar.bounds.insetBy(dx: 14, dy: 14)
        avatar.addSubview(glyph)
        header.addSubview(avatar)

        let name = UILabel()
        name.text = "MilYan"
        name.font = Theme.heavy(24)
        name.textColor = Theme.primaryText
        name.sizeToFit()
        name.frame = CGRect(x: 104, y: 26, width: name.bounds.width, height: name.bounds.height)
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

    private func push(_ vc: UIViewController) {
        navigationController?.pushViewController(vc, animated: true)
    }
}
