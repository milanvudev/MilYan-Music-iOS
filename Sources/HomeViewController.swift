import UIKit

/// Thẻ vuông trong một hàng ngang: ảnh bìa + tên + nghệ sĩ.
final class SongCardCell: UICollectionViewCell {
    static let reuseId = "SongCardCell"
    /// Kệ bài kiểu Airy Glass: thẻ rộng 160pt, ảnh vuông 160 + nhãn bên dưới.
    static let size = CGSize(width: 160, height: 216)

    private let art = UIImageView()
    private let titleLabel = UILabel()
    private let artistLabel = UILabel()
    private var representedURL: URL?

    override init(frame: CGRect) {
        super.init(frame: frame)
        art.translatesAutoresizingMaskIntoConstraints = false
        art.contentMode = .scaleAspectFill
        art.clipsToBounds = true
        art.layer.cornerRadius = UIStyle.appleMusic ? Theme.Radius.card : (Mat.active ? 24 : Theme.Radius.card)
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

/// Thẻ nghệ sĩ trong hàng ngang: avatar tròn + tên.
final class ArtistCardCell: UICollectionViewCell {
    static let reuseId = "ArtistCardCell"
    static let size = CGSize(width: 88, height: 116)

    private let art = UIImageView()
    private let nameLabel = UILabel()
    private var representedURL: URL?

    override init(frame: CGRect) {
        super.init(frame: frame)
        art.translatesAutoresizingMaskIntoConstraints = false
        art.contentMode = .scaleAspectFill
        art.clipsToBounds = true
        art.backgroundColor = Theme.placeholder
        art.layer.cornerRadius = 34
        contentView.addSubview(art)
        nameLabel.font = UIStyle.appleMusic ? Theme.semibold(14) : Theme.bold(13)
        nameLabel.textColor = Theme.primaryText
        nameLabel.textAlignment = .center
        nameLabel.numberOfLines = 2
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(nameLabel)
        NSLayoutConstraint.activate([
            art.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 4),
            art.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            art.widthAnchor.constraint(equalToConstant: 68),
            art.heightAnchor.constraint(equalTo: art.widthAnchor),
            nameLabel.topAnchor.constraint(equalTo: art.bottomAnchor, constant: 8),
            nameLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 2),
            nameLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -2)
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

    func configure(name: String, imageURL: URL?) {
        nameLabel.text = name
        representedURL = imageURL
        art.image = nil
        guard let url = imageURL else { return }
        ImageLoader.shared.load(url) { [weak self] image in
            guard let self = self, self.representedURL == url else { return }
            self.art.alpha = 0
            self.art.image = image
            UIView.animate(withDuration: 0.3) { self.art.alpha = 1 }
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

/// Hàng ngang nghệ sĩ: avatar tròn, chạm mở trang nghệ sĩ.
final class ArtistShelfCell: UITableViewCell, UICollectionViewDataSource, UICollectionViewDelegate {
    static let reuseId = "ArtistShelfCell"

    private let collectionView: UICollectionView
    private var artists: [HomeViewController.RecentArtist] = []
    var onSelect: ((Int) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = ArtistCardCell.size
        layout.minimumLineSpacing = 12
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
        collectionView.register(ArtistCardCell.self, forCellWithReuseIdentifier: ArtistCardCell.reuseId)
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

    func configure(artists: [HomeViewController.RecentArtist]) {
        self.artists = artists
        collectionView.setContentOffset(.zero, animated: false)
        collectionView.reloadData()
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return artists.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: ArtistCardCell.reuseId, for: indexPath) as! ArtistCardCell
        let artist = artists[indexPath.item]
        cell.configure(name: artist.name, imageURL: ArtistAvatarCache.shared.photoURL(for: artist.name) ?? artist.thumb)
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        Haptics.tap()
        onSelect?(indexPath.item)
    }
}

/// Ảnh nghệ sĩ đã tải, lưu lâu dài (ảnh nghệ sĩ ít đổi): tên chuẩn hoá → URL ảnh.
final class ArtistAvatarCache {
    static let shared = ArtistAvatarCache()
    private static let key = "artist.avatars.v1"
    private var map: [String: String] = [:]
    private let lock = NSLock()

    private init() {
        if let raw = UserDefaults.standard.string(forKey: ArtistAvatarCache.key),
           let data = raw.data(using: .utf8),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            map = decoded
        }
    }

    private static func norm(_ name: String) -> String {
        return SongMatcher.normalize(name)
    }

    func photoURL(for name: String) -> URL? {
        lock.lock(); defer { lock.unlock() }
        return map[ArtistAvatarCache.norm(name)].flatMap { URL(string: $0) }
    }

    func learn(_ name: String, url: URL) {
        lock.lock()
        map[ArtistAvatarCache.norm(name)] = url.absoluteString
        let snapshot = map
        lock.unlock()
        if let data = try? JSONEncoder().encode(snapshot),
           let raw = String(data: data, encoding: .utf8) {
            UserDefaults.standard.set(raw, forKey: ArtistAvatarCache.key)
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
    /// Khi đặt, vuốt thẻ sang trái hiện nút "Xoá" (dùng cho kệ lịch sử nghe).
    var onDelete: ((Int) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = SongCardCell.size
        layout.minimumLineSpacing = 16
        layout.sectionInset = UIEdgeInsets(top: 0, left: 20, bottom: 0, right: 20)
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

    func collectionView(_ collectionView: UICollectionView,
                        trailingSwipeActionsForItemAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard onDelete != nil else { return nil }
        let action = UIContextualAction(style: .destructive, title: L("Xoá")) { [weak self] _, _, done in
            self?.onDelete?(indexPath.item)
            done(true)
        }
        let config = UISwipeActionsConfiguration(actions: [action])
        config.performsFirstActionWithFullSwipe = false
        return config
    }
}

/// Thẻ playlist trong kệ ngang: ảnh bìa + tên + số bài.
final class PlaylistCardCell: UICollectionViewCell {
    static let reuseId = "PlaylistCardCell"
    static let size = SongCardCell.size

    private let art = UIImageView()
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let plus = UIImageView(image: Icons.sfsymbol("plus", size: 34))
    private var representedURL: URL?

    override init(frame: CGRect) {
        super.init(frame: frame)
        art.translatesAutoresizingMaskIntoConstraints = false
        art.contentMode = .scaleAspectFill
        art.clipsToBounds = true
        art.layer.cornerRadius = UIStyle.appleMusic ? Theme.Radius.card : (Mat.active ? 24 : Theme.Radius.card)
        art.backgroundColor = Theme.placeholder
        plus.tintColor = Theme.secondaryText
        plus.contentMode = .scaleAspectFit
        plus.isHidden = true
        art.addSubview(plus)
        NSLayoutConstraint.activate([
            plus.centerXAnchor.constraint(equalTo: art.centerXAnchor),
            plus.centerYAnchor.constraint(equalTo: art.centerYAnchor)
        ])
        contentView.addSubview(art)
        titleLabel.font = UIStyle.appleMusic ? Theme.semibold(15) : Theme.bold(14)
        titleLabel.textColor = Theme.primaryText
        detailLabel.font = Theme.regular(13)
        detailLabel.textColor = Theme.secondaryText
        let stack = UIStackView(arrangedSubviews: [titleLabel, detailLabel])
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
        art.backgroundColor = Theme.placeholder
        art.layer.borderWidth = 0
        plus.isHidden = true
    }

    /// Ảnh bìa: ảnh tự đặt → ảnh dịch vụ → thumbnail bài đầu → màu trơn.
    func configure(playlist list: Playlist) {
        titleLabel.text = list.name
        detailLabel.text = Lf("%@ bài", list.songs.count)
        representedURL = list.songs.first?.thumbnailURL
        art.image = PlaylistCover.image(for: list) ?? MusicCover.image(for: list.cover)
        if art.image == nil {
            art.image = nil
            if let url = representedURL {
                ImageLoader.shared.load(url) { [weak self] image in
                    guard let self = self, self.representedURL == url else { return }
                    self.art.image = image
                }
            }
        }
    }

    /// Thẻ cuối kệ: "+ Playlist mới" để tạo playlist ngay trên trang chủ.
    func configureCreate() {
        titleLabel.text = L("Playlist mới")
        detailLabel.text = ""
        representedURL = nil
        art.image = nil
        art.backgroundColor = Theme.chip
        plus.isHidden = false
        art.layer.borderWidth = 1
        art.layer.borderColor = Theme.separator.cgColor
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

/// Kệ playlist ngang: các playlist đã lưu + thẻ "+ Playlist mới" ở cuối.
final class PlaylistShelfCell: UITableViewCell, UICollectionViewDataSource, UICollectionViewDelegate {
    static let reuseId = "PlaylistShelfCell"

    private let collectionView: UICollectionView
    private var playlists: [Playlist] = []
    var onSelect: ((Int) -> Void)?
    var onCreate: (() -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = PlaylistCardCell.size
        layout.minimumLineSpacing = 16
        layout.sectionInset = UIEdgeInsets(top: 0, left: 20, bottom: 0, right: 20)
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = Theme.background
        selectionStyle = .none
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.backgroundColor = Theme.background
        collectionView.showsHorizontalScrollIndicator = false
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(PlaylistCardCell.self, forCellWithReuseIdentifier: PlaylistCardCell.reuseId)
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

    func configure(playlists: [Playlist]) {
        self.playlists = playlists
        collectionView.setContentOffset(.zero, animated: false)
        collectionView.reloadData()
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return playlists.count + 1   // + thẻ tạo playlist
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: PlaylistCardCell.reuseId, for: indexPath) as! PlaylistCardCell
        if indexPath.item < playlists.count {
            cell.configure(playlist: playlists[indexPath.item])
        } else {
            cell.configureCreate()
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        Haptics.tap()
        if indexPath.item < playlists.count { onSelect?(indexPath.item) } else { onCreate?() }
    }
}

/// Thẻ nổi bật đầu trang chủ kiểu Airy Glass "FeaturedCard": thẻ surface bo 26,
/// ảnh 112pt bên trái, cột chữ (eyebrow accent + tên + nghệ sĩ) và nút Play đỏ capsule.
final class HeroView: UIView {
    private let art = UIImageView()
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
        layer.cornerRadius = 16
        clipsToBounds = true
        backgroundColor = Theme.card
        // Viền hairline mảnh — editorial: tách bằng đường kẻ, không bằng bóng đổ.
        layer.borderWidth = 0.5
        layer.borderColor = (Theme.isDark ? UIColor(white: 1, alpha: 0.08) : UIColor(white: 0, alpha: 0.05)).cgColor
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = Theme.isDark ? 0.22 : 0.04
        layer.shadowRadius = 12
        layer.shadowOffset = CGSize(width: 0, height: 4)

        art.contentMode = .scaleAspectFill
        art.clipsToBounds = true
        art.layer.cornerRadius = 10
        art.backgroundColor = Theme.placeholder
        addSubview(art)

        kickerLabel.font = Theme.semibold(12)
        kickerLabel.textColor = Theme.accent
        titleLabel.font = Theme.bold(18)
        titleLabel.textColor = Theme.primaryText
        titleLabel.numberOfLines = 2
        artistLabel.font = Theme.regular(15)
        artistLabel.textColor = Theme.secondaryText
        artistLabel.numberOfLines = 1
        for label in [kickerLabel, titleLabel, artistLabel] { addSubview(label) }

        // Nút Play đỏ capsule như mockup.
        playButton.setTitle(L("  Phát"), for: .normal)
        playButton.setImage(Icons.play(14), for: .normal)
        playButton.tintColor = UIColor.white
        playButton.setTitleColor(UIColor.white, for: .normal)
        playButton.titleLabel?.font = Theme.semibold(15)
        playButton.backgroundColor = Theme.accent
        playButton.layer.cornerRadius = 10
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
        // Bố cục ngang của FeaturedCard: ảnh 112pt trái, cột chữ phải, nút Play capsule dưới.
        let pad: CGFloat = 16
        let artSize: CGFloat = 112
        art.frame = CGRect(x: pad, y: (bounds.height - artSize) / 2, width: artSize, height: artSize)
        let tx = pad + artSize + 16
        let tw = bounds.width - tx - pad
        kickerLabel.frame = CGRect(x: tx, y: 22, width: tw, height: 16)
        titleLabel.frame = CGRect(x: tx, y: 42, width: tw, height: 40)
        artistLabel.frame = CGRect(x: tx, y: 86, width: tw, height: 20)
        let playW: CGFloat = 96
        playButton.frame = CGRect(x: tx, y: bounds.height - 16 - 36, width: playW, height: 36)
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: 16).cgPath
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

/// Tab "Trang chủ": thẻ gợi ý hôm nay, nghe gần đây, nghệ sĩ gần đây, nhạc mới, bảng xếp hạng, "Vì bạn nghe …".
final class HomeViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    /// Một nghệ sĩ trong kệ "Nghệ sĩ gần đây" (lấy từ lịch sử nghe).
    struct RecentArtist {
        let name: String
        let artistId: String?
        let thumb: URL?
    }

    private enum Section {
        case shelf(Shelf)
        /// Kệ lịch sử nghe: header có nút "Xoá", thẻ vuốt trái xoá được.
        case history(Shelf)
        /// Hàng chip tâm trạng chọn nhanh — đứng đầu trang, gộp mọi nhóm mood.
        case moodChips
        /// Kệ thẻ tâm trạng/thể loại (mood & genres của YouTube Music, kiểu SimpMusic).
        case moodGroup(MoodGroup)
        case artists
        /// Kệ playlist đã lưu + thẻ tạo playlist.
        case playlists
    }

    private let tableView = UITableView(frame: .zero, style: .grouped)
    private let headerContainer = UIView()
    private let hero = HeroView()
    private let searchBar = GlassPillButton(type: .custom)
    private let categoryButton = GlassCircleButton(icon: Icons.grid(24))
    private let statusLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: Theme.spinnerStyle())
    private var shelves: [Shelf] = []
    private var sections: [Section] = []
    private var recentArtists: [RecentArtist] = []
    private var artistPhotosRequested = false
    /// Kệ "Music Haptics": các bài trong thư viện/lịch sử có bản nhạc xúc giác của Apple.
    private var hapticsSongs: [Song] = []
    private var hapticsShelfRequested = false
    /// Vòng gợi ý cho thẻ "Gợi ý hôm nay" — vuốt để chuyển bài.
    private var heroPool: [(song: Song, kicker: String)] = []
    private var heroIndex = 0
    private var didAnimate = false
    /// Các nhóm thẻ tâm trạng/thể loại (cache trước, mạng sau — kiểu SimpMusic).
    private var moodGroups: [MoodGroup] = []
    private var moodsRequested = false

    @objc private func openAccount() {
        // Icon avatar nhỏ → mở màn Hồ sơ (chỉnh tên/ảnh/tài khoản Google trong đó).
        navigationController?.pushViewController(ProfileViewController(), animated: true)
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
    /// Trang chủ giờ chỉ còn nội dung cá nhân nên bấm vào mở thẳng danh sách bài của kệ đó.
    @objc private func openCategories() {
        Haptics.tap()
        let feedShelves = HomeFeed.shared.shelves
        let items = feedShelves.map { CategoryShelfItem(title: $0.title, image: $0.songs.first?.thumbnailURL) }
        CategorySheetViewController.present(from: self, shelfItems: items) { [weak self] title in
            guard let self = self,
                  let shelf = HomeFeed.shared.shelves.first(where: { $0.title == title }) else { return }
            self.navigationController?.pushViewController(
                SongListViewController(title: shelf.title, songs: shelf.songs, artists: []), animated: true)
        }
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
        tableView.register(ArtistShelfCell.self, forCellReuseIdentifier: ArtistShelfCell.reuseId)
        tableView.register(PlaylistShelfCell.self, forCellReuseIdentifier: PlaylistShelfCell.reuseId)
        tableView.register(MoodShelfCell.self, forCellReuseIdentifier: MoodShelfCell.reuseId)
        tableView.register(MoodChipsCell.self, forCellReuseIdentifier: MoodChipsCell.reuseId)
        tableView.separatorStyle = .none
        tableView.allowsSelection = false
        tableView.tableFooterView = UIView()
        tableView.estimatedSectionHeaderHeight = 0
        tableView.estimatedSectionFooterHeight = 0
        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pulledToRefresh(_:)), for: .valueChanged)
        tableView.refreshControl = refresh
        // Chân trang: chỉ còn dòng credit (đã bỏ nút "Làm mới" — kéo xuống vẫn tải lại được).
        let footer = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 56))
        let card = UIView()
        card.backgroundColor = Theme.chip
        card.layer.cornerRadius = 12
        card.frame = CGRect(x: 24, y: 6, width: 272, height: 44)
        card.autoresizingMask = [.flexibleWidth, .flexibleLeftMargin, .flexibleRightMargin]
        footer.addSubview(card)
        let credit = UILabel()
        credit.text = "MilYan Music"
        credit.font = Theme.bold(12)
        credit.textColor = Theme.primaryText
        credit.textAlignment = .center
        credit.frame = CGRect(x: 16, y: 6, width: 240, height: 16)
        credit.autoresizingMask = [.flexibleWidth]
        let creditSub = UILabel()
        creditSub.text = L("Dựa trên Mochy Music (GPL-3.0) · milanvudev")
        creditSub.font = Theme.regular(11)
        creditSub.textColor = Theme.secondaryText
        creditSub.textAlignment = .center
        creditSub.frame = CGRect(x: 16, y: 22, width: 240, height: 14)
        creditSub.autoresizingMask = [.flexibleWidth]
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
        // Mood & thể loại: hiện cache ngay, gọi mạng refresh một lần mỗi phiên.
        moodGroups = MoodCache.load()
        reload(animated: false)
        loadMoods()
        reload(animated: false)
        load(force: false)
    }

    /// Gộp mọi nhóm mood thành danh sách chip phẳng (khử trùng browseId+params), tối đa 24.
    private func moodChipItems() -> [MoodEntry] {
        return moodGroups.flattenedMoodEntries()
    }

    /// Tâm trạng & thể loại — cùng endpoint SimpMusic dùng (FEmusic_moods_and_genres).
    /// Cache trong UserDefaults nên lần mở sau vẽ ngay, mạng chỉ để cập nhật.
    private func loadMoods() {
        guard !moodsRequested else { return }
        moodsRequested = true
        CatalogService.shared.moods { [weak self] result in
            guard let self = self, case .success(let groups) = result else { return }
            MoodCache.save(groups)
            self.moodGroups = groups
            if !self.tableView.isDragging && !self.tableView.isDecelerating {
                self.reload(animated: false)
            }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutHeader()
    }

    private func layoutHeader() {
        let width = tableView.bounds.width
        guard width > 0 else { return }
        let showHero = !heroPool.isEmpty
        // Tiêu đề "Trang chủ" đã do nav bar large title lo (34pt bold, đúng mockup Airy).
        let titleH: CGFloat = 0
        let searchH: CGFloat = 62
        let heroHeight: CGFloat = 160
        let height: CGFloat = titleH + searchH + (showHero ? heroHeight + 8 : 0)
        if headerContainer.frame.size.width != width || headerContainer.frame.size.height != height {
            headerContainer.frame = CGRect(x: 0, y: 0, width: width, height: height)
            tableView.tableHeaderView = headerContainer
        }
        searchBar.frame = CGRect(x: 16, y: titleH + 4, width: width - 32 - 54, height: 52)
        categoryButton.frame = CGRect(x: width - 16 - 46, y: titleH + 8, width: 46, height: 46)
        hero.isHidden = !showHero
        hero.frame = CGRect(x: 16, y: titleH + searchH + 4, width: width - 32, height: heroHeight)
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
        LibrarySync.shared.syncNow()
    }

    @objc private func libraryChanged() {
        // Cập nhật hàng "Nghe gần đây" khi lịch sử đổi, nhưng không dựng lại cả trang khi đang cuộn.
        if !tableView.isDragging && !tableView.isDecelerating {
            reload(animated: false)
        }
    }

    private func reload(animated: Bool) {
        // Trang chủ chỉ còn nội dung của riêng bạn: bài đã nghe, nghệ sĩ gần đây, nhạc xúc giác,
        // bài yêu thích. Mọi kệ gợi ý chung (charts, thể loại, hot) nằm ở tab Khám phá.
        // "Lịch sử nghe": luôn dựng mới từ lịch sử — bài vừa phát xong hiện ngay đầu trang,
        // header có nút "Xoá" và vuốt thẻ sang trái xoá từng bài.
        let historyTitle = L("Lịch sử nghe")
        var seenResume = Set<String>()
        var resumeSongs: [Song] = []
        for entry in Library.shared.history {
            if seenResume.insert(entry.song.videoId).inserted { resumeSongs.append(entry.song) }
            if resumeSongs.count >= 15 { break }
        }
        var list: [Section] = []
        if resumeSongs.count >= 3 { list.append(.history(Shelf(title: historyTitle, songs: resumeSongs))) }
        // Hàng chip tâm trạng nhanh — mục đầu tiên của trang, mọi mood gộp 1 hàng.
        let chips = moodChipItems()
        if !chips.isEmpty { list.insert(.moodChips, at: 0) }
        // Kệ thẻ tâm trạng & thể loại — nội dung cá nhân xếp sau.
        if !moodGroups.isEmpty {
            for (i, g) in moodGroups.prefix(4).enumerated() {
                list.insert(.moodGroup(g), at: min(1 + i, list.count))
            }
        }
        // "Bài hát yêu thích": bài bạn đã thả tim.
        let likedSongs = Array(Library.shared.liked.prefix(20))
        if likedSongs.count >= 3 { list.append(.shelf(Shelf(title: L("Bài hát yêu thích"), songs: likedSongs))) }
        // "Đã tải xuống": bài đã tải về máy, nghe được offline.
        let dlSongs = Array(Library.shared.downloads.prefix(20))
        if dlSongs.count >= 3 { list.append(.shelf(Shelf(title: L("Đã tải xuống"), songs: dlSongs))) }
        // Kệ Music Haptics: các bài trong thư viện/lịch sử có bản nhạc xúc giác của Apple.
        if hapticsSongs.count >= 3 {
            list.insert(.shelf(Shelf(title: L("Music Haptics"), songs: hapticsSongs)), at: min(1, list.count))
        }
        // Kệ playlist luôn hiện (có thẻ "+ Playlist mới" để tạo ngay trên trang chủ).
        list.append(.playlists)
        shelves = list.compactMap {
            switch $0 { case .shelf(let s), .history(let s): return s; default: return nil }
        }
        sections = list
        // Nghệ sĩ gần đây: nhóm lịch sử theo nghệ sĩ, bài mới nhất của mỗi nghệ sĩ làm đại diện.
        var seenArtists = Set<String>()
        recentArtists = []
        for entry in Library.shared.history {
            let name = entry.song.artist.trimmingCharacters(in: .whitespaces)
            let key = name.lowercased()
            guard !name.isEmpty, seenArtists.insert(key).inserted else { continue }
            recentArtists.append(RecentArtist(name: name, artistId: entry.song.artistId, thumb: entry.song.thumbnailURL))
            if recentArtists.count >= 12 { break }
        }
        requestArtistPhotos()
        // Thứ tự: lịch sử nghe → nghệ sĩ gần đây → các kệ cá nhân → playlist.
        if recentArtists.count >= 3 {
            var idx = 0
            if let first = sections.first, case .history = first { idx = 1 }
            sections.insert(.artists, at: idx)
        }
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
        if shelves.isEmpty && Library.shared.playlists.isEmpty {
            statusLabel.text = Library.shared.history.isEmpty
                ? L("Nghe vài bài hát hoặc tạo playlist để bắt đầu.")
                : L("Chưa có mục nào. Kéo xuống để tải lại.")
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

    /// Tải ảnh nghệ sĩ một lần mỗi phiên cho các nghệ sĩ chưa có trong cache.
    private func requestArtistPhotos() {
        guard !artistPhotosRequested, !recentArtists.isEmpty else { return }
        artistPhotosRequested = true
        for artist in recentArtists {
            guard ArtistAvatarCache.shared.photoURL(for: artist.name) == nil else { continue }
            // Id YouTube cũ (UC…) vẫn tra qua InnerTube; còn lại dùng Apple catalog.
            if let id = artist.artistId, !id.isEmpty, id.hasPrefix("UC") {
                InnerTube.shared.artistPage(id: id) { result in
                    guard case .success(let page) = result, let thumb = page.thumbnail else { return }
                    ArtistAvatarCache.shared.learn(artist.name, url: thumb)
                    self.refreshArtistRow()
                }
                continue
            }
            CatalogService.shared.findArtist(name: artist.name) { found in
                guard let thumb = found.thumb else { return }
                ArtistAvatarCache.shared.learn(artist.name, url: thumb)
                self.refreshArtistRow()
            }
        }
    }

    private func refreshArtistRow() {
        DispatchQueue.main.async {
            // Vẽ lại kệ nghệ sĩ nếu đang hiện và không cuộn.
            guard !self.tableView.isDragging, !self.tableView.isDecelerating else { return }
            if let i = self.sections.firstIndex(where: { if case .artists = $0 { return true }; return false }) {
                self.tableView.reloadRows(at: [IndexPath(row: 0, section: i)], with: .none)
            }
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
        return sections.count
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return 1
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        if case .artists = sections[indexPath.section] { return ArtistCardCell.size.height + 12 }
        if case .moodChips = sections[indexPath.section] { return MoodChipCell.height + 14 }
        if case .moodGroup = sections[indexPath.section] { return MoodCardCell.size.height + 14 }
        return SongCardCell.size.height + 8
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        return 56
    }

    func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat { return 0.01 }

    func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? { return UIView() }

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        let title: String
        var isHistory = false
        switch sections[section] {
        case .shelf(let shelf): title = shelf.title
        case .history(let shelf): title = shelf.title; isHistory = true
        case .moodChips: title = L("Tâm trạng & thể loại")
        case .moodGroup(let group): title = group.title.isEmpty ? L("Tâm trạng & thể loại") : group.title
        case .artists: title = L("Nghệ sĩ gần đây")
        case .playlists: title = L("Playlist")
        }
        let container = UIView()
        container.backgroundColor = Theme.background
        let label = UILabel()
        label.font = UIStyle.appleMusic ? Theme.bold(20) : Theme.heavy(22)
        label.textColor = Theme.primaryText
        label.text = title
        label.frame = CGRect(x: 20, y: 12, width: tableView.bounds.width - 40 - (isHistory ? 56 : 0), height: 30)
        label.autoresizingMask = [.flexibleWidth]
        container.addSubview(label)
        if isHistory {
            // Nút "Xoá" ở header kệ lịch sử: xoá toàn bộ lịch sử nghe (có xác nhận).
            let clear = UIButton(type: .system)
            clear.setTitle(L("Xoá"), for: .normal)
            clear.titleLabel?.font = Theme.semibold(14)
            clear.tintColor = Theme.secondaryText
            clear.frame = CGRect(x: tableView.bounds.width - 60, y: 8, width: 44, height: 32)
            clear.autoresizingMask = [.flexibleLeftMargin]
            clear.tag = section
            clear.addTarget(self, action: #selector(clearHistoryTapped(_:)), for: .touchUpInside)
            container.addSubview(clear)
        }
        return container
    }

    @objc private func clearHistoryTapped(_ sender: UIButton) {
        Haptics.tap()
        let alert = UIAlertController(title: L("Xoá toàn bộ lịch sử nghe?"), message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L("Huỷ"), style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: L("Xoá hết"), style: .destructive) { _ in
            Library.shared.clearHistory()
            self.reload(animated: false)
        })
        present(alert, animated: true, completion: nil)
    }

    /// Vuốt thẻ trong kệ lịch sử sang trái → xoá bài đó khỏi lịch sử nghe.
    private func deleteHistorySong(at index: Int, in shelf: Shelf) {
        guard index >= 0 && index < shelf.songs.count else { return }
        let videoId = shelf.songs[index].videoId
        if let i = Library.shared.history.firstIndex(where: { $0.song.videoId == videoId }) {
            Library.shared.removeHistory(at: i)
        }
        reload(animated: false)
    }

    /// Thẻ "+ Playlist mới" cuối kệ playlist.
    private func createPlaylist() {
        Haptics.tap()
        SongActions.promptNewPlaylist(from: self) { [weak self] name in
            guard let self = self else { return }
            Library.shared.createPlaylist(name: name)
            self.reload(animated: false)
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch sections[indexPath.section] {
        case .moodChips:
            let cell = tableView.dequeueReusableCell(withIdentifier: MoodChipsCell.reuseId, for: indexPath) as! MoodChipsCell
            cell.configure(items: moodChipItems())
            cell.onSelect = { [weak self] entry in
                guard let self = self else { return }
                self.navigationController?.pushViewController(
                    MoodViewController(title: entry.title, browseId: entry.browseId, params: entry.params),
                    animated: true)
            }
            return cell
        case .artists:
            let cell = tableView.dequeueReusableCell(withIdentifier: ArtistShelfCell.reuseId, for: indexPath) as! ArtistShelfCell
            cell.configure(artists: recentArtists)
            cell.onSelect = { [weak self] index in
                guard let self = self, index < self.recentArtists.count else { return }
                let artist = self.recentArtists[index]
                self.navigationController?.pushViewController(
                    ArtistViewController(id: artist.artistId, name: artist.name), animated: true)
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
            cell.onDelete = nil   // cell tái dùng: chỉ kệ lịch sử mới có vuốt-xoá
            return cell
        case .history(let shelf):
            let cell = tableView.dequeueReusableCell(withIdentifier: ShelfCell.reuseId, for: indexPath) as! ShelfCell
            cell.configure(songs: shelf.songs)
            cell.onSelect = { index in
                PlayerEngine.shared.play(queue: shelf.songs, index: index)
            }
            cell.onDelete = { [weak self] index in
                self?.deleteHistorySong(at: index, in: shelf)
            }
            return cell
        case .playlists:
            let cell = tableView.dequeueReusableCell(withIdentifier: PlaylistShelfCell.reuseId, for: indexPath) as! PlaylistShelfCell
            cell.configure(playlists: Library.shared.playlists)
            cell.onSelect = { [weak self] index in
                guard let self = self, index < Library.shared.playlists.count else { return }
                let list = Library.shared.playlists[index]
                self.navigationController?.pushViewController(
                    SongListViewController(source: .playlist(list.id)), animated: true)
            }
            cell.onCreate = { [weak self] in self?.createPlaylist() }
            return cell
        }
    }
}
