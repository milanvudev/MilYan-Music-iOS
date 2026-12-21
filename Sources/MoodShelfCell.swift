import UIKit

/// Thẻ mood/thể loại editorial: khối màu phẳng (không gradient, không bóng),
/// bo góc nhỏ, chữ trắng đậm — màu YouTube làm điểm nhấn duy nhất của tile.
final class MoodCardCell: UICollectionViewCell {
    static let reuseId = "MoodCardCell"
    static let size = CGSize(width: 148, height: 62)

    private let titleLabel = UILabel()
    private var entry: MoodEntry?

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 10
        layer.masksToBounds = true

        titleLabel.font = Theme.bold(16)
        titleLabel.textColor = .white
        titleLabel.numberOfLines = 2
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(titleLabel)
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            titleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            titleLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
        ])
    }

    required init?(coder aDecoder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(entry: MoodEntry) {
        self.entry = entry
        titleLabel.text = entry.title
        // Làm đậm màu gốc ~18% để chữ trắng đủ tương phản trên mọi tone YouTube trả về.
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        entry.uiColor.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        contentView.backgroundColor = UIColor(hue: h, saturation: min(s * 1.1, 1),
                                               brightness: max(b * 0.82, 0.3), alpha: 1)
    }
}

/// Chip tâm trạng nhỏ (viên thuốc màu) — hàng "chọn tâm trạng nhanh" trên đầu trang chủ.
final class MoodChipCell: UICollectionViewCell {
    static let reuseId = "MoodChipCell"
    static let height: CGFloat = 34

    private let label = UILabel()
    private var entry: MoodEntry?

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.font = Theme.semibold(14)
        label.textColor = .white
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(label)
        contentView.layer.cornerRadius = 17
        contentView.layer.masksToBounds = true
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            label.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),
            label.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
        ])
    }

    required init?(coder aDecoder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(entry: MoodEntry) {
        self.entry = entry
        label.text = entry.title
        contentView.backgroundColor = entry.uiColor
    }

    override var intrinsicContentSize: CGSize {
        let w = label.intrinsicContentSize.width + 28
        return CGSize(width: max(w, 60), height: MoodChipCell.height)
    }
}

/// Kệ ngang các chip mood — gộp mọi nhóm mood thành 1 hàng chọn nhanh.
final class MoodChipsCell: UITableViewCell, UICollectionViewDataSource, UICollectionViewDelegate, UICollectionViewDelegateFlowLayout {
    static let reuseId = "MoodChipsCell"

    private let collectionView: UICollectionView
    private var items: [MoodEntry] = []
    var onSelect: ((MoodEntry) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 8
        layout.sectionInset = UIEdgeInsets(top: 4, left: 20, bottom: 8, right: 20)
        layout.estimatedItemSize = CGSize(width: 80, height: MoodChipCell.height)
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = Theme.background
        selectionStyle = .none
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.backgroundColor = Theme.background
        collectionView.showsHorizontalScrollIndicator = false
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(MoodChipCell.self, forCellWithReuseIdentifier: MoodChipCell.reuseId)
        contentView.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: contentView.topAnchor),
            collectionView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            collectionView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
        ])
    }

    required init?(coder aDecoder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(items: [MoodEntry]) {
        self.items = items
        collectionView.reloadData()
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return items.count
    }

    func collectionView(_ collectionView: UICollectionView,
                        layout collectionViewLayout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        let title = items[indexPath.item].title
        let w = ceil(title.size(withAttributes: [.font: Theme.semibold(14)]).width) + 30
        return CGSize(width: min(max(w, 64), 220), height: MoodChipCell.height)
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: MoodChipCell.reuseId, for: indexPath) as! MoodChipCell
        cell.configure(entry: items[indexPath.item])
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        Haptics.tap()
        onSelect?(items[indexPath.item])
    }
}

/// Kệ ngang các thẻ mood của một nhóm (vd "Tâm trạng", "Thể loại").
final class MoodShelfCell: UITableViewCell, UICollectionViewDataSource, UICollectionViewDelegate {
    static let reuseId = "MoodShelfCell"

    private let collectionView: UICollectionView
    private var items: [MoodEntry] = []
    var onSelect: ((MoodEntry) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = MoodCardCell.size
        layout.minimumLineSpacing = 12
        layout.sectionInset = UIEdgeInsets(top: 2, left: 20, bottom: 6, right: 20)
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = Theme.background
        selectionStyle = .none
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.backgroundColor = Theme.background
        collectionView.showsHorizontalScrollIndicator = false
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(MoodCardCell.self, forCellWithReuseIdentifier: MoodCardCell.reuseId)
        contentView.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: contentView.topAnchor),
            collectionView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            collectionView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
        ])
    }

    required init?(coder aDecoder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(items: [MoodEntry]) {
        self.items = items
        collectionView.reloadData()
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return items.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: MoodCardCell.reuseId, for: indexPath) as! MoodCardCell
        cell.configure(entry: items[indexPath.item])
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        Haptics.tap()
        onSelect?(items[indexPath.item])
    }
}

/// Trang của một thẻ mood: các kệ bài hát YouTube Music trả về (giống trang
/// mood của SimpMusic — lưới kệ, mỗi kệ là một playlist/mix).
final class MoodViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let browseId: String
    private let params: String?
    private var titleText: String
    private var shelves: [Shelf] = []

    private let tableView = UITableView(frame: .zero, style: .grouped)
    private let spinner = UIActivityIndicatorView(style: Theme.spinnerStyle())
    private let statusLabel = UILabel()

    init(title: String, browseId: String, params: String?) {
        self.titleText = title
        self.browseId = browseId
        self.params = params
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder aDecoder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = titleText
        view.backgroundColor = Theme.background

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = Theme.background
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(ShelfCell.self, forCellReuseIdentifier: ShelfCell.reuseId)
        tableView.separatorStyle = .none
        tableView.allowsSelection = false
        tableView.sectionHeaderHeight = 48
        tableView.sectionFooterHeight = 0.01
        tableView.tableFooterView = UIView()
        view.addSubview(tableView)

        spinner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(spinner)
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.numberOfLines = 0
        statusLabel.textAlignment = .center
        statusLabel.font = Theme.regular(15)
        statusLabel.textColor = Theme.secondaryText
        view.addSubview(statusLabel)

        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            statusLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            statusLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            statusLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 32),
            statusLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -32)
        ])

        load()
    }

    private func load() {
        spinner.startAnimating()
        statusLabel.text = L("Đang tải…")
        InnerTube.shared.moodPage(browseId: browseId, params: params) { [weak self] result in
            guard let self = self else { return }
            self.spinner.stopAnimating()
            switch result {
            case .failure(let error):
                self.statusLabel.text = error.localizedDescription
            case .success(let page):
                if !page.title.isEmpty && page.title != self.titleText { self.title = page.title }
                self.shelves = page.shelves
                self.statusLabel.text = self.shelves.isEmpty ? L("Không có bài nào.") : nil
            }
            self.tableView.reloadData()
        }
    }

    func numberOfSections(in tableView: UITableView) -> Int { return shelves.count }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { return 1 }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        return SongCardCell.size.height + 8
    }

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        let shelf = shelves[section]
        let container = UIView()
        container.backgroundColor = Theme.background
        let label = UILabel()
        label.font = UIStyle.appleMusic ? Theme.bold(20) : Theme.heavy(22)
        label.textColor = Theme.primaryText
        label.text = shelf.title
        label.frame = CGRect(x: 20, y: 12, width: tableView.bounds.width - 120, height: 30)
        label.autoresizingMask = [.flexibleWidth]
        container.addSubview(label)
        let more = UIButton(type: .system)
        more.setTitle(L("Xem tất cả"), for: .normal)
        more.titleLabel?.font = Theme.semibold(14)
        more.tintColor = Theme.secondaryText
        more.frame = CGRect(x: tableView.bounds.width - 100, y: 8, width: 84, height: 32)
        more.autoresizingMask = [.flexibleLeftMargin]
        more.tag = section
        more.addTarget(self, action: #selector(moreTapped(_:)), for: .touchUpInside)
        container.addSubview(more)
        return container
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat { return 56 }
    func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat { return 0.01 }
    func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? { return UIView() }

    @objc private func moreTapped(_ sender: UIButton) {
        Haptics.tap()
        let shelf = shelves[sender.tag]
        navigationController?.pushViewController(
            SongListViewController(title: shelf.title, songs: shelf.songs, artists: []), animated: true)
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let shelf = shelves[indexPath.section]
        let cell = tableView.dequeueReusableCell(withIdentifier: ShelfCell.reuseId, for: indexPath) as! ShelfCell
        cell.configure(songs: shelf.songs)
        cell.onSelect = { index in
            PlayerEngine.shared.play(queue: shelf.songs, index: index)
        }
        cell.onDelete = nil
        return cell
    }
}
