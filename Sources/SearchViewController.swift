import UIKit

/// Tab "Tìm kiếm": ô tìm + kết quả; khi chưa tìm thì hiện các lần tìm gần đây.
final class SearchViewController: UIViewController, UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate {
    private enum Mode {
        case recents
        case suggestions
        case results
    }

    private let searchBar = UISearchBar()
    /// Hàng chip thể loại/danh sách nhanh dưới ô tìm kiếm (thay bộ chọn nguồn cũ).
    private let chipsScroll = UIScrollView()
    private let tableView = UITableView(frame: .zero, style: .grouped)
    private let messageLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: Theme.spinnerStyle())
    /// Nút chữ "Xoá lịch sử" cố định dưới cùng màn hình (chỉ hiện ở mục Tìm gần đây).
    private let clearBottom = UIButton(type: .system)
    private var songs: [Song] = []
    /// Các bài trong kết quả có bản nhạc xúc giác của Apple (Music Haptics).
    private var hapticsSongs: [Song] = []
    /// Các bài trong kết quả của nghệ sĩ trẻ (mục "Nhạc trẻ").
    private var youngSongs: [Song] = []
    /// Thẻ nghệ sĩ khớp tên tìm kiếm — hiện mục "Nghệ sĩ" ngay đầu kết quả.
    private var artistCards: [BrowseCard] = []
    /// true = chỉ hiện mục Music Haptics (chip "Nhạc rung").
    private var hapticsOnly = false
    private var hapticsToken = 0
    private var mode: Mode = .recents
    private var searchToken = 0
    private var suggestions: [String] = []
    private var suggestToken = 0
    /// Từ khoá được đặt sẵn (ví dụ từ màn Danh mục): chạy tìm kiếm ngay sau khi dựng xong.
    var pendingQuery: String?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = L("Tìm kiếm")
        view.backgroundColor = Theme.background

        searchBar.placeholder = L("Bài hát, nghệ sĩ")
        searchBar.searchBarStyle = .minimal
        searchBar.autocapitalizationType = .none
        searchBar.returnKeyType = .search
        searchBar.delegate = self
        searchBar.frame = CGRect(x: 0, y: 0, width: 320, height: 56)
        Theme.style(searchBar: searchBar)
        // Bỏ nút × xoá chữ trong ô — tránh trùng với nút "Xoá" của mục Tìm gần đây.
        searchBar.setImage(UIImage(), for: .clear, state: .normal)

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = Theme.background
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(SongCell.self, forCellReuseIdentifier: SongCell.reuseId)
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "recent")
        tableView.register(ArtistResultCell.self, forCellReuseIdentifier: ArtistResultCell.reuseId)
        tableView.separatorStyle = .none
        tableView.keyboardDismissMode = .onDrag
        let header = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 106))
        searchBar.frame = CGRect(x: 8, y: 0, width: 304, height: 54)
        searchBar.autoresizingMask = [.flexibleWidth]
        // Một pod kính liquid glass ôm thanh tìm kiếm; dưới là hàng chip thể loại.
        let pod = GlassPanel()
        pod.cornerRadius = 26
        pod.isUserInteractionEnabled = false
        pod.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(pod)
        header.addSubview(searchBar)
        NSLayoutConstraint.activate([
            pod.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 0),
            pod.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: 0),
            pod.topAnchor.constraint(equalTo: header.topAnchor, constant: 0),
            pod.bottomAnchor.constraint(equalTo: header.topAnchor, constant: 56),
            searchBar.topAnchor.constraint(equalTo: header.topAnchor, constant: 1),
            searchBar.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 8),
            searchBar.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -8),
            searchBar.heightAnchor.constraint(equalToConstant: 54)
        ])
        buildChips(into: header)
        tableView.tableHeaderView = header
        tableView.tableFooterView = UIView()
        tableView.estimatedSectionHeaderHeight = 0
        tableView.estimatedSectionFooterHeight = 0
        view.addSubview(tableView)

        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        messageLabel.numberOfLines = 0
        messageLabel.textAlignment = .center
        messageLabel.font = Theme.regular(15)
        messageLabel.textColor = Theme.secondaryText
        view.addSubview(messageLabel)

        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.hidesWhenStopped = true
        view.addSubview(spinner)

        clearBottom.setTitle(L("Xoá lịch sử"), for: .normal)
        clearBottom.titleLabel?.font = Theme.semibold(15)
        clearBottom.setTitleColor(Theme.secondaryText, for: .normal)
        clearBottom.translatesAutoresizingMaskIntoConstraints = false
        clearBottom.isHidden = true
        clearBottom.addTarget(self, action: #selector(clearRecents), for: .touchUpInside)
        view.addSubview(clearBottom)

        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            clearBottom.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            clearBottom.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12),
            clearBottom.heightAnchor.constraint(equalToConstant: 32),
            messageLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            messageLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 40),
            messageLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 32),
            messageLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -32),
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.bottomAnchor.constraint(equalTo: messageLabel.topAnchor, constant: -12)
        ])

        NotificationCenter.default.addObserver(self, selector: #selector(refreshRows), name: .playerStateChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshRows), name: .libraryChanged, object: nil)
        if let query = pendingQuery {
            pendingQuery = nil
            searchBar.text = query
            runSearch(query)
        } else {
            showRecents()
        }
    }

    @objc private func refreshRows() {
        if mode == .results { tableView.reloadData() }
    }

    private func showRecents() {
        mode = .recents
        songs = []
        messageLabel.text = AppSettings.recentSearches.isEmpty ? L("Nhập tên bài hát hoặc nghệ sĩ rồi bấm Tìm.") : nil
        updateClearBottom()
        tableView.reloadData()
    }

    /// Nút xoá chỉ hiện khi đang ở mục Tìm gần đây và có lịch sử.
    private func updateClearBottom() {
        clearBottom.isHidden = !(mode == .recents && !AppSettings.recentSearches.isEmpty)
    }

    /// Chip đầu tiên = tất cả kết quả; "Nhạc trẻ" lọc theo nghệ sĩ trẻ; "Nhạc rung" chỉ hiện bài có Music Haptics.
    private let chipTitles = [L("Tất cả"), L("Nhạc trẻ"), L("Nhạc rung"), L("Nhạc Trung"), "K-pop", L("Ballad"), "US-UK", "EDM", L("Rock"), L("Nhạc phim"), L("Acoustic"), L("Rap")]

    /// Hàng chip thể loại/danh sách: chạm là tìm luôn — thay bộ chọn nguồn cũ.
    private func buildChips(into header: UIView) {
        let titles = chipTitles
        chipsScroll.frame = CGRect(x: 0, y: 66, width: 320, height: 32)
        chipsScroll.autoresizingMask = [.flexibleWidth]
        chipsScroll.showsHorizontalScrollIndicator = false
        chipsScroll.alwaysBounceHorizontal = true
        header.addSubview(chipsScroll)
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false
        chipsScroll.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: chipsScroll.topAnchor),
            row.bottomAnchor.constraint(equalTo: chipsScroll.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: chipsScroll.leadingAnchor, constant: 16),
            row.trailingAnchor.constraint(equalTo: chipsScroll.trailingAnchor, constant: -16),
            row.heightAnchor.constraint(equalTo: chipsScroll.heightAnchor)
        ])
        for (i, t) in titles.enumerated() {
            let b = UIButton(type: .system)
            b.setTitle(t, for: .normal)
            b.titleLabel?.font = Theme.bold(13)
            b.setTitleColor(i == 0 ? .white : Theme.primaryText, for: .normal)
            b.backgroundColor = i == 0 ? Theme.accent : Theme.chip
            b.layer.cornerRadius = 15
            b.contentEdgeInsets = UIEdgeInsets(top: 6, left: 14, bottom: 6, right: 14)
            b.tag = i
            b.addTarget(self, action: #selector(chipTapped(_:)), for: .touchUpInside)
            row.addArrangedSubview(b)
        }
    }

    @objc private func chipTapped(_ sender: UIButton) {
        guard sender.tag < chipTitles.count else { return }
        Haptics.tap()
        if sender.tag == 2 {
            // Chip "Nhạc rung": chỉ hiện các bài có bản nhạc xúc giác của Apple.
            hapticsOnly = true
            let query = (searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if query.isEmpty {
                mode = .recents
                hapticsSongs = []
                messageLabel.text = L("Nhập tên bài hát hoặc nghệ sĩ rồi chạm lại “Nhạc rung”.")
                updateClearBottom()
                tableView.reloadData()
                return
            }
            runSearch(query)
            return
        }
        hapticsOnly = false
        if sender.tag == 0 {
            // "Tất cả": tìm theo nội dung đang gõ (hoặc truy vấn rộng nếu ô trống).
            let query = (searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            runSearch(query.isEmpty ? L("nhạc hay") : query)
            return
        }
        searchBar.text = chipTitles[sender.tag]
        runSearch(chipTitles[sender.tag])
    }

    // MARK: - Tìm kiếm

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
        let query = (searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        runSearch(query)
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        let text = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        suggestToken += 1
        if text.isEmpty {
            searchToken += 1
            spinner.stopAnimating()
            showRecents()
            return
        }
        let token = suggestToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in
            guard let self = self, token == self.suggestToken else { return }
            InnerTube.shared.suggestions(text) { [weak self] list in
                guard let self = self, token == self.suggestToken, !list.isEmpty else { return }
                // Chỉ hiện gợi ý khi chưa chuyển sang kết quả cho đúng nội dung đang gõ.
                self.searchToken += 1
                self.spinner.stopAnimating()
                self.mode = .suggestions
                self.songs = []
                self.suggestions = list
                self.messageLabel.text = nil
                self.updateClearBottom()
                self.tableView.reloadData()
            }
        }
    }

    private func runSearch(_ query: String) {
        guard !query.isEmpty else { return }
        var recents = AppSettings.recentSearches.filter { $0.lowercased() != query.lowercased() }
        recents.insert(query, at: 0)
        AppSettings.recentSearches = recents

        suggestToken += 1
        searchToken += 1
        hapticsToken += 1
        let token = searchToken
        let htoken = hapticsToken
        mode = .results
        songs = []
        hapticsSongs = []
        youngSongs = []
        artistCards = []
        updateClearBottom()
        tableView.reloadData()
        messageLabel.text = nil
        spinner.startAnimating()
        let completion: (Result<[Song], Error>) -> Void = { [weak self] result in
            guard let self = self, token == self.searchToken else { return }
            self.spinner.stopAnimating()
            switch result {
            case .success(let found):
                self.songs = found
                self.youngSongs = HomeFeed.clean(found, requireYoung: true)
                // Tên nghệ sĩ → thẻ nghệ sĩ hiện đầu kết quả (search không lọc theo bài hát).
                InnerTube.shared.searchArtists(query) { [weak self] r in
                    guard let self = self, token == self.searchToken, self.mode == .results,
                          case .success(let cards) = r, !cards.isEmpty else { return }
                    self.artistCards = cards
                    self.tableView.reloadData()
                }
                self.tableView.reloadData()
                self.tableView.animateRowsIn()
                self.probeHaptics(token: htoken)
                self.searchOriginalVersion(query, token: token)
                if self.hapticsOnly {
                    self.messageLabel.text = L("Đang kiểm tra bài nào có rung theo nhạc…")
                } else {
                    self.messageLabel.text = found.isEmpty ? Lf("Không tìm thấy kết quả cho \"%@\".", query) : nil
                }
            case .failure(let error):
                self.songs = []
                self.tableView.reloadData()
                self.messageLabel.text = Lf("Lỗi tìm kiếm:\n%@", error.localizedDescription)
            }
        }
        let rawCompletion: (Result<[Song], Error>) -> Void = { result in
            DispatchQueue.main.async { completion(result) }
        }
        switch AppSettings.searchSource {
        case .youtube:
            InnerTube.shared.search(query, completion: rawCompletion)
        case .spotify:
            SpotifyProvider.shared.search(query, completion: rawCompletion)
        case .deezer:
            searchDeezerWithYouTube(query, completion: rawCompletion)
        case .tidal:
            TidalProvider.shared.search(query, completion: rawCompletion)
        }
    }

    /// Deezer làm nguồn chính nhưng catalog thiếu nhạc Việt/remix → gộp thêm kết quả
    /// YouTube Music (chạy song song), khử trùng theo tên bài + nghệ sĩ.
    private func searchDeezerWithYouTube(_ query: String,
                                         completion: @escaping (Result<[Song], Error>) -> Void) {
        DeezerProvider.shared.search(query) { [weak self] dzResult in
            InnerTube.shared.search(query) { ytResult in
                switch (dzResult, ytResult) {
                case (.failure(let e), .failure):
                    completion(.failure(e))
                case (.success(let dz), .failure):
                    completion(.success(dz))
                case (.failure, .success(let yt)):
                    completion(.success(yt))
                case (.success(let dz), .success(let yt)):
                    // Truy vấn tiếng Việt: YouTube có nhiều nhạc Việt/remix hơn Deezer → đứng trước.
                    // Truy vấn khác: Deezer (metadata/ảnh đẹp, có lossless) đứng trước.
                    let vietnamese = Self.looksVietnamese(query)
                    let primary = vietnamese ? yt : dz
                    let secondary = vietnamese ? dz : yt
                    var seen = Set(primary.map { Self.dedupKey($0) })
                    var all = primary
                    for s in secondary where seen.insert(Self.dedupKey(s)).inserted { all.append(s) }
                    completion(.success(all))
                }
            }
        }
    }

    private static func dedupKey(_ s: Song) -> String {
        (s.title + "|" + s.artist).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
    }

    /// Gõ tên bài tiếng Việt → dịch sang tiếng Trung rồi tìm bản gốc (vd "biển hoa" → 《》 của Jay Chou).
    /// Dùng endpoint dịch công khai của Google (client=gtx, không cần API key); kết quả gốc được chèn lên đầu.
    private func searchOriginalVersion(_ query: String, token: Int) {
        guard Self.looksVietnamese(query) else { return }
        translateToChinese(query) { [weak self] zh in
            guard let self = self, let zh = zh, !zh.isEmpty, zh != query else { return }
            InnerTube.shared.search(zh) { [weak self] result in
                guard let self = self, token == self.searchToken, self.mode == .results,
                      case .success(let extra) = result else { return }
                var seen = Set(self.songs.map { $0.videoId })
                let add = extra.filter { seen.insert($0.videoId).inserted }
                guard !add.isEmpty else { return }
                // Bản gốc tiếng Trung lên đầu, phần còn lại giữ nguyên thứ tự cũ.
                self.songs = Array(add.prefix(8)) + self.songs
                self.youngSongs = HomeFeed.clean(self.songs, requireYoung: true)
                self.tableView.reloadData()
            }
        }
    }

    /// Query có chứa chữ cái/dấu tiếng Việt đặc trưng không.
    private static func looksVietnamese(_ q: String) -> Bool {
        let marks = "ăâđêôơưáàảãạấầẩẫậắằẳẵặéèẻẽẹếềểễệíìỉĩịóòỏõọốồổỗộớờởỡợúùủũụứừửữựýỳỷỹỵĂÂĐÊÔƠƯÁÀẢÃẠẤẦẨẪẬẮẰẲẴẶÉÈẺẼẸẾỀỂỄỆÍÌỈĨỊÓÒỎÕỌỐỒỔỖỘỚỜỞỠỢÚÙỦŨỤỨỪỬỮỰÝỲỶỸỴ"
        return q.contains(where: { marks.contains($0) })
    }

    /// Dịch vi→zh-CN qua endpoint translate_a/single của Google.
    private func translateToChinese(_ text: String, completion: @escaping (String?) -> Void) {
        var c = URLComponents(string: "https://translate.googleapis.com/translate_a/single")!
        c.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: "vi"),
            URLQueryItem(name: "tl", value: "zh-CN"),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "q", value: text)
        ]
        guard let url = c.url else { completion(nil); return }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            var out: String?
            if let data = data,
               let json = try? JSONSerialization.jsonObject(with: data) as? [[[Any]]],
               let segments = json.first {
                out = segments.compactMap { $0.first as? String }.joined()
            }
            DispatchQueue.main.async { completion(out?.isEmpty == false ? out : nil) }
        }.resume()
    }

    /// Hỏi Apple bài nào trong kết quả có bản nhạc xúc giác, rồi tách mục "Music Haptics".
    private func probeHaptics(token: Int) {
        let candidates = Array(songs.prefix(30))
        AppleHaptics.supportedSongs(from: candidates) { [weak self] supported in
            guard let self = self, token == self.hapticsToken, self.mode == .results else { return }
            // Giữ đúng thứ tự kết quả tìm kiếm. uniqueKeysWithValues crash khi trùng
            // videoId (kết quả gộp nhiều nguồn có thể trùng) → gom an toàn.
            var order: [String: Int] = [:]
            for (i, s) in self.songs.enumerated() where order[s.videoId] == nil { order[s.videoId] = i }
            self.hapticsSongs = supported.sorted { (order[$0.videoId] ?? 0) < (order[$1.videoId] ?? 0) }
            self.tableView.reloadData()
            if self.hapticsOnly {
                self.messageLabel.text = self.hapticsSongs.isEmpty
                    ? L("Chưa có bài nào hỗ trợ Music Haptics trong kết quả này.") : nil
            } else if !self.hapticsSongs.isEmpty {
                self.messageLabel.text = nil
            }
        }
    }

    /// Thứ tự mục kết quả: Nghệ sĩ → Tất cả → Nhạc trẻ → Music Haptics (mục trống tự ẩn).
    private enum ResultKind { case artists, all, young, haptics }

    private var resultKinds: [ResultKind] {
        if mode != .results { return [.all] }
        if hapticsOnly { return [.haptics] }
        var kinds: [ResultKind] = []
        if !artistCards.isEmpty { kinds.append(.artists) }
        kinds.append(.all)
        if !youngSongs.isEmpty { kinds.append(.young) }
        if !hapticsSongs.isEmpty { kinds.append(.haptics) }
        return kinds
    }

    private var resultsSections: Int {
        return resultKinds.count
    }

    private func kind(at section: Int) -> ResultKind {
        return resultKinds[min(section, resultKinds.count - 1)]
    }

    private func song(at indexPath: IndexPath) -> Song {
        if mode == .results {
            switch kind(at: indexPath.section) {
            case .artists: return songs.first ?? Song(videoId: "", title: "", artist: "", subtitle: "", duration: nil, thumbnailURL: nil)
            case .all: return songs[indexPath.row]
            case .young: return youngSongs[indexPath.row]
            case .haptics: return hapticsSongs[indexPath.row]
            }
        }
        return songs[indexPath.row]
    }

    private func rowCount(forSection section: Int) -> Int {
        if mode == .results {
            switch kind(at: section) {
            case .artists: return artistCards.count
            case .all: return songs.count
            case .young: return youngSongs.count
            case .haptics: return hapticsSongs.count
            }
        }
        return songs.count
    }

    // MARK: - Bảng

    func numberOfSections(in tableView: UITableView) -> Int {
        return resultsSections
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch mode {
        case .results: return rowCount(forSection: section)
        case .suggestions: return suggestions.count
        case .recents: return AppSettings.recentSearches.count
        }
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        return mode == .results ? (UIStyle.appleMusic ? Theme.rowHeight + 4 : 66) : 48
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if mode == .suggestions {
            let cell = tableView.dequeueReusableCell(withIdentifier: "recent", for: indexPath)
            Theme.style(cell: cell, grouped: false)
            glassify(cell)
            let text = suggestions[indexPath.row]
            let typed = (searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let attributed = NSMutableAttributedString(string: text, attributes: [.font: Theme.bold(16), .foregroundColor: Theme.primaryText])
            if !typed.isEmpty, text.lowercased().hasPrefix(typed.lowercased()) {
                attributed.addAttributes([.font: Theme.regular(16), .foregroundColor: Theme.secondaryText],
                                         range: NSRange(location: 0, length: (typed as NSString).length))
            }
            cell.textLabel?.attributedText = attributed
            cell.imageView?.image = Icons.search(18)
            cell.imageView?.tintColor = Theme.secondaryText
            return cell
        }
        if mode == .recents {
            let cell = tableView.dequeueReusableCell(withIdentifier: "recent", for: indexPath)
            Theme.style(cell: cell, grouped: false)
            glassify(cell)
            cell.accessoryView = nil
            cell.textLabel?.attributedText = nil
            cell.textLabel?.text = AppSettings.recentSearches[indexPath.row]
            cell.textLabel?.font = Theme.regular(16)
            cell.textLabel?.textColor = Theme.primaryText
            cell.imageView?.image = Icons.clock(18)
            cell.imageView?.tintColor = Theme.secondaryText
            return cell
        }
        if mode == .results, kind(at: indexPath.section) == .artists {
            let cell = tableView.dequeueReusableCell(withIdentifier: ArtistResultCell.reuseId, for: indexPath) as! ArtistResultCell
            Theme.style(cell: cell, grouped: false)
            cell.configure(card: artistCards[indexPath.row])
            return cell
        }
        let cell = tableView.dequeueReusableCell(withIdentifier: SongCell.reuseId, for: indexPath) as! SongCell
        let song = song(at: indexPath)
        cell.configure(song: song, isCurrent: PlayerEngine.shared.currentSong == song)
        cell.onMore = { [weak self, weak cell] in
            guard let self = self else { return }
            SongActions.present(for: song, from: self, sourceView: cell)
        }
        return cell
    }

    /// Dáng kính liquid glass cho ô chữ (gợi ý / tìm gần đây) cho đồng bộ với thẻ bài hát.
    private func glassify(_ cell: UITableViewCell) {
        cell.backgroundColor = .clear
        cell.backgroundView = GlassRowBackdrop()
        cell.selectedBackgroundView = RowSelectionView()
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return nil
    }

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        // Kết quả chỉ có 1 mục (toàn bộ / chỉ Nhạc rung) → không cần tiêu đề.
        if mode == .results {
            guard resultKinds.count > 1 else { return nil }
            let kind = self.kind(at: section)
            if kind == .haptics { return hapticsHeader() }
            if kind == .artists { return plainHeader(L("Nghệ sĩ")) }
            return plainHeader(kind == .young ? L("Nhạc trẻ") : L("Tất cả"))
        }
        guard mode == .recents, !AppSettings.recentSearches.isEmpty else { return nil }
        let container = UIView()
        container.backgroundColor = Theme.background
        let label = UILabel()
        label.text = L("Tìm gần đây")
        label.font = Theme.heavy(20)
        label.textColor = Theme.primaryText
        label.frame = CGRect(x: 16, y: 10, width: 200, height: 28)
        container.addSubview(label)
        let clear = UIButton(type: .system)
        clear.setTitle(L("Xoá"), for: .normal)
        clear.titleLabel?.font = Theme.bold(15)
        clear.tintColor = Theme.accent
        clear.frame = CGRect(x: tableView.bounds.width - 76, y: 8, width: 60, height: 32)
        clear.autoresizingMask = [.flexibleLeftMargin]
        clear.addTarget(self, action: #selector(clearRecents), for: .touchUpInside)
        container.addSubview(clear)
        return container
    }

    /// Tiêu đề mục thường ("Tất cả", "Nhạc trẻ").
    private func plainHeader(_ title: String) -> UIView {
        let container = UIView()
        container.backgroundColor = Theme.background
        let label = UILabel()
        label.text = title
        label.font = Theme.heavy(20)
        label.textColor = Theme.primaryText
        label.frame = CGRect(x: 16, y: 10, width: 260, height: 28)
        label.autoresizingMask = [.flexibleWidth]
        container.addSubview(label)
        return container
    }

    /// Tiêu đề mục "Music Haptics" (icon + mô tả).
    private func hapticsHeader() -> UIView {
        let container = UIView()
        container.backgroundColor = Theme.background
        let icon = UIImageView(image: Icons.sfsymbol("waveform", size: 20) ?? Icons.music(20))
        icon.tintColor = Theme.accent
        icon.contentMode = .scaleAspectFit
        icon.frame = CGRect(x: 16, y: 14, width: 22, height: 22)
        container.addSubview(icon)
        let label = UILabel()
        label.text = L("Music Haptics")
        label.font = Theme.heavy(20)
        label.textColor = Theme.primaryText
        label.frame = CGRect(x: 46, y: 12, width: 260, height: 28)
        label.autoresizingMask = [.flexibleWidth]
        container.addSubview(label)
        let hint = UILabel()
        hint.text = L("Bài có rung theo nhạc")
        hint.font = Theme.regular(12)
        hint.textColor = Theme.secondaryText
        hint.frame = CGRect(x: 46, y: 34, width: 260, height: 16)
        hint.autoresizingMask = [.flexibleWidth]
        container.addSubview(hint)
        return container
    }

    func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat { return 0.01 }

    func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? { return UIView() }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        if mode == .results {
            guard resultKinds.count > 1 else { return 0.01 }
            return kind(at: section) == .haptics ? 58 : 42
        }
        return (mode == .recents && !AppSettings.recentSearches.isEmpty) ? 46 : 0.01
    }

    @objc private func clearRecents() {
        AppSettings.recentSearches = []
        showRecents()
    }

    /// Vuốt trái một mục "Tìm gần đây" để xoá riêng mục đó.
    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard mode == .recents else { return nil }
        let del = UIContextualAction(style: .destructive, title: L("Xoá")) { _, _, done in
            var recents = AppSettings.recentSearches
            guard indexPath.row < recents.count else { done(false); return }
            recents.remove(at: indexPath.row)
            AppSettings.recentSearches = recents
            tableView.reloadData()
            done(true)
        }
        return UISwipeActionsConfiguration(actions: [del])
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if mode == .suggestions {
            let query = suggestions[indexPath.row]
            searchBar.text = query
            searchBar.resignFirstResponder()
            runSearch(query)
            return
        }
        if mode == .recents {
            let query = AppSettings.recentSearches[indexPath.row]
            searchBar.text = query
            runSearch(query)
            return
        }
        // Mỗi mục phát theo đúng danh sách của nó (Nghệ sĩ / Tất cả / Nhạc trẻ / Music Haptics).
        if mode == .results {
            switch kind(at: indexPath.section) {
            case .artists:
                let card = artistCards[indexPath.row]
                MusicPageViewController.present(artist: card.title, id: card.browseId, from: self)
            case .all: PlayerEngine.shared.play(queue: songs, index: indexPath.row)
            case .young: PlayerEngine.shared.play(queue: youngSongs, index: indexPath.row)
            case .haptics: PlayerEngine.shared.play(queue: hapticsSongs, index: indexPath.row)
            }
            return
        }
        PlayerEngine.shared.play(queue: songs, index: indexPath.row)
    }
}

/// Ô kết quả nghệ sĩ: avatar tròn + tên + phụ đề, chạm mở trang nghệ sĩ.
final class ArtistResultCell: UITableViewCell {
    static let reuseId = "artistResult"
    private let thumb = UIImageView()
    private let nameLabel = UILabel()
    private let subLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .default
        thumb.contentMode = .scaleAspectFill
        thumb.clipsToBounds = true
        thumb.layer.cornerRadius = 22
        thumb.backgroundColor = Theme.placeholder
        nameLabel.font = Theme.bold(16)
        nameLabel.textColor = Theme.primaryText
        subLabel.font = Theme.regular(13)
        subLabel.textColor = Theme.secondaryText
        let stack = UIStackView(arrangedSubviews: [nameLabel, subLabel])
        stack.axis = .vertical
        stack.spacing = 2
        for v in [thumb, stack] as [UIView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview(v)
        }
        NSLayoutConstraint.activate([
            thumb.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            thumb.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            thumb.widthAnchor.constraint(equalToConstant: 44),
            thumb.heightAnchor.constraint(equalToConstant: 44),
            stack.leadingAnchor.constraint(equalTo: thumb.trailingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            stack.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) chưa được hỗ trợ") }

    func configure(card: BrowseCard) {
        nameLabel.text = card.title
        subLabel.text = card.subtitle.isEmpty ? L("Nghệ sĩ") : card.subtitle
        thumb.image = nil
        if let url = card.thumbnail {
            ImageLoader.shared.load(url) { [weak self] image in
                guard let self = self, self.nameLabel.text == card.title else { return }
                self.thumb.image = image
            }
        }
    }
}
