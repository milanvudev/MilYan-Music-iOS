import UIKit

/// Thẻ vuông trong một hàng ngang: ảnh bìa + tên + nghệ sĩ.
final class SongCardCell: UICollectionViewCell {
    static let reuseId = "SongCardCell"
    static let size = CGSize(width: 142, height: 200)

    private let art = UIImageView()
    private let titleLabel = UILabel()
    private let artistLabel = UILabel()
    private var representedURL: URL?

    override init(frame: CGRect) {
        super.init(frame: frame)
        art.translatesAutoresizingMaskIntoConstraints = false
        art.contentMode = .scaleAspectFill
        art.clipsToBounds = true
        art.layer.cornerRadius = UIStyle.appleMusic ? Theme.Radius.card : (Mat.active ? 24 : 14)
        art.backgroundColor = Theme.placeholder
        contentView.addSubview(art)
        titleLabel.font = UIStyle.appleMusic ? Theme.semibold(15) : Theme.bold(14)
        titleLabel.textColor = Theme.primaryText
        artistLabel.font = Theme.regular(13)
        artistLabel.textColor = Theme.secondaryText
        let stack = UIStackView(arrangedSubviews: [titleLabel, artistLabel])
        stack.axis = .vertical
        stack.spacing = 1
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            art.topAnchor.constraint(equalTo: contentView.topAnchor),
            art.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            art.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            art.heightAnchor.constraint(equalTo: art.widthAnchor),
            stack.topAnchor.constraint(equalTo: art.bottomAnchor, constant: 8),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
        ])
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        representedURL = nil
        art.image = nil
    }

    func configure(song: Song) {
        titleLabel.text = song.title
        artistLabel.text = song.artist
        representedURL = song.thumbnailURL
        art.image = nil
        if let url = song.thumbnailURL {
            ImageLoader.shared.load(url) { [weak self] image in
                guard let self = self, self.representedURL == url else { return }
                self.art.alpha = 0
                self.art.image = image
                UIView.animate(withDuration: 0.3) { self.art.alpha = 1 }
            }
        }
    }

    override var isHighlighted: Bool {
        didSet {
            let pressed = isHighlighted
            UIView.animate(withDuration: 0.25, delay: 0, usingSpringWithDamping: 0.6, initialSpringVelocity: 4,
                           options: [.allowUserInteraction, .beginFromCurrentState], animations: {
                self.transform = pressed ? CGAffineTransform(scaleX: 0.94, y: 0.94) : CGAffineTransform.identity
            }, completion: nil)
        }
    }
}

/// Một dòng của bảng chứa hàng ngang bài hát.
final class ShelfCell: UITableViewCell, UICollectionViewDataSource, UICollectionViewDelegate {
    static let reuseId = "ShelfCell"

    private let collectionView: UICollectionView
    private var songs: [Song] = []
    var onSelect: ((Int) -> Void)?
    var onMore: ((Song, UIView) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = SongCardCell.size
        layout.minimumLineSpacing = 14
        layout.sectionInset = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 16)
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = Theme.background
        selectionStyle = .none
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.backgroundColor = Theme.background
        collectionView.showsHorizontalScrollIndicator = false
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(SongCardCell.self, forCellWithReuseIdentifier: SongCardCell.reuseId)
        contentView.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: contentView.topAnchor),
            collectionView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            collectionView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
        ])
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(songs: [Song]) {
        self.songs = songs
        collectionView.setContentOffset(.zero, animated: false)
        collectionView.reloadData()
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return songs.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: SongCardCell.reuseId, for: indexPath) as! SongCardCell
        cell.configure(song: songs[indexPath.item])
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        Haptics.tap()
        onSelect?(indexPath.item)
    }
}

/// Thẻ nổi bật đầu trang chủ: ảnh lớn, nhãn gợi ý, tên bài và nút Phát.
final class HeroView: UIView {
    private let art = UIImageView()
    private let shade = GradientView()
    private let kickerLabel = UILabel()
    private let titleLabel = UILabel()
    private let artistLabel = UILabel()
    private let playButton = PressableButton(type: .custom)
    private var representedURL: URL?
    var onPlay: (() -> Void)?
    var onTap: (() -> Void)?
    /// Vuốt sang trái/phải để chuyển sang gợi ý khác (thẻ "Gợi ý hôm nay").
    var onSwipeLeft: (() -> Void)?
    var onSwipeRight: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 26
        clipsToBounds = true
        backgroundColor = Theme.placeholder

        art.contentMode = .scaleAspectFill
        art.clipsToBounds = true
        addSubview(art)
        shade.gradientLayer.colors = [UIColor(white: 0, alpha: 0.0).cgColor, UIColor(white: 0, alpha: 0.78).cgColor]
        shade.gradientLayer.locations = [0.35, 1.0]
        addSubview(shade)

        kickerLabel.font = UIFont.systemFont(ofSize: 12, weight: .heavy)
        kickerLabel.textColor = UIColor(white: 1, alpha: 0.78)
        titleLabel.font = Theme.heavy(28)
        titleLabel.textColor = UIColor.white
        titleLabel.numberOfLines = 2
        artistLabel.font = Theme.bold(16)
        artistLabel.textColor = UIColor(white: 1, alpha: 0.8)
        for label in [kickerLabel, titleLabel, artistLabel] { addSubview(label) }

        playButton.setTitle(L("  Phát"), for: .normal)
        playButton.setImage(Icons.play(16), for: .normal)
        playButton.tintColor = UIColor.black
        playButton.setTitleColor(UIColor.black, for: .normal)
        playButton.titleLabel?.font = Theme.bold(16)
        playButton.backgroundColor = UIColor.white
        playButton.layer.cornerRadius = 20
        playButton.addTarget(self, action: #selector(playTapped), for: .touchUpInside)
        addSubview(playButton)

        let tap = UITapGestureRecognizer(target: self, action: #selector(heroTapped))
        addGestureRecognizer(tap)
        let swipeL = UISwipeGestureRecognizer(target: self, action: #selector(swipedLeft))
        swipeL.direction = .left
        addGestureRecognizer(swipeL)
        let swipeR = UISwipeGestureRecognizer(target: self, action: #selector(swipedRight))
        swipeR.direction = .right
        addGestureRecognizer(swipeR)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func playTapped() {
        Haptics.tap()
        onPlay?()
    }

    @objc private func heroTapped() {
        Haptics.tap()
        onTap?()
    }

    @objc private func swipedLeft() {
        Haptics.tap()
        onSwipeLeft?()
    }

    @objc private func swipedRight() {
        Haptics.tap()
        onSwipeRight?()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        art.frame = bounds
        shade.frame = bounds
        let pad: CGFloat = 20
        let width = bounds.width - pad * 2
        playButton.frame = CGRect(x: pad, y: bounds.height - pad - 40, width: 112, height: 40)
        let artistSize = artistLabel.sizeThatFits(CGSize(width: width, height: 30))
        artistLabel.frame = CGRect(x: pad, y: playButton.frame.minY - 12 - artistSize.height, width: width, height: artistSize.height)
        let titleSize = titleLabel.sizeThatFits(CGSize(width: width, height: 80))
        titleLabel.frame = CGRect(x: pad, y: artistLabel.frame.minY - 2 - titleSize.height, width: width, height: titleSize.height)
        kickerLabel.frame = CGRect(x: pad, y: titleLabel.frame.minY - 6 - 16, width: width, height: 16)
    }

    func configure(song: Song, kicker: String) {
        kickerLabel.text = kicker
        titleLabel.text = song.title
        artistLabel.text = song.artist
        setNeedsLayout()
        let url = song.largeThumbnailURL
        if representedURL == url && art.image != nil { return }
        representedURL = url
        art.image = nil
        if let url = url {
            ImageLoader.shared.load(url) { [weak self] image in
                guard let self = self, self.representedURL == url else { return }
                UIView.transition(with: self.art, duration: 0.4, options: .transitionCrossDissolve, animations: {
                    self.art.image = image
                }, completion: nil)
            }
        }
    }
}

/// Tab "Trang chủ": thẻ gợi ý hôm nay, nghe gần đây, nhạc mới, bảng xếp hạng, "Vì bạn nghe …".
final class HomeViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let tableView = UITableView(frame: .zero, style: .grouped)
    private let headerContainer = UIView()
    private let hero = HeroView()
    private let searchBar = GlassPillButton(type: .custom)
    private let categoryButton = GlassCircleButton(icon: Icons.grid(24))
    private let statusLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: Theme.spinnerStyle())
    private var shelves: [Shelf] = []
    /// Kệ "Music Haptics": các bài trong thư viện/lịch sử có bản nhạc xúc giác của Apple.
    private var hapticsSongs: [Song] = []
    private var hapticsShelfRequested = false
    /// Vòng gợi ý cho thẻ "Gợi ý hôm nay" — vuốt để chuyển bài.
    private var heroPool: [(song: Song, kicker: String)] = []
    private var heroIndex = 0
    private var didAnimate = false

    @objc private func openAccount() {
        let vc = MochyAccountViewController()
        vc.navigationItem.rightBarButtonItem = UIBarButtonItem(title: L("Xong"), style: .done, target: self, action: #selector(closeAccount))
        let nav = GlassNavigationController(rootViewController: vc)
        Theme.style(navigationBar: nav.navigationBar)
        nav.view.backgroundColor = Theme.background
        present(nav, animated: true)
    }

    @objc private func closeAccount() {
        dismiss(animated: true)
    }

    /// Ô tìm kiếm to kiểu Spotify: mở màn tìm kiếm ngay trên trang chủ (không nhảy tab).
    @objc private func searchBarTapped() {
        Haptics.tap()
        let vc = SearchViewController()
        vc.title = L("Tìm kiếm")
        let nav = GlassNavigationController(rootViewController: vc)
        Theme.style(navigationBar: nav.navigationBar)
        nav.view.backgroundColor = Theme.background
        present(nav, animated: true)
    }

    /// Nút "Danh mục" ở góc trái sát mép: tấm kính liệt kê các danh sách đang có + thể loại nhạc.
    @objc private func openCategories() {
        Haptics.tap()
        let items = shelves.map { CategoryShelfItem(title: $0.title, image: $0.songs.first?.thumbnailURL) }
        CategorySheetViewController.present(from: self, shelfItems: items,
            onShelf: { [weak self] title in
                guard let self = self,
                      let i = self.shelves.firstIndex(where: { $0.title == title }) else { return }
                self.tableView.scrollToRow(at: IndexPath(row: 0, section: i), at: .top, animated: true)
            })
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = L("Trang chủ")
        let avatar = AccountAvatarButton()
        avatar.addTarget(self, action: #selector(openAccount), for: .touchUpInside)
        navigationItem.rightBarButtonItem = UIBarButtonItem(customView: avatar)
        // Nút "Danh mục" (4 ô) nằm sát mép trái màn hình, thay vị trí biểu tượng app cũ;
        // logo khởi động sẽ bay xuống đúng nút này.
        view.backgroundColor = Theme.background

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = Theme.background
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(ShelfCell.self, forCellReuseIdentifier: ShelfCell.reuseId)
        tableView.separatorStyle = .none
        tableView.allowsSelection = false
        tableView.tableFooterView = UIView()
        tableView.estimatedSectionHeaderHeight = 0
        tableView.estimatedSectionFooterHeight = 0
        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pulledToRefresh(_:)), for: .valueChanged)
        tableView.refreshControl = refresh
        // Chân trang: thẻ giữa màn hình gồm nút "Làm mới" + dòng credit.
        let footer = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 96))
        let card = UIView()
        card.backgroundColor = Theme.chip
        card.layer.cornerRadius = 22
        card.frame = CGRect(x: 24, y: 6, width: 272, height: 84)
        card.autoresizingMask = [.flexibleWidth, .flexibleLeftMargin, .flexibleRightMargin]
        footer.addSubview(card)
        let refreshBtn = UIButton(type: .system)
        refreshBtn.setTitle(L("Làm mới"), for: .normal)
        refreshBtn.setImage(Icons.sfsymbol("arrow.clockwise", size: 15), for: .normal)
        refreshBtn.titleLabel?.font = Theme.bold(15)
        refreshBtn.tintColor = Theme.accent
        refreshBtn.setTitleColor(Theme.accent, for: .normal)
        refreshBtn.backgroundColor = Theme.accent.withAlphaComponent(0.14)
        refreshBtn.layer.cornerRadius = 17
        refreshBtn.frame = CGRect(x: 16, y: 10, width: 240, height: 34)
        refreshBtn.autoresizingMask = [.flexibleWidth]
        refreshBtn.addTarget(self, action: #selector(footerRefreshTapped), for: .touchUpInside)
        let credit = UILabel()
        credit.text = "MilYan Music"
        credit.font = Theme.bold(12)
        credit.textColor = Theme.primaryText
        credit.textAlignment = .center
        credit.frame = CGRect(x: 16, y: 50, width: 240, height: 16)
        credit.autoresizingMask = [.flexibleWidth]
        let creditSub = UILabel()
        creditSub.text = L("Dựa trên Mochy Music (GPL-3.0) · milanvudev")
        creditSub.font = Theme.regular(11)
        creditSub.textColor = Theme.secondaryText
        creditSub.textAlignment = .center
        creditSub.frame = CGRect(x: 16, y: 64, width: 240, height: 14)
        creditSub.autoresizingMask = [.flexibleWidth]
        card.addSubview(refreshBtn)
        card.addSubview(credit)
        card.addSubview(creditSub)
        tableView.tableFooterView = footer
        view.addSubview(tableView)

        hero.onPlay = { [weak self] in self?.playHero() }
        hero.onTap = { [weak self] in self?.openTodayList() }
        hero.onSwipeLeft = { [weak self] in self?.heroStep(1) }
        hero.onSwipeRight = { [weak self] in self?.heroStep(-1) }
        headerContainer.addSubview(hero)
        headerContainer.frame = CGRect(x: 0, y: 0, width: 320, height: 1)

        // Ô tìm kiếm to kiểu Spotify, nổi trên đầu trang chủ.
        searchBar.setImage(Icons.search(20), for: .normal)
        searchBar.setTitle("  " + L("Tìm kiếm bài hát, nghệ sĩ…"), for: .normal)
        searchBar.tintColor = Theme.secondaryText
        searchBar.setTitleColor(Theme.secondaryText, for: .normal)
        searchBar.titleLabel?.font = Theme.regular(16)
        searchBar.contentHorizontalAlignment = .left
        searchBar.imageEdgeInsets = UIEdgeInsets(top: 0, left: 18, bottom: 0, right: 0)
        searchBar.titleEdgeInsets = UIEdgeInsets(top: 0, left: 6, bottom: 0, right: 0)
        searchBar.addTarget(self, action: #selector(searchBarTapped), for: .touchUpInside)
        headerContainer.addSubview(searchBar)

        // Nút "Danh mục" kính ở góc phải header, cạnh ô tìm kiếm.
        categoryButton.translatesAutoresizingMaskIntoConstraints = false
        categoryButton.addTarget(self, action: #selector(openCategories), for: .touchUpInside)
        categoryButton.alpha = SplashView.landing ? 0 : 1
        SplashView.targetView = categoryButton
        headerContainer.addSubview(categoryButton)

        // Chạm/kéo nhẹ trên nền như chạm mặt nước: toả các vòng gợn mờ.
        WaterRippleFX.attach(to: view)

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

        NotificationCenter.default.addObserver(self, selector: #selector(libraryChanged), name: .libraryChanged, object: nil)
        reload(animated: false)
        load(force: false)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutHeader()
    }

    private func layoutHeader() {
        let width = tableView.bounds.width
        guard width > 0 else { return }
        let showHero = !heroPool.isEmpty
        let heroHeight: CGFloat = showHero ? width * 0.95 : 0
        let height: CGFloat = showHero ? 64 + heroHeight + 8 : 62
        if headerContainer.frame.size.width != width || headerContainer.frame.size.height != height {
            headerContainer.frame = CGRect(x: 0, y: 0, width: width, height: height)
            tableView.tableHeaderView = headerContainer
        }
        searchBar.frame = CGRect(x: 16, y: 5, width: width - 32 - 54, height: 52)
        categoryButton.frame = CGRect(x: width - 16 - 46, y: 4, width: 46, height: 46)
        hero.isHidden = !showHero
        hero.frame = CGRect(x: 16, y: 64, width: width - 32, height: heroHeight)
    }

    private func load(force: Bool) {
        if HomeFeed.shared.shelves.isEmpty {
            spinner.startAnimating()
            statusLabel.text = L("Đang tìm nhạc mới cho bạn…")
        }
        HomeFeed.shared.load(force: force) { [weak self] in
            guard let self = self else { return }
            self.tableView.refreshControl?.endRefreshing()
            self.spinner.stopAnimating()
            self.reload(animated: true)
            NotificationCenter.default.post(name: .homeLoaded, object: nil)
        }
    }

    @objc private func pulledToRefresh(_ sender: UIRefreshControl) {
        load(force: true)
    }

    @objc private func footerRefreshTapped() {
        Haptics.tap()
        load(force: true)
    }

    @objc private func libraryChanged() {
        // Cập nhật hàng "Nghe gần đây" khi lịch sử đổi, nhưng không dựng lại cả trang khi đang cuộn.
        if !tableView.isDragging && !tableView.isDecelerating {
            reload(animated: false)
        }
    }

    private func reload(animated: Bool) {
        // Bỏ các hàng cá nhân hoá kiểu "Nghe gần đây", "Vì bạn nghe …", "Bạn đã nghe …".
        let hidden = ["vì bạn nghe", "bạn đã nghe", "nghe gần đây", "nghe lại", "because you", "listen again", "recently"]
        var list = HomeFeed.shared.shelves.filter { shelf in
            let t = shelf.title.lowercased()
            return !hidden.contains { t.contains($0) }
        }
        // "Bài hát đã nghe": luôn dựng mới từ lịch sử nghe — bài vừa phát xong hiện ngay đầu trang.
        let resumeTitle = L("Bài hát đã nghe")
        list.removeAll { $0.title == resumeTitle }
        var seenResume = Set<String>()
        var resumeSongs: [Song] = []
        for entry in Library.shared.history {
            if seenResume.insert(entry.song.videoId).inserted { resumeSongs.append(entry.song) }
            if resumeSongs.count >= 15 { break }
        }
        if resumeSongs.count >= 3 { list.insert(Shelf(title: resumeTitle, songs: resumeSongs), at: 0) }
        // Kệ Music Haptics: ngay sau "Đang nghe dở" khi đã lọc xong.
        if hapticsSongs.count >= 3 {
            list.insert(Shelf(title: L("Music Haptics"), songs: hapticsSongs), at: min(1, list.count))
        }
        shelves = list
        requestHapticsShelf()
        let pool = HomeFeed.shared.heroPool()
        let same = pool.count == heroPool.count && zip(pool, heroPool).allSatisfy { $0.song.videoId == $1.song.videoId }
        if !same {
            heroPool = pool
            heroIndex = 0
        }
        if !heroPool.isEmpty {
            heroIndex = min(heroIndex, heroPool.count - 1)
            let cur = heroPool[heroIndex]
            hero.configure(song: cur.song, kicker: cur.kicker)
        }
        if shelves.isEmpty {
            statusLabel.text = HomeFeed.shared.lastError ?? (HomeFeed.shared.isLoading ? L("Đang tìm nhạc mới cho bạn…") : L("Chưa có gợi ý. Kéo xuống để tải."))
        } else {
            statusLabel.text = nil
        }
        layoutHeader()
        tableView.reloadData()
        if animated && !didAnimate && !shelves.isEmpty {
            didAnimate = true
            tableView.animateRowsIn()
        }
    }

    /// Lọc nền một lần mỗi phiên: gộp lịch sử + yêu thích + đã tải + playlist làm ứng viên,
    /// hỏi Apple bài nào có bản nhạc xúc giác rồi hiện thành kệ riêng.
    private func requestHapticsShelf() {
        guard !hapticsShelfRequested, AppleHaptics.managerAvailable else { return }
        hapticsShelfRequested = true
        var candidates: [Song] = []
        var seen = Set<String>()
        for entry in Library.shared.history where seen.insert(entry.song.videoId).inserted {
            candidates.append(entry.song)
        }
        for song in Library.shared.liked + Library.shared.downloads
        where seen.insert(song.videoId).inserted {
            candidates.append(song)
        }
        for playlist in Library.shared.playlists {
            for song in playlist.songs where seen.insert(song.videoId).inserted {
                candidates.append(song)
            }
        }
        guard !candidates.isEmpty else { return }
        AppleHaptics.supportedSongs(from: candidates, limit: 80) { [weak self] found in
            guard let self = self else { return }
            self.hapticsSongs = Array(found.prefix(30))
            if !self.tableView.isDragging && !self.tableView.isDecelerating {
                self.reload(animated: false)
            }
        }
    }

    /// Vuốt thẻ gợi ý: chuyển sang bài kế/trước trong pool, có animation trượt+mờ.
    private func heroStep(_ delta: Int) {
        guard heroPool.count > 1 else { return }
        heroIndex = (heroIndex + delta + heroPool.count) % heroPool.count
        let cur = heroPool[heroIndex]
        let forward = delta > 0
        // Bài cũ trượt ra theo hướng vuốt, bài mới trượt vào từ phía đối diện.
        UIView.animate(withDuration: 0.16, delay: 0, options: [.curveEaseIn], animations: {
            self.hero.transform = CGAffineTransform(translationX: (forward ? -1 : 1) * 40, y: 0)
            self.hero.alpha = 0
        }, completion: { _ in
            self.hero.configure(song: cur.song, kicker: cur.kicker)
            self.hero.transform = CGAffineTransform(translationX: (forward ? 1 : -1) * 40, y: 0)
            UIView.animate(withDuration: 0.34, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0, options: [], animations: {
                self.hero.transform = .identity
                self.hero.alpha = 1
            }, completion: nil)
        })
    }

    private func playHero() {
        guard !heroPool.isEmpty else { return }
        let cur = heroPool[heroIndex]
        // Phát cả pool gợi ý, bắt đầu từ bài đang hiện trên thẻ.
        let songs = heroPool.map { $0.song }
        let index = songs.firstIndex { $0.videoId == cur.song.videoId } ?? 0
        PlayerEngine.shared.play(queue: songs, index: index)
    }

    /// Gợi ý hôm nay click được: hiện list bài nổi bật/bài yêu thích trong ngày + tác giả.
    private func openTodayList() {
        guard let hero = HomeFeed.shared.heroSong() else { return }
        Haptics.tap()
        var songs: [Song] = []
        var artists: [String] = []
        // Gộp từ tất cả shelves để có list đầy đủ.
        for shelf in HomeFeed.shared.shelves {
            for song in shelf.songs {
                if !songs.contains(where: { $0.videoId == song.videoId }) {
                    songs.append(song)
                }
                if !artists.contains(song.artist) {
                    artists.append(song.artist)
                }
            }
        }
        let vc = SongListViewController(title: L("Gợi ý hôm nay"), songs: songs, artists: artists)
        navigationController?.pushViewController(vc, animated: true)
    }

    // MARK: - Bảng

    func numberOfSections(in tableView: UITableView) -> Int {
        return shelves.count
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return 1
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        return SongCardCell.size.height + 8
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        return 48
    }

    func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat { return 0.01 }

    func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? { return UIView() }

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        let container = UIView()
        container.backgroundColor = Theme.background
        let label = UILabel()
        label.font = UIStyle.appleMusic ? Theme.bold(20) : Theme.heavy(22)
        label.textColor = Theme.primaryText
        label.text = shelves[section].title
        label.frame = CGRect(x: 16, y: 12, width: tableView.bounds.width - 32, height: 28)
        label.autoresizingMask = [.flexibleWidth]
        container.addSubview(label)
        return container
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: ShelfCell.reuseId, for: indexPath) as! ShelfCell
        let songs = shelves[indexPath.section].songs
        cell.configure(songs: songs)
        cell.onSelect = { index in
            PlayerEngine.shared.play(queue: songs, index: index)
        }
        return cell
    }
}
