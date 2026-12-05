import UIKit

/// Hàng đợi phát: chạm để nhảy tới bài, kéo để sắp xếp lại, vuốt để xoá.
final class QueueViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let tableView = UITableView(frame: .zero, style: .plain)
    private var editButton: UIBarButtonItem?
    private let repeatButton = UIButton(type: .system)
    private let headerView = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 56))

    override func viewDidLoad() {
        super.viewDidLoad()
        title = L("Hàng đợi")
        view.backgroundColor = Theme.background
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: L("Sắp xếp"), style: .plain, target: self, action: #selector(toggleEditing))
        editButton = navigationItem.leftBarButtonItem
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: L("Xong"), style: .done, target: self, action: #selector(close))

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = Theme.background
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(SongCell.self, forCellReuseIdentifier: SongCell.reuseId)
        tableView.rowHeight = UIStyle.appleMusic ? Theme.rowHeight + 4 : 66
        tableView.separatorStyle = .none
        tableView.separatorInset = UIEdgeInsets(top: 0, left: 78, bottom: 0, right: 0)
        tableView.tableFooterView = UIView()
        setupRepeatHeader()
        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(stateChanged), name: .playerStateChanged, object: nil)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        let index = PlayerEngine.shared.index
        if index >= 0 && index < PlayerEngine.shared.queue.count {
            tableView.scrollToRow(at: IndexPath(row: index, section: 0), at: .middle, animated: true)
        }
    }

    /// Nút lặp 3 chế độ như Spotify: tắt → lặp cả danh sách → lặp một bài.
    private func setupRepeatHeader() {
        repeatButton.translatesAutoresizingMaskIntoConstraints = false
        repeatButton.titleLabel?.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        repeatButton.layer.cornerRadius = 20
        repeatButton.layer.masksToBounds = true
        repeatButton.contentEdgeInsets = UIEdgeInsets(top: 0, left: 18, bottom: 0, right: 18)
        repeatButton.imageEdgeInsets = UIEdgeInsets(top: 0, left: -6, bottom: 0, right: 6)
        repeatButton.addTarget(self, action: #selector(repeatTapped), for: .touchUpInside)
        headerView.addSubview(repeatButton)
        NSLayoutConstraint.activate([
            repeatButton.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
            repeatButton.leadingAnchor.constraint(equalTo: headerView.leadingAnchor, constant: 16),
            repeatButton.heightAnchor.constraint(equalToConstant: 40)
        ])
        tableView.tableHeaderView = headerView
        refreshRepeat()
    }

    private func refreshRepeat() {
        let on = PlayerEngine.shared.repeatMode != .off
        let title: String
        let icon: UIImage
        switch PlayerEngine.shared.repeatMode {
        case .off: title = L("Lặp lại: tắt"); icon = Icons.repeatAll(20)
        case .all: title = L("Lặp lại cả danh sách"); icon = Icons.repeatAll(20)
        case .one: title = L("Lặp lại một bài"); icon = Icons.repeatOne(20)
        }
        repeatButton.setTitle(title, for: .normal)
        repeatButton.setImage(icon.withRenderingMode(.alwaysTemplate), for: .normal)
        repeatButton.tintColor = on ? UIColor.black : Theme.secondaryText
        repeatButton.setTitleColor(on ? UIColor.black : Theme.secondaryText, for: .normal)
        repeatButton.backgroundColor = on ? Theme.accent : Theme.secondaryText.withAlphaComponent(0.16)
    }

    @objc private func repeatTapped() {
        PlayerEngine.shared.cycleRepeat()
        refreshRepeat()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    @objc private func close() {
        dismiss(animated: true, completion: nil)
    }

    @objc private func toggleEditing() {
        let editing = !tableView.isEditing
        tableView.setEditing(editing, animated: true)
        editButton?.title = editing ? L("Xong sắp xếp") : L("Sắp xếp")
    }

    @objc private func stateChanged() {
        refreshRepeat()
        if !tableView.isEditing { tableView.reloadData() }
    }

    // MARK: - Bảng

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return PlayerEngine.shared.queue.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: SongCell.reuseId, for: indexPath) as! SongCell
        let engine = PlayerEngine.shared
        let song = engine.queue[indexPath.row]
        cell.configure(song: song, isCurrent: indexPath.row == engine.index, showMore: false)
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        PlayerEngine.shared.jump(to: indexPath.row)
    }

    func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        return true
    }

    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if editingStyle == .delete {
            PlayerEngine.shared.removeFromQueue(at: indexPath.row)
            if PlayerEngine.shared.queue.isEmpty {
                dismiss(animated: true, completion: nil)
            } else {
                tableView.reloadData()
            }
        }
    }

    func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool {
        return true
    }

    func tableView(_ tableView: UITableView, moveRowAt sourceIndexPath: IndexPath, to destinationIndexPath: IndexPath) {
        PlayerEngine.shared.moveInQueue(from: sourceIndexPath.row, to: destinationIndexPath.row)
    }
}
