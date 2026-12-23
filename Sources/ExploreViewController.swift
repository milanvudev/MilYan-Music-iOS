import UIKit

/// Nguồn cho tab Khám phá: toàn bộ bảng xếp hạng YouTube Music + nhiều thể loại/nhạc mới.
/// Cache theo ngày giống HomeFeed; mỗi kệ tới 30 bài.
final class ExploreFeed {
    static let shared = ExploreFeed()

    private(set) var shelves: [Shelf] = []
    private(set) var isLoading = false
    private(set) var lastError: String?

    private struct Cache: Codable {
        let day: String
        let shelves: [Shelf]
    }

    private init() {
        if let data = try? Data(contentsOf: cacheURL), let cache = try? JSONDecoder().decode(Cache.self, from: data) {
            shelves = cache.shelves
        }
    }

    private var cacheURL: URL {
        return Library.supportDirectory.appendingPathComponent("explore.json")
    }

    private static func dayString() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: Date())
    }

    private func cachedForToday() -> Bool {
        guard let data = try? Data(contentsOf: cacheURL),
              let cache = try? JSONDecoder().decode(Cache.self, from: data) else { return false }
        return cache.day == ExploreFeed.dayString() && !cache.shelves.isEmpty
    }

    func load(force: Bool, completion: @escaping () -> Void) {
        if isLoading { completion(); return }
        if !force && cachedForToday() {
            completion()
            return
        }
        isLoading = true
        lastError = nil
        if force { shelves = [] }

        var charts: [Shelf] = []
        var genreSongs: [Int: [Song]] = [:]
        var errors: [String] = []
        let lock = NSLock()
        func add(_ error: Error) { lock.lock(); errors.append(error.localizedDescription); lock.unlock() }
        let group = DispatchGroup()

        // Bảng xếp hạng: Việt Nam + toàn cầu (mỗi call trả nhiều kệ: top bài hát, thịnh hành, mới…).
        for form in [["selectedValues": ["VN"]] as [String: Any], nil as [String: Any]?] {
            group.enter()
            InnerTube.shared.browse("FEmusic_charts", formData: form) { result in
                if case .success(let found) = result {
                    lock.lock()
                    for shelf in found where shelf.songs.count >= 3 {
                        charts.append(Shelf(title: shelf.title, songs: Array(HomeFeed.cleanExplore(shelf.songs).prefix(30))))
                    }
                    lock.unlock()
                }
                group.leave()
            }
        }

        // Thể loại / tâm trạng — nhiều nhạc hơn trang chủ.
        let queries: [(query: String, title: String)] = [
            ("top hits mới nhất", L("Hits mới")),
            ("edm festival music", L("EDM")),
            ("hip hop rap hay", L("Hip-Hop")),
            ("r&b soul music", L("R&B")),
            ("jazz piano", L("Jazz")),
            ("classical music", L("Classical")),
            ("nhạc thiếu nhi", L("Thiếu nhi")),
            ("nhạc cổ truyền việt nam", L("Cổ truyền")),
            ("nhạc tết", L("Nhạc Tết")),
            ("reggaeton latin hits", L("Latin")),
            ("country music", L("Country")),
            ("indie alternative rock", L("Indie")),
            ("nhạc phim bollywood", L("Nhạc phim Ấn")),
            ("anime opening", L("Anime")),
            ("kpop ballad", L("K-pop Ballad")),
            ("workout gym music", L("Workout")),
            ("lofi chill", L("Lo-fi Chill")),
            ("phonk drift", L("Phonk"))
        ]

        var jobs: [(@escaping () -> Void) -> Void] = []
        for (i, entry) in queries.enumerated() {
            jobs.append { done in
                InnerTube.shared.search(entry.query) { result in
                    switch result {
                    case .success(let songs):
                        let ok = HomeFeed.cleanExplore(songs)
                        lock.lock(); genreSongs[i] = Array(ok.prefix(30)); lock.unlock()
                    case .failure(let error): add(error)
                    }
                    done()
                }
            }
        }

        var nextJob = 0
        var running = 0
        func pump() {
            while running < 4 && nextJob < jobs.count {
                running += 1
                let job = jobs[nextJob]
                nextJob += 1
                group.enter()
                job {
                    running -= 1
                    group.leave()
                    pump()
                }
            }
        }
        pump()

        group.notify(queue: .main) { [weak self] in
            guard let self = self else { return }
            self.isLoading = false
            var list = charts
            // Bỏ bài trùng giữa các kệ thể loại.
            var used = Set(list.flatMap { $0.songs.map { $0.videoId } })
            for (i, entry) in queries.enumerated() {
                let ok = (genreSongs[i] ?? []).filter { used.insert($0.videoId).inserted }
                if ok.count >= 3 { list.append(Shelf(title: entry.title, songs: ok)) }
            }
            if list.isEmpty {
                self.lastError = errors.first ?? L("Không tải được. Kéo xuống để thử lại.")
            } else {
                self.shelves = list
                let cache = Cache(day: ExploreFeed.dayString(), shelves: list)
                if let data = try? JSONEncoder().encode(cache) {
                    try? data.write(to: self.cacheURL, options: .atomic)
                }
            }
            completion()
        }
    }
}

/// Tab "Khám phá": toàn bộ nhạc khám phá — kệ gợi ý của HomeFeed (Vì bạn nghe, Hot TikTok,
/// charts, thể loại) + kệ riêng của ExploreFeed (BXH VN/toàn cầu + 19 thể loại), gộp khử trùng.
final class ExploreViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private enum Section {
        /// Hàng chip tâm trạng chọn nhanh — đầu trang Khám phá.
        case moodChips
        /// Kệ thẻ mood/thể loại (dùng chung cache với trang chủ).
        case moodGroup(MoodGroup)
        case shelf(Shelf)
    }

    private let tableView = UITableView(frame: .zero, style: .grouped)
    private let statusLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: Theme.spinnerStyle())
    private var moodGroups: [MoodGroup] = []
    private var moodsRequested = false
    private var sections: [Section] = []

    /// Gộp kệ từ cả hai feed, bỏ trùng tiêu đề (feed cá nhân lên trước), mood lên đầu.
    private var allShelves: [Shelf] {
        var seen = Set<String>()
        var out: [Shelf] = []
        for shelf in HomeFeed.shared.shelves + ExploreFeed.shared.shelves
        where seen.insert(shelf.title).inserted {
            out.append(shelf)
        }
        return out
    }

    private func rebuildSections() {
        var list: [Section] = []
        if !moodGroups.flattenedMoodEntries().isEmpty { list.append(.moodChips) }
        for g in moodGroups.prefix(3) { list.append(.moodGroup(g)) }
        for shelf in allShelves { list.append(.shelf(shelf)) }
        sections = list
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = L("Khám phá")
        view.backgroundColor = Theme.background

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = Theme.background
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(ShelfCell.self, forCellReuseIdentifier: ShelfCell.reuseId)
        tableView.register(MoodChipsCell.self, forCellReuseIdentifier: MoodChipsCell.reuseId)
        tableView.register(MoodShelfCell.self, forCellReuseIdentifier: MoodShelfCell.reuseId)
        tableView.separatorStyle = .none
        tableView.allowsSelection = false
        tableView.tableFooterView = UIView()
        tableView.estimatedSectionHeaderHeight = 0
        tableView.estimatedSectionFooterHeight = 0
        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pulledToRefresh(_:)), for: .valueChanged)
        tableView.refreshControl = refresh
        view.addSubview(tableView)

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.numberOfLines = 0
        statusLabel.textAlignment = .center
        statusLabel.font = Theme.regular(15)
        statusLabel.textColor = Theme.secondaryText
        view.addSubview(statusLabel)
        spinner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(spinner)

        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            statusLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            statusLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 24),
            statusLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 32),
            statusLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -32),
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.bottomAnchor.constraint(equalTo: statusLabel.topAnchor, constant: -12)
        ])
        // Mood & thể loại: cache chung với trang chủ; trống thì tải một lần.
        moodGroups = MoodCache.load()
        rebuildSections()
        loadMoods()
        load(force: false)
        // HomeFeed cũng nạp ở đây (cache chung theo ngày) để tab Khám phá đủ nội dung
        // kể cả khi người dùng chưa từng mở tab Trang chủ.
        HomeFeed.shared.load(force: false) { [weak self] in
            self?.rebuildSections()
            self?.tableView.reloadData()
        }
    }

    /// Mood dùng chung cache UserDefaults với trang chủ — chỉ gọi mạng khi cache trống.
    private func loadMoods() {
        guard !moodsRequested, moodGroups.isEmpty else { return }
        moodsRequested = true
        InnerTube.shared.moodsAndGenres { [weak self] result in
            guard let self = self, case .success(let groups) = result else { return }
            MoodCache.save(groups)
            self.moodGroups = groups
            self.rebuildSections()
            if !self.tableView.isDragging && !self.tableView.isDecelerating {
                self.tableView.reloadData()
            }
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tableView.reloadData()
    }

    private func load(force: Bool) {
        if ExploreFeed.shared.shelves.isEmpty && HomeFeed.shared.shelves.isEmpty {
            spinner.startAnimating()
            statusLabel.text = L("Đang tải nhạc khám phá…")
        }
        if force { HomeFeed.shared.load(force: true) { [weak self] in self?.tableView.reloadData() } }
        ExploreFeed.shared.load(force: force) { [weak self] in
            guard let self = self else { return }
            self.tableView.refreshControl?.endRefreshing()
            self.spinner.stopAnimating()
            self.rebuildSections()
            self.tableView.reloadData()
            if self.allShelves.isEmpty {
                let feed = ExploreFeed.shared
                self.statusLabel.text = feed.lastError ?? L("Chưa có nội dung. Kéo xuống để tải.")
            } else {
                self.statusLabel.text = nil
            }
        }
    }

    @objc private func pulledToRefresh(_ sender: UIRefreshControl) {
        load(force: true)
    }

    // MARK: - Bảng

    func numberOfSections(in tableView: UITableView) -> Int {
        return sections.count
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return 1
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        switch sections[indexPath.section] {
        case .moodChips:
            return MoodChipCell.height + 14
        case .moodGroup:
            return MoodCardCell.size.height + 14
        case .shelf:
            return SongCardCell.size.height + 8
        }
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        switch sections[section] {
        case .moodChips: return 0.01
        case .moodGroup, .shelf: return 48
        }
    }

    func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat { return 0.01 }

    func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? { return UIView() }

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        let title: String
        switch sections[section] {
        case .moodChips: return UIView()
        case .moodGroup(let g): title = g.title.isEmpty ? L("Tâm trạng & thể loại") : g.title
        case .shelf(let s): title = s.title
        }
        let container = UIView()
        container.backgroundColor = Theme.background
        let label = UILabel()
        label.font = UIStyle.appleMusic ? Theme.bold(20) : Theme.heavy(22)
        label.textColor = Theme.primaryText
        label.text = title
        label.frame = CGRect(x: 16, y: 12, width: tableView.bounds.width - 32, height: 28)
        label.autoresizingMask = [.flexibleWidth]
        container.addSubview(label)
        return container
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch sections[indexPath.section] {
        case .moodChips:
            let cell = tableView.dequeueReusableCell(withIdentifier: MoodChipsCell.reuseId, for: indexPath) as! MoodChipsCell
            cell.configure(items: moodGroups.flattenedMoodEntries())
            cell.onSelect = { [weak self] entry in
                guard let self = self else { return }
                self.navigationController?.pushViewController(
                    MoodViewController(title: entry.title, browseId: entry.browseId, params: entry.params),
                    animated: true)
            }
            return cell
        case .moodGroup(let group):
            let cell = tableView.dequeueReusableCell(withIdentifier: MoodShelfCell.reuseId, for: indexPath) as! MoodShelfCell
            cell.configure(items: group.items.map { $0.entry })
            cell.onSelect = { [weak self] entry in
                guard let self = self else { return }
                self.navigationController?.pushViewController(
                    MoodViewController(title: entry.title, browseId: entry.browseId, params: entry.params),
                    animated: true)
            }
            return cell
        case .shelf(let shelf):
            let cell = tableView.dequeueReusableCell(withIdentifier: ShelfCell.reuseId, for: indexPath) as! ShelfCell
            cell.configure(songs: shelf.songs)
            cell.onSelect = { index in
                PlayerEngine.shared.play(queue: shelf.songs, index: index)
            }
            return cell
        }
    }
}
