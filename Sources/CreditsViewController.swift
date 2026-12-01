import UIKit

/// Đầu trang Credit: logo app trên nền gradient, phiên bản, và các nút kính dẫn tới trang của nhà phát triển.
private final class CreditsHeaderView: UIView {
    var onMilan: (() -> Void)?
    var onMinh: (() -> Void)?

    private let gradient = GradientView()
    private let logo = UIImageView()
    private let nameLabel = UILabel()
    private let versionLabel = UILabel()
    private let milanButton = GlassPillButton(type: .custom)
    private let minhButton = GlassPillButton(type: .custom)

    override init(frame: CGRect) {
        super.init(frame: frame)
        gradient.gradientLayer.colors = [Theme.accent.cgColor,
                                         UIColor(red: 0.55, green: 0.35, blue: 1.0, alpha: 1).cgColor,
                                         UIColor(red: 1.0, green: 0.35, blue: 0.6, alpha: 1).cgColor]
        gradient.gradientLayer.locations = [0, 0.55, 1]
        gradient.gradientLayer.startPoint = CGPoint(x: 0, y: 0)
        gradient.gradientLayer.endPoint = CGPoint(x: 1, y: 1)
        addSubview(gradient)

        logo.image = UIImage(named: "MilYanLogo")?.withRenderingMode(.alwaysTemplate)
        logo.tintColor = UIColor.white.withAlphaComponent(0.95)
        logo.contentMode = .scaleAspectFit
        addSubview(logo)

        nameLabel.text = "MilYan"
        nameLabel.font = Theme.heavy(30)
        nameLabel.textColor = .white
        addSubview(nameLabel)

        versionLabel.font = Theme.bold(14)
        versionLabel.textColor = UIColor.white.withAlphaComponent(0.85)
        versionLabel.text = Lf("Phiên bản %@ (%@)", AppInfo.version, "\(AppInfo.build)")
        addSubview(versionLabel)

        for (button, title, action) in [(milanButton, "MilanVu", #selector(milanTapped)),
                                        (minhButton, "Minhhozhang", #selector(minhTapped))] {
            button.setTitle("  " + title + "  ", for: .normal)
            button.setTitleColor(.white, for: .normal)
            button.tintColor = .white
            button.titleLabel?.font = Theme.bold(15)
            button.addTarget(self, action: action, for: .touchUpInside)
            addSubview(button)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) chưa được hỗ trợ") }

    override func layoutSubviews() {
        super.layoutSubviews()
        gradient.frame = bounds
        logo.frame = CGRect(x: 22, y: 18, width: 58, height: 58)
        nameLabel.frame = CGRect(x: 92, y: 20, width: bounds.width - 114, height: 32)
        versionLabel.frame = CGRect(x: 92, y: 52, width: bounds.width - 114, height: 20)
        let w: CGFloat = 150, h: CGFloat = 40, gap: CGFloat = 12
        let total = w * 2 + gap
        milanButton.frame = CGRect(x: (bounds.width - total) / 2, y: bounds.height - h - 22, width: w, height: h)
        minhButton.frame = CGRect(x: milanButton.frame.maxX + gap, y: milanButton.frame.minY, width: w, height: h)
    }

    @objc private func milanTapped() { onMilan?() }
    @objc private func minhTapped() { onMinh?() }
}

/// Trang "Credit và giấy phép": ghi công dự án gốc và những người phát triển MilYan, giấy phép GPL-3.0, mã nguồn.
final class CreditsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private struct Item {
        let title: String
        let detail: String
        let url: String?
    }

    private struct Block {
        let title: String
        let footer: String?
        let items: [Item]
    }

    private let blocks: [Block] = [
        Block(title: L("Dự án gốc"),
              footer: L("MilYan là bản viết lại bằng Swift/UIKit cho iOS 12 trở lên, dựa trên ý tưởng, cách gọi YouTube Music, bộ thông số client và thiết kế giao diện của Mochy Music. Ported from Mochy Music."),
              items: [Item(title: "Mochy Music", detail: "realidkroo", url: "https://github.com/realidkroo/mochy-music")]),
        Block(title: L("Phát triển MilYan"),
              footer: nil,
              items: [Item(title: "MilanVu", detail: "github.com/milanvudev", url: "https://github.com/milanvudev"),
                      Item(title: "Minhhozhang", detail: "git.jbjflab.top/Minhhozhang", url: "https://git.jbjflab.top/Minhhozhang")]),
        Block(title: L("Nguồn bên thứ ba"),
              footer: L("App kết nối tới các dịch vụ công khai sau để tìm kiếm, phát nhạc và lấy lời bài hát. MilYan không lưu trữ hay phân phối nội dung của họ."),
              items: [
                Item(title: "YouTube Music", detail: L("Tìm kiếm & phát"), url: "https://music.youtube.com"),
                Item(title: "Deezer", detail: L("Tìm kiếm & phát"), url: "https://www.deezer.com"),
                Item(title: "Tidal", detail: L("Tìm kiếm & phát"), url: "https://tidal.com"),
                Item(title: "Spotify", detail: L("Catalog"), url: "https://www.spotify.com"),
                Item(title: "Apple Music", detail: L("Lời bài hát"), url: "https://music.apple.com"),
                Item(title: "LRCLIB", detail: "lyricsfile", url: "https://lrclib.net"),
                Item(title: "Musixmatch", detail: L("Lời bài hát"), url: "https://www.musixmatch.com"),
                Item(title: "NetEase", detail: "music.163.com", url: "https://music.163.com"),
                Item(title: "QQ Music", detail: "y.qq.com", url: "https://y.qq.com"),
                Item(title: "KuGou", detail: "kugou.com", url: "https://www.kugou.com"),
                Item(title: "Genius", detail: L("Lời bài hát"), url: "https://genius.com"),
                Item(title: "Last.fm", detail: L("Gợi ý & thống kê"), url: "https://www.last.fm")
              ]),
        Block(title: L("Giấy phép và mã nguồn"),
              footer: L("MilYan giữ giấy phép GPL-3.0 của dự án gốc. Nếu bạn phát hành bản chỉnh sửa, hãy giữ các ghi công này và công khai mã nguồn."),
              items: [Item(title: "GPL-3.0", detail: L("Toàn văn giấy phép"), url: "https://www.gnu.org/licenses/gpl-3.0.html"),
                      Item(title: L("Mã nguồn MilYan"), detail: "GitHub", url: UpdateConfig.repoPage)]),
        Block(title: L("Lưu ý"),
              footer: L("MilYan là dự án không chính thức, không liên kết với YouTube, Google, Apple hay dịch vụ nào nó kết nối tới. App không lưu trữ hay phân phối nhạc."),
              items: [])
    ]

    private let tableView = UITableView(frame: .zero, style: .grouped)
    private let header = CreditsHeaderView()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = L("Credit và giấy phép")
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = Theme.groupedBackground
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = Theme.groupedBackground
        tableView.separatorColor = Theme.separator
        tableView.dataSource = self
        tableView.delegate = self
        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        header.onMilan = { [weak self] in self?.open("https://github.com/milanvudev") }
        header.onMinh = { [weak self] in self?.open("https://git.jbjflab.top/Minhhozhang") }
        header.frame = CGRect(x: 0, y: 0, width: 320, height: 200)
        tableView.tableHeaderView = header
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = tableView.bounds.width
        if header.frame.width != width {
            header.frame = CGRect(x: 0, y: 0, width: width, height: 200)
            tableView.tableHeaderView = header
        }
    }

    private func open(_ string: String) {
        guard let url = URL(string: string), url.scheme?.lowercased() == "https" else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        return blocks.count
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return blocks[section].items.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return blocks[section].title
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        return blocks[section].footer
    }

    func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        (view as? UITableViewHeaderFooterView)?.textLabel?.textColor = Theme.secondaryText
    }

    func tableView(_ tableView: UITableView, willDisplayFooterView view: UIView, forSection section: Int) {
        (view as? UITableViewHeaderFooterView)?.textLabel?.textColor = Theme.secondaryText
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = blocks[indexPath.section].items[indexPath.row]
        let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
        cell.textLabel?.text = item.title
        cell.detailTextLabel?.text = item.detail
        cell.accessoryType = item.url != nil ? .disclosureIndicator : .none
        cell.selectionStyle = item.url != nil ? .default : .none
        Theme.style(cell: cell, grouped: true)
        // Bo góc và thêm màu nền nhẹ cho mỗi card
        cell.contentView.backgroundColor = Theme.groupedBackground
        cell.contentView.layer.cornerRadius = 12
        cell.contentView.layer.masksToBounds = true
        cell.contentView.layer.borderWidth = 1
        cell.contentView.layer.borderColor = Theme.separator.cgColor
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let item = blocks[indexPath.section].items[indexPath.row]
        guard let string = item.url else { return }
        open(string)
    }
}
