import UIKit

/// Màn hình bộ chỉnh âm: công tắc, 8 preset (port từ LovelyMusic) và hai thanh Bass/Treble.
/// EQ chạy trên cùng tap âm thanh với reverb/cảm ứng nhạc nên áp dụng từ ngay khi đang phát.
final class EqualizerViewController: UIViewController {
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private var presetButtons: [UIButton] = []
    private var bassValue = UILabel()
    private var trebleValue = UILabel()
    private var bassSlider = UISlider()
    private var trebleSlider = UISlider()
    private var enabledSwitch = M3Switch()
    private var eqFaders: [GraphicFader] = []
    private var eqValues: [UILabel] = []
    private var autoEqLabel = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = L("Bộ chỉnh âm")
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = Theme.groupedBackground

        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.alwaysBounceVertical = true
        view.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -30),
            stack.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -20)
        ])

        buildEnableCard()
        buildAutoEqCard()
        buildPresetCard()
        // Trả view về rồi mới gán vào property — tránh truyền self.property vào method của self
        // (gây xung đột exclusivity động → crash SIGABRT trên một số máy).
        let bass = buildBandCard(title: L("Bass"), key: "bass")
        bassValue = bass.value
        bassSlider = bass.slider
        let treble = buildBandCard(title: L("Treble"), key: "treble")
        trebleValue = treble.value
        trebleSlider = treble.slider
        buildGraphicEQCard()
        buildReverbCard()
        buildHint()
        refresh()

        NotificationCenter.default.addObserver(self, selector: #selector(refresh),
                                               name: EQManager.changed, object: nil)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    // MARK: - Các khối giao diện

    private func card() -> UIView {
        let v = UIView()
        v.translatesAutoresizingMaskIntoConstraints = false
        v.backgroundColor = Theme.card
        v.layer.cornerRadius = 20
        v.layer.borderWidth = 0.5
        v.layer.borderColor = Theme.separator.cgColor
        return v
    }

    private func buildEnableCard() {
        let c = card()
        let row = UIView()
        row.translatesAutoresizingMaskIntoConstraints = false
        c.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: c.topAnchor, constant: 14),
            row.bottomAnchor.constraint(equalTo: c.bottomAnchor, constant: -14),
            row.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 16),
            row.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -16)
        ])
        let icon = UIImageView(image: Icons.sfsymbol("slider.horizontal.3")?.withRenderingMode(.alwaysTemplate))
        icon.tintColor = Theme.accent
        icon.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(icon)
        let label = UILabel()
        label.text = L("Bật bộ chỉnh âm")
        label.font = Theme.bold(16)
        label.textColor = Theme.primaryText
        label.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(label)
        enabledSwitch.translatesAutoresizingMaskIntoConstraints = false
        enabledSwitch.isOn = EQManager.enabled
        enabledSwitch.addTarget(self, action: #selector(enableChanged(_:)), for: .valueChanged)
        row.addSubview(enabledSwitch)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            icon.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 26),
            icon.heightAnchor.constraint(equalToConstant: 26),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 12),
            label.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            enabledSwitch.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            enabledSwitch.centerYAnchor.constraint(equalTo: row.centerYAnchor)
        ])
        stack.addArrangedSubview(c)
    }

    /// Thẻ chọn profile AutoEq (hiệu chỉnh theo mẫu tai nghe) — datanic EQ tham số, chạy cùng kernel.
    private func buildAutoEqCard() {
        let c = card()
        let tap = UITapGestureRecognizer(target: self, action: #selector(autoEqTapped))
        c.addGestureRecognizer(tap)
        c.isUserInteractionEnabled = true

        let icon = UIImageView(image: Icons.sfsymbol("headphones")?.withRenderingMode(.alwaysTemplate))
        icon.tintColor = Theme.accent
        icon.translatesAutoresizingMaskIntoConstraints = false
        c.addSubview(icon)

        let title = UILabel()
        title.text = "AutoEq"
        title.font = Theme.bold(16)
        title.textColor = Theme.primaryText
        title.translatesAutoresizingMaskIntoConstraints = false
        c.addSubview(title)

        autoEqLabel.font = Theme.regular(13)
        autoEqLabel.textColor = Theme.secondaryText
        autoEqLabel.numberOfLines = 0
        autoEqLabel.translatesAutoresizingMaskIntoConstraints = false
        c.addSubview(autoEqLabel)

        let chevron = UIImageView(image: Icons.sfsymbol("chevron.right")?.withRenderingMode(.alwaysTemplate))
        chevron.tintColor = Theme.secondaryText
        chevron.translatesAutoresizingMaskIntoConstraints = false
        c.addSubview(chevron)

        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 16),
            icon.centerYAnchor.constraint(equalTo: c.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 26),
            icon.heightAnchor.constraint(equalToConstant: 26),
            title.topAnchor.constraint(equalTo: c.topAnchor, constant: 12),
            title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 12),
            autoEqLabel.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),
            autoEqLabel.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            autoEqLabel.trailingAnchor.constraint(equalTo: chevron.leadingAnchor, constant: -8),
            autoEqLabel.bottomAnchor.constraint(equalTo: c.bottomAnchor, constant: -12),
            chevron.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -16),
            chevron.centerYAnchor.constraint(equalTo: c.centerYAnchor),
            chevron.widthAnchor.constraint(equalToConstant: 12),
            chevron.heightAnchor.constraint(equalToConstant: 20)
        ])
        stack.addArrangedSubview(c)
    }

    private func buildPresetCard() {
        let c = card()
        let title = UILabel()
        title.text = L("Preset")
        title.font = Theme.bold(15)
        title.textColor = Theme.secondaryText
        title.translatesAutoresizingMaskIntoConstraints = false
        c.addSubview(title)
        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: c.topAnchor, constant: 14),
            title.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 16)
        ])

        let grid = UIStackView()
        grid.axis = .vertical
        grid.spacing = 8
        grid.translatesAutoresizingMaskIntoConstraints = false
        c.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 12),
            grid.bottomAnchor.constraint(equalTo: c.bottomAnchor, constant: -14),
            grid.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 12),
            grid.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -12)
        ])

        var rowStack: UIStackView?
        for (i, preset) in EQPreset.all.enumerated() {
            if i % 2 == 0 {
                let rs = UIStackView()
                rs.axis = .horizontal
                rs.spacing = 8
                rs.distribution = .fillEqually
                grid.addArrangedSubview(rs)
                rowStack = rs
            }
            let b = UIButton(type: .system)
            b.tag = i
            b.setTitle("  \(preset.name)", for: .normal)
            b.titleLabel?.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
            b.setImage(Icons.sfsymbol(preset.icon, size: 15), for: .normal)
            b.tintColor = .white
            b.backgroundColor = Theme.secondaryText.withAlphaComponent(0.15)
            b.layer.cornerRadius = 12
            b.contentEdgeInsets = UIEdgeInsets(top: 10, left: 8, bottom: 10, right: 8)
            b.addTarget(self, action: #selector(presetTapped(_:)), for: .touchUpInside)
            rowStack?.addArrangedSubview(b)
            presetButtons.append(b)
        }
        stack.addArrangedSubview(c)
    }

    private func buildBandCard(title: String, key: String) -> (value: UILabel, slider: UISlider) {
        let valueLabel = UILabel()
        let slider = UISlider()
        let c = card()
        let t = UILabel()
        t.text = title
        t.font = Theme.bold(15)
        t.textColor = Theme.primaryText
        t.translatesAutoresizingMaskIntoConstraints = false
        c.addSubview(t)
        valueLabel.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        valueLabel.textColor = Theme.accent
        valueLabel.textAlignment = .right
        valueLabel.translatesAutoresizingMaskIntoConstraints = false
        c.addSubview(valueLabel)
        slider.minimumValue = -12
        slider.maximumValue = 12
        slider.value = key == "bass" ? EQManager.bass : EQManager.treble
        slider.minimumTrackTintColor = Theme.accent
        slider.translatesAutoresizingMaskIntoConstraints = false
        slider.addTarget(self, action: #selector(sliderChanged(_:)), for: .valueChanged)
        c.addSubview(slider)
        NSLayoutConstraint.activate([
            t.topAnchor.constraint(equalTo: c.topAnchor, constant: 14),
            t.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 16),
            valueLabel.centerYAnchor.constraint(equalTo: t.centerYAnchor),
            valueLabel.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -16),
            valueLabel.widthAnchor.constraint(equalToConstant: 52),
            slider.topAnchor.constraint(equalTo: t.bottomAnchor, constant: 10),
            slider.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 16),
            slider.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -16),
            slider.bottomAnchor.constraint(equalTo: c.bottomAnchor, constant: -14)
        ])
        stack.addArrangedSubview(c)
        return (valueLabel, slider)
    }

    /// Graphic EQ 10 dải: mỗi cột một fader dọc ±12 dB, nhãn tần số bên dưới.
    private func buildGraphicEQCard() {
        let c = card()
        let title = UILabel()
        title.text = L("Graphic EQ (10 dải)")
        title.font = Theme.bold(15)
        title.textColor = Theme.secondaryText
        title.translatesAutoresizingMaskIntoConstraints = false
        c.addSubview(title)
        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: c.topAnchor, constant: 14),
            title.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 16)
        ])

        let row = UIStackView()
        row.axis = .horizontal
        row.distribution = .fillEqually
        row.spacing = 2
        row.translatesAutoresizingMaskIntoConstraints = false
        c.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 10),
            row.bottomAnchor.constraint(equalTo: c.bottomAnchor, constant: -14),
            row.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 10),
            row.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -10),
            row.heightAnchor.constraint(equalToConstant: 190)
        ])

        for i in 0..<EQKernel.frequencies.count {
            let col = UIStackView()
            col.axis = .vertical
            col.spacing = 2

            let val = UILabel()
            val.font = UIFont.systemFont(ofSize: 9, weight: .semibold)
            val.textColor = Theme.accent
            val.textAlignment = .center
            val.text = "0"

            let fader = GraphicFader()
            fader.tag = i
            fader.addTarget(self, action: #selector(eqFaderChanged(_:)), for: .valueChanged)

            let freq = UILabel()
            freq.font = UIFont.systemFont(ofSize: 9, weight: .medium)
            freq.textColor = Theme.secondaryText
            freq.textAlignment = .center
            freq.text = eqFreqLabel(i)

            col.addArrangedSubview(val)
            col.addArrangedSubview(fader)
            col.addArrangedSubview(freq)
            row.addArrangedSubview(col)
            eqFaders.append(fader)
            eqValues.append(val)
        }
        stack.addArrangedSubview(c)
    }

    /// Thẻ reverb dùng chung với bảng nổi ở Now Playing — điều khiển trực tiếp trên luồng âm thanh.
    private func buildReverbCard() {
        let c = card()
        let controls = ReverbControlsView()
        controls.translatesAutoresizingMaskIntoConstraints = false
        c.addSubview(controls)
        NSLayoutConstraint.activate([
            controls.topAnchor.constraint(equalTo: c.topAnchor, constant: 10),
            controls.bottomAnchor.constraint(equalTo: c.bottomAnchor, constant: -10),
            controls.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 12),
            controls.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -12)
        ])
        stack.addArrangedSubview(c)
    }

    private func buildHint() {
        let l = UILabel()
        l.text = L("EQ xử lý trực tiếp trên luồng âm thanh — áp dụng ngay cả khi đang phát, không cần tải lại bài. Chỉ hoạt động với bài phát qua app (YouTube, Deezer, Tidal).")
        l.font = Theme.regular(12)
        l.textColor = Theme.secondaryText
        l.numberOfLines = 0
        stack.addArrangedSubview(l)
    }

    // MARK: - Sự kiện

    @objc private func autoEqTapped() {
        navigationController?.pushViewController(AutoEqPickerViewController(), animated: true)
    }

    @objc private func enableChanged(_ sender: M3Switch) {
        EQManager.enabled = sender.isOn
    }

    @objc private func presetTapped(_ sender: UIButton) {
        EQManager.presetId = EQPreset.all[sender.tag].id
        EQManager.bandOffsets = EQManager.zeroBands
    }

    @objc private func eqFaderChanged(_ sender: GraphicFader) {
        var bands = EQManager.bandOffsets
        bands[sender.tag] = sender.value
        EQManager.bandOffsets = bands
        eqValues[sender.tag].text = sender.value == 0 ? "0" : String(format: "%+.0f", sender.value)
    }

    @objc private func sliderChanged(_ sender: UISlider) {
        let db = (sender.value * 10).rounded() / 10
        if sender === bassSlider {
            EQManager.bass = db
            bassValue.text = String(format: "%+.1f dB", db)
        } else {
            EQManager.treble = db
            trebleValue.text = String(format: "%+.1f dB", db)
        }
    }

    @objc private func refresh() {
        enabledSwitch.isOn = EQManager.enabled
        if let p = AutoEq.profile(id: EQManager.autoEqId) {
            autoEqLabel.text = L("Đang dùng: ") + p.name
        } else {
            autoEqLabel.text = L("Chọn mẫu tai nghe để hiệu chỉnh theo đường tần AutoEq (bù đúng độ lệch của tai nghe đó).")
        }
        let current = EQManager.preset.id
        for (i, b) in presetButtons.enumerated() {
            let on = EQPreset.all[i].id == current
            b.backgroundColor = on ? Theme.accent : Theme.secondaryText.withAlphaComponent(0.15)
            b.setTitleColor(on ? .white : Theme.primaryText, for: .normal)
        }
        bassValue.text = String(format: "%+.1f dB", EQManager.bass)
        trebleValue.text = String(format: "%+.1f dB", EQManager.treble)
        bassSlider.value = EQManager.bass
        trebleSlider.value = EQManager.treble
        for (i, fader) in eqFaders.enumerated() {
            fader.value = EQManager.bandOffsets[i]
            eqValues[i].text = fader.value == 0 ? "0" : String(format: "%+.0f", fader.value)
        }
    }
}

/// Nhãn tần số ngắn cho từng dải graphic EQ (Hz → "32", "1K", "16K"…).
private func eqFreqLabel(_ i: Int) -> String {
    let hz = EQKernel.frequencies[i]
    if hz >= 1000 { return String(format: "%.0fK", hz / 1000) }
    return String(format: "%.0f", hz)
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

/// Fader dọc tối giản cho graphic EQ: kéo lên = tăng, kéo xuống = giảm, 0 dB ở giữa.
/// Dùng UIControl + pan thay vì xoay UISlider để giữ hit-test và cuộn trang ổn định.
private final class GraphicFader: UIControl {
    var value: Float = 0 {
        didSet {
            value = max(-12, min(12, value))
            layoutThumb()
        }
    }
    private let track = UIView()
    private let thumb = UIView()
    private var startValue: Float = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        track.backgroundColor = Theme.separator
        track.layer.cornerRadius = 1
        thumb.backgroundColor = Theme.accent
        thumb.layer.cornerRadius = 3
        thumb.layer.shadowColor = UIColor.black.cgColor
        thumb.layer.shadowOpacity = 0.25
        thumb.layer.shadowRadius = 2
        thumb.layer.shadowOffset = CGSize(width: 0, height: 1)
        addSubview(track)
        addSubview(thumb)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        addGestureRecognizer(pan)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        track.frame = CGRect(x: (w - 3) / 2, y: 0, width: 3, height: bounds.height)
        thumb.frame = CGRect(x: 0, y: 0, width: w, height: 14)
        layoutThumb()
    }

    private func layoutThumb() {
        guard bounds.height > 0 else { return }
        // value -12 → đáy, +12 → đỉnh
        let t = CGFloat(0.5 - Double(value) / 24.0)
        thumb.center = CGPoint(x: bounds.midX, y: t * bounds.height)
    }

    @objc private func panned(_ g: UIPanGestureRecognizer) {
        switch g.state {
        case .began:
            startValue = value
            sendActions(for: .touchDown)
        case .changed:
            let dy = g.translation(in: self).y
            let range = max(1, bounds.height - thumb.bounds.height)
            value = startValue + Float(-dy / range * 24)
            sendActions(for: .valueChanged)
        default:
            sendActions(for: [.touchUpInside, .touchUpOutside, .touchCancel])
        }
    }
}
