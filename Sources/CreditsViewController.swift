import UIKit

/// Đầu trang Credit: logo app + tên + phiên bản + tagline + hai nút liên kết phẳng.
private final class CreditsHeaderView: UIView {
    var onMilan: (() -> Void)?
    var onMinh: (() -> Void)?

    private let logo = UIImageView()
    private let nameLabel = UILabel()
    private let versionPill = UILabel()
    private let taglineLabel = UILabel()
    private let milanButton = UIButton(type: .system)
    private let minhButton = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)

        logo.image = UIImage(named: "MilYanLogo")
        logo.contentMode = .scaleAspectFit
        logo.layer.cornerRadius = 22
        logo.clipsToBounds = true
        logo.backgroundColor = Theme.placeholder
        addSubview(logo)

        nameLabel.text = "MilYan"
        nameLabel.font = Theme.heavy(28)
        nameLabel.textColor = Theme.primaryText
        addSubview(nameLabel)

        versionPill.font = Theme.semibold(13)
        versionPill.textColor = Theme.secondaryText
        versionPill.backgroundColor = Theme.chip
        versionPill.layer.cornerRadius = 11
        versionPill.textAlignment = .center
        versionPill.text = Lf("v%@ (%@)", AppInfo.version, "\(AppInfo.build)")
        addSubview(versionPill)

        taglineLabel.text = L("Nghe nhạc YouTube Music trên iOS")
        taglineLabel.font = Theme.regular(14)
        taglineLabel.textColor = Theme.secondaryText
        addSubview(taglineLabel)

        for (button, title, action) in [(milanButton, "MilanVu", #selector(milanTapped)),
                                        (minhButton, "Minhhozhang", #selector(minhTapped))] {
            button.setTitle(title, for: .normal)
            button.setTitleColor(Theme.accent, for: .normal)
            button.titleLabel?.font = Theme.semibold(15)
            button.backgroundColor = Theme.chip
            button.layer.cornerRadius = 18
            button.contentEdgeInsets = UIEdgeInsets(top: 8, left: 18, bottom: 8, right: 18)
            button.addTarget(self, action: action, for: .touchUpInside)
            addSubview(button)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) chưa được hỗ trợ") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let cx = bounds.midX
        logo.frame = CGRect(x: cx - 42, y: 26, width: 84, height: 84)
        let nameSize = nameLabel.sizeThatFits(CGSize(width: bounds.width, height: 36))
        nameLabel.frame = CGRect(x: 0, y: logo.frame.maxY + 12, width: bounds.width, height: nameSize.height)
        let pillSize = versionPill.sizeThatFits(CGSize(width: bounds.width, height: 24))
        versionPill.frame = CGRect(x: cx - pillSize.width / 2 - 10, y: nameLabel.frame.maxY + 6,
                                   width: pillSize.width + 20, height: 22)
        taglineLabel.sizeToFit()
        taglineLabel.frame = CGRect(x: 0, y: versionPill.frame.maxY + 6, width: bounds.width, height: taglineLabel.bounds.height)
        let w: CGFloat = 150, h: CGFloat = 40, gap: CGFloat = 12
        let total = w * 2 + gap
        milanButton.frame = CGRect(x: (bounds.width - total) / 2, y: bounds.height - h - 20, width: w, height: h)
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
              items: [Item(title: "Mochy Music", detail: "realidkroo", url: "https://github.com/realidkroo/mochy-music"),
                      Item(title: "pucpucpuc", detail: "github.com/pucpucpuc", url: "https://github.com/pucpucpuc")]),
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
                Item(title: "AutoEq", detail: L("Hiệu chỉnh tai nghe (EQ)"), url: "https://github.com/jaakkopasanen/AutoEq"),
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
        header.frame = CGRect(x: 0, y: 0, width: 320, height: 272)
        tableView.tableHeaderView = header
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = tableView.bounds.width
        if header.frame.width != width {
            header.frame = CGRect(x: 0, y: 0, width: width, height: 272)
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

    /// Icon + màu cho từng dòng credit (kiểu hàng cài đặt iOS).
    private func iconInfo(for item: Item) -> (name: String, color: UIColor) {
        switch item.title {
        case "Mochy Music": return ("music.note", .systemRed)
        case "MilanVu", "Minhhozhang": return ("person.crop.rectangle", .systemBlue)
        case "pucpucpuc": return ("person.crop.circle", .systemOrange)
        case "YouTube Music": return ("play.rectangle.fill", .systemRed)
        case "Deezer": return ("waveform", .systemPurple)
        case "Tidal": return ("bolt.fill", .systemBlue)
        case "Spotify": return ("music.note", .systemGreen)
        case "Apple Music": return ("music.note.list", .systemPink)
        case "AutoEq": return ("slider.horizontal.3", .systemOrange)
        case "LRCLIB": return ("text.book.closed", .systemTeal)
        case "Musixmatch": return ("text.quote", .systemPurple)
        case "NetEase": return ("music.note.house", .systemRed)
        case "QQ Music": return ("message.fill", .systemGreen)
        case "KuGou": return ("headphones", .systemBlue)
        case "Genius": return ("text.badge.star", .systemYellow)
        case "Last.fm": return ("dot.radiowaves.left.and.right", .systemRed)
        case "GPL-3.0": return ("doc.text", .systemGray)
        default: return ("link", .systemGray)
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = blocks[indexPath.section].items[indexPath.row]
        let cell = UITableViewCell(style: .value1, reuseIdentifier: "credit")
        cell.textLabel?.text = item.title
        cell.detailTextLabel?.text = item.detail
        cell.accessoryType = item.url != nil ? .disclosureIndicator : .none
        cell.selectionStyle = item.url != nil ? .default : .none
        Theme.style(cell: cell, grouped: true)
        let icon = iconInfo(for: item)
        let image = Icons.sfsymbol(icon.name, size: 20) ?? Icons.music(20)
        cell.imageView?.image = image.withRenderingMode(.alwaysTemplate)
        cell.imageView?.tintColor = icon.color
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let item = blocks[indexPath.section].items[indexPath.row]
        guard let string = item.url else { return }
        open(string)
    }
}
