import UIKit

/// Màn hình bộ chỉnh âm: công tắc, preset và EQ đồ hoạ — dựng bằng UITableView
/// (tự co giãn, cuộn mượt) thay cho layout scroll+stack thủ công trước đây.
/// EQ chạy trên cùng tap âm thanh với reverb/cảm ứng nhạc nên áp dụng từ ngay khi đang phát.
final class EqualizerViewController: UITableViewController {
    /// tag của slider → khoá cài đặt: 0 = bass, 1 = treble, 2+i = dải graphic thứ i.
    private var valueLabels: [Int: UILabel] = [:]

    init() { super.init(style: .grouped) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = L("Bộ chỉnh âm")
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = Theme.groupedBackground
        tableView.backgroundColor = Theme.groupedBackground
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        tableView.register(EQSliderCell.self, forCellReuseIdentifier: "slider")
        tableView.estimatedRowHeight = 52
        tableView.rowHeight = UITableView.automaticDimension
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: EQManager.changed, object: nil)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    // MARK: - Cấu trúc bảng

    override func numberOfSections(in tableView: UITableView) -> Int { return 5 }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return L("Bộ chỉnh âm")
        case 1: return "Preset"
        case 2: return L("Bass & Treble")
        case 3: return L("Graphic EQ (10 dải)")
        default: return nil
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        return section == 4
            ? L("EQ xử lý trực tiếp trên luồng âm thanh — áp dụng ngay cả khi đang phát. Chỉ hoạt động với bài phát qua app (YouTube, Deezer, Tidal).")
            : nil
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return 2          // bật/tắt + AutoEq
        case 1: return EQPreset.all.count
        case 2: return 2          // bass, treble
        case 3: return EQKernel.frequencies.count
        default: return 2         // reverb + không gian
        }
    }

    // MARK: - Cell

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch indexPath.section {
        case 0:
            let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
            cell.backgroundColor = Theme.card
            if indexPath.row == 0 {
                cell.textLabel?.text = L("Bật bộ chỉnh âm")
                cell.selectionStyle = .none
                let sw = M3Switch()
                sw.isOn = EQManager.enabled
                sw.addTarget(self, action: #selector(enableChanged(_:)), for: .valueChanged)
                cell.accessoryView = sw
            } else {
                let detail = UITableViewCell(style: .value1, reuseIdentifier: "eqDetail")
                detail.backgroundColor = Theme.card
                detail.selectionStyle = .default
                detail.accessoryType = .disclosureIndicator
                detail.textLabel?.text = "AutoEq"
                if let p = AutoEq.profile(id: EQManager.autoEqId) {
                    detail.detailTextLabel?.text = p.name
                } else {
                    detail.detailTextLabel?.text = L("Chọn mẫu tai nghe")
                }
                detail.textLabel?.font = Theme.semibold(16)
                detail.textLabel?.textColor = Theme.primaryText
                detail.detailTextLabel?.font = Theme.regular(13)
                detail.detailTextLabel?.textColor = Theme.secondaryText
                return detail
            }
            cell.textLabel?.font = Theme.semibold(16)
            cell.textLabel?.textColor = Theme.primaryText
            cell.detailTextLabel?.font = Theme.regular(13)
            cell.detailTextLabel?.textColor = Theme.secondaryText
            return cell

        case 1:
            let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
            cell.backgroundColor = Theme.card
            let preset = EQPreset.all[indexPath.row]
            cell.textLabel?.text = preset.name
            cell.textLabel?.font = Theme.semibold(16)
            cell.textLabel?.textColor = Theme.primaryText
            cell.accessoryType = preset.id == EQManager.preset.id ? .checkmark : .none
            cell.tintColor = Theme.accent
            return cell

        case 4:
            if indexPath.row == 0 {
                let cell = UITableViewCell(style: .value1, reuseIdentifier: "eqReverb")
                cell.backgroundColor = Theme.card
                cell.textLabel?.text = "Reverb"
                cell.textLabel?.font = Theme.semibold(16)
                cell.textLabel?.textColor = Theme.primaryText
                cell.detailTextLabel?.text = ReverbSettings.enabled ? L("Đang bật") : L("Tắt")
                cell.detailTextLabel?.font = Theme.regular(13)
                cell.detailTextLabel?.textColor = Theme.secondaryText
                cell.accessoryType = .disclosureIndicator
                return cell
            }
            let cell = UITableViewCell(style: .value1, reuseIdentifier: "eqSpatial")
            cell.backgroundColor = Theme.card
            cell.selectionStyle = .none
            cell.textLabel?.text = L("Không gian")
            cell.textLabel?.font = Theme.semibold(16)
            cell.textLabel?.textColor = Theme.primaryText
            cell.detailTextLabel?.text = SpatialSettings.enabled ? L("Đang bật") : L("Tắt")
            cell.detailTextLabel?.font = Theme.regular(13)
            cell.detailTextLabel?.textColor = Theme.secondaryText
            let sw = M3Switch()
            sw.isOn = SpatialSettings.enabled
            sw.addTarget(self, action: #selector(spatialChanged(_:)), for: .valueChanged)
            cell.accessoryView = sw
            return cell

        default:
            // Section 2 (bass/treble) và 3 (graphic EQ): hàng slider.
            let cell = tableView.dequeueReusableCell(withIdentifier: "slider", for: indexPath) as! EQSliderCell
            let tag: Int
            let title: String
            let value: Float
            let stepText: (Float) -> String
            if indexPath.section == 2 {
                tag = indexPath.row            // 0 = bass, 1 = treble
                title = indexPath.row == 0 ? "Bass" : "Treble"
                value = indexPath.row == 0 ? EQManager.bass : EQManager.treble
                stepText = { String(format: "%+.1f dB", $0) }
            } else {
                tag = 2 + indexPath.row        // 2...11 = 10 dải graphic
                title = eqFreqLabel(indexPath.row)
                value = EQManager.bandOffsets[indexPath.row]
                stepText = { $0 == 0 ? "0" : String(format: "%+.0f", $0) }
            }
            cell.configure(title: title, tag: tag, value: value, text: stepText(value), onChange: sliderChanged)
            valueLabels[tag] = cell.valueLabel
            return cell
        }
    }

    // MARK: - Tương tác

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch indexPath.section {
        case 0 where indexPath.row == 1:
            navigationController?.pushViewController(AutoEqPickerViewController(), animated: true)
        case 1:
            EQManager.presetId = EQPreset.all[indexPath.row].id
            EQManager.bandOffsets = EQManager.zeroBands
        case 4:
            if indexPath.row == 0 { ReverbPanelViewController.present(from: self) }
        default:
            break
        }
    }

    @objc private func enableChanged(_ sender: M3Switch) {
        EQManager.enabled = sender.isOn
    }

    @objc private func spatialChanged(_ sender: M3Switch) {
        SpatialSettings.enabled = sender.isOn
        if let c = tableView.cellForRow(at: IndexPath(row: 1, section: 4)) {
            c.detailTextLabel?.text = SpatialSettings.enabled ? L("Đang bật") : L("Tắt")
        }
    }

    @objc private func sliderChanged(_ sender: UISlider) {
        let db = (sender.value * 10).rounded() / 10
        switch sender.tag {
        case 0:
            EQManager.bass = db
            valueLabels[0]?.text = String(format: "%+.1f dB", db)
        case 1:
            EQManager.treble = db
            valueLabels[1]?.text = String(format: "%+.1f dB", db)
        default:
            let i = sender.tag - 2
            guard i >= 0, i < EQManager.bandOffsets.count else { return }
            var bands = EQManager.bandOffsets
            bands[i] = db
            EQManager.bandOffsets = bands
            valueLabels[sender.tag]?.text = db == 0 ? "0" : String(format: "%+.0f", db)
        }
    }

    /// Cập nhật chỗ nhìn thấy được mà không reload cả bảng — reload giữa chừng sẽ
    /// giật slider đang kéo. Chỉ reload section Preset (checkmark) khi cần.
    @objc private func refresh() {
        if let c = tableView.cellForRow(at: IndexPath(row: 0, section: 0)),
           let sw = c.accessoryView as? M3Switch {
            sw.isOn = EQManager.enabled
        }
        if let c = tableView.cellForRow(at: IndexPath(row: 1, section: 0)) {
            if let p = AutoEq.profile(id: EQManager.autoEqId) {
                c.detailTextLabel?.text = p.name
            } else {
                c.detailTextLabel?.text = L("Chọn mẫu tai nghe")
            }
        }
        if let c = tableView.cellForRow(at: IndexPath(row: 0, section: 4)) {
            c.detailTextLabel?.text = ReverbSettings.enabled ? L("Đang bật") : L("Tắt")
        }
        if let c = tableView.cellForRow(at: IndexPath(row: 1, section: 4)) {
            c.detailTextLabel?.text = SpatialSettings.enabled ? L("Đang bật") : L("Tắt")
        }
        tableView.reloadSections(IndexSet(integer: 1), with: .none)
    }
}

/// Nhãn tần số ngắn cho từng dải graphic EQ (Hz → "32", "1K", "16K"…).
private func eqFreqLabel(_ i: Int) -> String {
    let hz = EQKernel.frequencies[i]
    if hz >= 1000 { return String(format: "%.0fK", hz / 1000) }
    return String(format: "%.0f", hz)
}

/// Ô bảng chứa một slider ngang ±12 dB + nhãn giá trị — dùng cho Bass/Treble/Graphic EQ.
private final class EQSliderCell: UITableViewCell {
    let valueLabel = UILabel()
    let slider = UISlider()
    private let nameLabel = UILabel()
    var onChange: ((UISlider) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = Theme.card
        selectionStyle = .none

        nameLabel.font = Theme.semibold(15)
        nameLabel.textColor = Theme.primaryText
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(nameLabel)

        valueLabel.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
        valueLabel.textColor = Theme.accent
        valueLabel.textAlignment = .right
        valueLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(valueLabel)

        slider.minimumValue = -12
        slider.maximumValue = 12
        slider.minimumTrackTintColor = Theme.accent
        slider.addTarget(self, action: #selector(sliderMoved(_:)), for: .valueChanged)
        slider.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(slider)

        NSLayoutConstraint.activate([
            nameLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            nameLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            valueLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            valueLabel.centerYAnchor.constraint(equalTo: nameLabel.centerYAnchor),
            valueLabel.widthAnchor.constraint(equalToConstant: 56),
            slider.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 8),
            slider.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            slider.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            slider.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func sliderMoved(_ slider: UISlider) {
        onChange?(slider)
    }

    func configure(title: String, tag: Int, value: Float, text: String, onChange: ((UISlider) -> Void)?) {
        nameLabel.text = title
        slider.tag = tag
        slider.value = value
        valueLabel.text = text
        self.onChange = onChange
    }
}

/// Màn chọn mẫu tai nghe cho AutoEq: "Không dùng" + danh sách over-ear / in-ear.
final class AutoEqPickerViewController: UITableViewController {
    private var overEar: [AutoEqProfile] = []
    private var inEar: [AutoEqProfile] = []

    init() { super.init(style: .grouped) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "AutoEq"
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = Theme.groupedBackground
        tableView.backgroundColor = Theme.groupedBackground
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "AutoEqCell")
        overEar = AutoEq.all.filter { $0.kind == .overEar }
        inEar = AutoEq.all.filter { $0.kind == .inEar }
    }

    override func numberOfSections(in tableView: UITableView) -> Int { return 3 }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 1: return L("Over-ear")
        case 2: return L("In-ear / earbud")
        default: return nil
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return 1
        case 1: return overEar.count
        default: return inEar.count
        }
    }

    private func profile(at indexPath: IndexPath) -> AutoEqProfile? {
        if indexPath.section == 1 { return overEar[indexPath.row] }
        if indexPath.section == 2 { return inEar[indexPath.row] }
        return nil
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "AutoEqCell", for: indexPath)
        cell.backgroundColor = Theme.card
        let current = EQManager.autoEqId
        if let p = profile(at: indexPath) {
            cell.textLabel?.text = p.name
            cell.accessoryType = p.id == current ? .checkmark : .none
        } else {
            cell.textLabel?.text = L("Không dùng")
            cell.detailTextLabel?.text = nil
            cell.accessoryType = current.isEmpty ? .checkmark : .none
        }
        cell.textLabel?.font = Theme.regular(16)
        cell.textLabel?.textColor = Theme.primaryText
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        EQManager.autoEqId = profile(at: indexPath)?.id ?? ""
        tableView.reloadData()
        navigationController?.popViewController(animated: true)
    }
}
