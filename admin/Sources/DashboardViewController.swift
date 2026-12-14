import UIKit

/// Dashboard admin: 3 mục — Thông báo (app_notices), Thiết bị (device_flags),
/// Người dùng (profiles). Mọi thao tác qua Supabase REST với JWT admin;
/// RLS chỉ cho phép khi email nằm trong bảng `admins`.
final class DashboardViewController: UITableViewController {
    private enum Section: Int, CaseIterable { case notices, devices, users }

    private var notices: [[String: Any]] = []
    private var devices: [[String: Any]] = []
    private var users: [[String: Any]] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "MilYan Admin"
        navigationItem.rightBarButtonItems = [
            UIBarButtonItem(title: "Tải lại", style: .plain, target: self, action: #selector(reload)),
            UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(addNotice))
        ]
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "Đăng xuất", style: .plain,
            target: self, action: #selector(signOut))
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        // Cell tạo tay ở cellForRow (style .subtitle) — register chỉ để thoả
        // dataSource, không dequeue.
        refreshControl = UIRefreshControl()
        refreshControl?.addTarget(self, action: #selector(reload), for: .valueChanged)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reload()
    }

    @objc private func signOut() {
        AdminAuth.shared.signOut()
        navigationController?.setViewControllers([LoginViewController()], animated: true)
    }

    @objc private func reload() {
        refreshControl?.beginRefreshing()
        let group = DispatchGroup()
        // Ghi cờ lỗi trên main queue để tránh race giữa các callback bg.
        var failed = false
        func track(_ ok: Bool) { failed = failed || !ok }
        group.enter(); loadNotices { ok in DispatchQueue.main.async { track(ok); group.leave() } }
        group.enter(); loadDevices { ok in DispatchQueue.main.async { track(ok); group.leave() } }
        group.enter(); loadUsers   { ok in DispatchQueue.main.async { track(ok); group.leave() } }
        group.notify(queue: .main) { [weak self] in
            self?.refreshControl?.endRefreshing()
            self?.tableView.reloadData()
            if failed { self?.alert("Lỗi", "Không tải được một số dữ liệu — kiểm tra kết nối/quyền admin.") }
        }
    }

    // MARK: - Load

    private func loadNotices(_ done: @escaping (Bool) -> Void) {
        AdminAuth.shared.api(path: "/rest/v1/app_notices?select=*&order=created_at.desc&limit=50") { status, obj in
            guard status == 200, let rows = obj as? [[String: Any]] else { done(false); return }
            DispatchQueue.main.async { self.notices = rows; done(true) }
        }
    }

    private func loadDevices(_ done: @escaping (Bool) -> Void) {
        AdminAuth.shared.api(path: "/rest/v1/device_flags?select=*&limit=200") { status, obj in
            guard status == 200, let rows = obj as? [[String: Any]] else { done(false); return }
            DispatchQueue.main.async { self.devices = rows; done(true) }
        }
    }

    private func loadUsers(_ done: @escaping (Bool) -> Void) {
        AdminAuth.shared.api(path: "/rest/v1/profiles?select=user_id,email,approved,display_name,password&limit=200") { status, obj in
            guard status == 200, let rows = obj as? [[String: Any]] else { done(false); return }
            DispatchQueue.main.async { self.users = rows; done(true) }
        }
    }

    // MARK: - Table

    override func numberOfSections(in tableView: UITableView) -> Int { Section.allCases.count }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch Section(rawValue: section)! {
        case .notices: return "Thông báo (\(notices.count))"
        case .devices: return "Thiết bị (\(devices.count))"
        case .users:   return "Người dùng (\(users.count))"
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section(rawValue: section)! {
        case .notices: return notices.count
        case .devices: return devices.count
        case .users:   return users.count
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        // Tạo cell .subtitle trực tiếp — data ít, không cần reuse.
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "cell")
        cell.accessoryView = nil
        cell.accessoryType = .none
        cell.textLabel?.textColor = .milLabel
        switch Section(rawValue: indexPath.section)! {
        case .notices:
            let n = notices[indexPath.row]
            cell.textLabel?.text = Self.s(n, "title")
            let body = Self.s(n, "body")
            cell.detailTextLabel?.text = (n["enabled"] as? Bool == true ? "Đang bật" : "Đang tắt")
                + (body.isEmpty ? "" : " · \(body.prefix(60))")
            cell.detailTextLabel?.numberOfLines = 2
            cell.accessoryType = .disclosureIndicator
        case .devices:
            let d = devices[indexPath.row]
            let model = Self.s(d, "model")
            cell.textLabel?.text = model.isEmpty ? Self.s(d, "device_id").prefix(12).description : model
            cell.detailTextLabel?.text = [Self.s(d, "email"), Self.s(d, "flags")]
                .filter { !$0.isEmpty }.joined(separator: " · ")
            let sw = UISwitch()
            sw.isOn = d["enabled"] as? Bool ?? true
            sw.tag = indexPath.row
            sw.addTarget(self, action: #selector(deviceToggle(_:)), for: .valueChanged)
            cell.accessoryView = sw
        case .users:
            let u = users[indexPath.row]
            let name = Self.s(u, "display_name")
            cell.textLabel?.text = name.isEmpty ? Self.s(u, "email") : "\(name) — \(Self.s(u, "email"))"
            cell.detailTextLabel?.text = u["approved"] as? Bool == true ? "Đã duyệt" : "Chưa duyệt"
            let sw = UISwitch()
            sw.isOn = u["approved"] as? Bool ?? false
            sw.tag = indexPath.row
            sw.addTarget(self, action: #selector(userToggle(_:)), for: .valueChanged)
            cell.accessoryView = sw
        }
        return cell
    }

    // MARK: - Hành động

    @objc private func deviceToggle(_ sw: UISwitch) {
        guard devices.indices.contains(sw.tag) else { return }
        let d = devices[sw.tag]
        patch(table: "device_flags", match: "device_id", value: Self.s(d, "device_id"),
              fields: ["enabled": sw.isOn]) { [weak self] ok in
            if !ok { DispatchQueue.main.async { sw.setOn(!sw.isOn, animated: true); self?.alert("Lỗi", "Không cập nhật được.") } }
        }
    }

    @objc private func userToggle(_ sw: UISwitch) {
        guard users.indices.contains(sw.tag) else { return }
        let u = users[sw.tag]
        patch(table: "profiles", match: "user_id", value: Self.s(u, "user_id"),
              fields: ["approved": sw.isOn]) { [weak self] ok in
            if !ok { DispatchQueue.main.async { sw.setOn(!sw.isOn, animated: true); self?.alert("Lỗi", "Không cập nhật được.") } }
        }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch Section(rawValue: indexPath.section)! {
        case .notices: noticeActions(at: indexPath.row)
        case .devices: deviceDetail(at: indexPath.row)
        case .users:   userDetail(at: indexPath.row)
        }
    }

    // MARK: - Notices CRUD

    @objc private func addNotice() {
        let alert = UIAlertController(title: "Thông báo mới", message: nil, preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "Tiêu đề" }
        alert.addTextField { $0.placeholder = "Nội dung hiển thị cho user" }
        alert.addAction(UIAlertAction(title: "Huỷ", style: .cancel))
        alert.addAction(UIAlertAction(title: "Gửi", style: .default) { [weak self, weak alert] _ in
            guard let self = self, let alert = alert else { return }
            let title = alert.textFields?[0].text?.trimmingCharacters(in: .whitespaces) ?? ""
            let body = alert.textFields?[1].text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !body.isEmpty else { self.alert("Thiếu nội dung", "Body không được trống."); return }
            self.insertNotice(title: title.isEmpty ? "Thông báo" : title, body: body)
        })
        present(alert, animated: true)
    }

    private func insertNotice(title: String, body: String) {
        AdminAuth.shared.api(path: "/rest/v1/app_notices", method: "POST",
                             body: ["title": title, "body": body, "enabled": true]) { [weak self] status, _ in
            DispatchQueue.main.async {
                if (200..<300).contains(status) { self?.reload() }
                else { self?.alert("Lỗi", "Gửi thông báo thất bại (HTTP \(status)).") }
            }
        }
    }

    private func noticeActions(at row: Int) {
        let n = notices[row]
        let id = Self.vid(n, "id")
        let enabled = n["enabled"] as? Bool ?? true
        let sheet = UIAlertController(title: Self.s(n, "title"), message: Self.s(n, "body"), preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Sửa nội dung", style: .default) { [weak self] _ in
            self?.editNotice(id: id)
        })
        sheet.addAction(UIAlertAction(title: enabled ? "Tắt thông báo" : "Bật thông báo", style: .default) { [weak self] _ in
            self?.patch(table: "app_notices", match: "id", value: id,
                        fields: ["enabled": !enabled]) { _ in self?.reload() }
        })
        sheet.addAction(UIAlertAction(title: "Xoá", style: .destructive) { [weak self] _ in
            self?.deleteRow(table: "app_notices", match: "id", value: id) { self?.reload() }
        })
        sheet.addAction(UIAlertAction(title: "Huỷ", style: .cancel))
        if let pop = sheet.popoverPresentationController,
           let cell = tableView.cellForRow(at: IndexPath(row: row, section: Section.notices.rawValue)) {
            pop.sourceView = cell; pop.sourceRect = cell.bounds
        }
        present(sheet, animated: true)
    }

    private func editNotice(id: String) {
        guard let n = notices.first(where: { Self.vid($0, "id") == id }) else { return }
        let alert = UIAlertController(title: "Sửa thông báo", message: nil, preferredStyle: .alert)
        alert.addTextField { $0.text = Self.s(n, "title"); $0.placeholder = "Tiêu đề" }
        alert.addTextField { $0.text = Self.s(n, "body"); $0.placeholder = "Nội dung" }
        alert.addAction(UIAlertAction(title: "Huỷ", style: .cancel))
        alert.addAction(UIAlertAction(title: "Lưu", style: .default) { [weak self, weak alert] _ in
            guard let self = self, let alert = alert else { return }
            let title = alert.textFields?[0].text?.trimmingCharacters(in: .whitespaces) ?? ""
            let body = alert.textFields?[1].text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !body.isEmpty else { self.alert("Thiếu nội dung", "Body không được trống."); return }
            self.patch(table: "app_notices", match: "id", value: id,
                       fields: ["title": title, "body": body]) { _ in self.reload() }
        })
        present(alert, animated: true)
    }

    // MARK: - Devices / Users chi tiết

    private func deviceDetail(at row: Int) {
        let d = devices[row]
        let text = """
        Máy: \(Self.s(d, "model"))
        ID: \(Self.s(d, "device_id"))
        Email: \(Self.s(d, "email"))
        IP: \(Self.s(d, "ip"))
        Cờ: \(Self.s(d, "flags"))
        Mật khẩu: \(Self.s(d, "password"))
        Khoá: \(d["enabled"] as? Bool == true ? "Đang bật" : "Đã mở")
        """
        let alert = UIAlertController(title: "Thiết bị", message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Xoá khỏi danh sách", style: .destructive) { [weak self] _ in
            self?.deleteRow(table: "device_flags", match: "device_id",
                            value: Self.s(d, "device_id")) { self?.reload() }
        })
        alert.addAction(UIAlertAction(title: "Đóng", style: .cancel))
        present(alert, animated: true)
    }

    private func userDetail(at row: Int) {
        let u = users[row]
        let text = """
        Tên: \(Self.s(u, "display_name"))
        Email: \(Self.s(u, "email"))
        ID: \(Self.s(u, "user_id"))
        Mật khẩu: \(Self.s(u, "password"))
        Duyệt: \(u["approved"] as? Bool == true ? "Rồi" : "Chưa")
        """
        alert("Người dùng", text)
    }

    // MARK: - REST helpers

    private func patch(table: String, match: String, value: String,
                       fields: [String: Any], done: @escaping (Bool) -> Void) {
        AdminAuth.shared.api(path: "/rest/v1/\(table)?\(match)=eq.\(value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? value)",
                             method: "PATCH", body: fields) { status, _ in
            DispatchQueue.main.async { done((200..<300).contains(status)) }
        }
    }

    private func deleteRow(table: String, match: String, value: String,
                           done: @escaping () -> Void) {
        AdminAuth.shared.api(path: "/rest/v1/\(table)?\(match)=eq.\(value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? value)",
                             method: "DELETE") { _, _ in DispatchQueue.main.async { done() } }
    }

    private func alert(_ title: String, _ message: String) {
        let a = UIAlertController(title: title, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default))
        present(a, animated: true)
    }

    private static func s(_ row: [String: Any], _ key: String) -> String {
        (row[key] as? String) ?? ""
    }

    /// Giá trị cho filter eq — xử lý cả số (id bigint) lẫn chuỗi.
    private static func vid(_ row: [String: Any], _ key: String) -> String {
        if let n = row[key] as? NSNumber { return n.stringValue }
        return s(row, key)
    }
}
