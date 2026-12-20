import UIKit

/// Màn hình bộ chỉnh âm kiểu SimpMusic: preset (có sẵn + tự lưu), AutoEq,
/// curve kéo-thả 10 dải, preamp chỉ cắt, reset + lưu preset.
/// EQ chạy trên cùng tap âm thanh với reverb/cảm ứng nhạc nên áp dụng từ ngay khi đang phát.
final class EqualizerViewController: UIViewController {
    private let scrollView = UIScrollView()
    private let stack = UIStackView()
    private let curve = EQCurveView()
    private let presetButton = UIButton(type: .system)
    private let autoEqDetail = UILabel()
    private let reverbDetail = UILabel()
    private let preampSlider = UISlider()
    private let preampValue = UILabel()
    private let enableSwitch = M3Switch()
    private let spatialSwitch = M3Switch()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = L("Bộ chỉnh âm")
        view.backgroundColor = Theme.groupedBackground
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: EQManager.changed, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: .reverbChanged, object: nil)
        buildLayout()
        refresh()
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    // MARK: - Layout

    private func card() -> UIView {
        let v = UIView()
        v.backgroundColor = Theme.card
        v.layer.cornerRadius = 12
        if #available(iOS 13.0, *) { v.layer.cornerCurve = .continuous }
        return v
    }

    private func section(_ card: UIView) -> UIStackView {
        let s = UIStackView()
        s.axis = .vertical
        s.spacing = 0
        s.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(s)
        NSLayoutConstraint.activate([
            s.topAnchor.constraint(equalTo: card.topAnchor),
            s.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            s.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            s.bottomAnchor.constraint(equalTo: card.bottomAnchor)
        ])
        return s
    }

    private func separator() -> UIView {
        let v = UIView()
        v.backgroundColor = Theme.separator
        v.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
        return v
    }

    /// Hàng tiêu đề + detail bên phải + accessory tùy chọn.
    private func row(title: String, detail: UILabel? = nil, accessory: UIView? = nil) -> UIView {
        let row = UIView()
        let t = UILabel()
        t.text = title
        t.font = Theme.semibold(16)
        t.textColor = Theme.primaryText
        t.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(t)

        // Mép phải của cụm detail/accessory: accessory ngoài cùng, detail sát trước nó.
        var rightAnchor = row.trailingAnchor
        var rightInset: CGFloat = 16
        if let a = accessory {
            a.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(a)
            NSLayoutConstraint.activate([
                a.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -12),
                a.centerYAnchor.constraint(equalTo: row.centerYAnchor)
            ])
            rightAnchor = a.leadingAnchor
            rightInset = 8
        }
        var leftLimit = rightAnchor
        var leftGap: CGFloat = 8
        if let d = detail {
            d.font = Theme.regular(13)
            d.textColor = Theme.secondaryText
            d.textAlignment = .right
            d.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(d)
            NSLayoutConstraint.activate([
                d.trailingAnchor.constraint(equalTo: rightAnchor, constant: -rightInset),
                d.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                d.widthAnchor.constraint(lessThanOrEqualToConstant: 200)
            ])
            leftLimit = d.leadingAnchor
            leftGap = 12
        }
        NSLayoutConstraint.activate([
            t.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 16),
            t.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            t.trailingAnchor.constraint(lessThanOrEqualTo: leftLimit, constant: -leftGap),
            row.heightAnchor.constraint(equalToConstant: 44)
        ])
        return row
    }

    private func buildLayout() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.topAnchor.constraint(equalTo: scrollView.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: -24),
            stack.widthAnchor.constraint(equalTo: scrollView.widthAnchor, constant: -32)
        ])

        // Card 1: EQ
        let eqCard = card()
        let eqStack = section(eqCard)

        enableSwitch.isOn = EQManager.enabled
        enableSwitch.addTarget(self, action: #selector(enableChanged(_:)), for: .valueChanged)
        eqStack.addArrangedSubview(row(title: L("Bật bộ chỉnh âm"), accessory: enableSwitch))
        eqStack.addArrangedSubview(separator())

        // Preset: tên preset hiện tại + chevron → menu.
        presetButton.titleLabel?.font = Theme.semibold(16)
        presetButton.contentHorizontalAlignment = .right
        presetButton.setTitleColor(Theme.accent, for: .normal)
        presetButton.addTarget(self, action: #selector(pickPreset), for: .touchUpInside)
        let presetRow = row(title: "Preset")
        presetButton.translatesAutoresizingMaskIntoConstraints = false
        presetRow.addSubview(presetButton)
        let chevron = UIImageView(image: Icons.sfsymbol("chevron.right", size: 12))
        chevron.tintColor = Theme.secondaryText
        chevron.translatesAutoresizingMaskIntoConstraints = false
        presetRow.addSubview(chevron)
        NSLayoutConstraint.activate([
            presetButton.trailingAnchor.constraint(equalTo: chevron.leadingAnchor, constant: -4),
            presetButton.centerYAnchor.constraint(equalTo: presetRow.centerYAnchor),
            presetButton.widthAnchor.constraint(lessThanOrEqualToConstant: 200),
            chevron.trailingAnchor.constraint(equalTo: presetRow.trailingAnchor, constant: -14),
            chevron.centerYAnchor.constraint(equalTo: presetRow.centerYAnchor)
        ])
        eqStack.addArrangedSubview(presetRow)
        eqStack.addArrangedSubview(separator())

        // AutoEq
        autoEqDetail.font = Theme.regular(13)
        autoEqDetail.textColor = Theme.secondaryText
        autoEqDetail.textAlignment = .right
        let autoEqRow = row(title: "AutoEq", detail: autoEqDetail)
        autoEqRow.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(openAutoEq)))
        autoEqRow.isUserInteractionEnabled = true
        eqStack.addArrangedSubview(autoEqRow)
        eqStack.addArrangedSubview(separator())

        // Lưu preset
        let saveRow = UIView()
        let saveBtn = UIButton(type: .system)
        saveBtn.setTitle(L("Lưu preset hiện tại"), for: .normal)
        saveBtn.titleLabel?.font = Theme.semibold(15)
        saveBtn.setTitleColor(Theme.accent, for: .normal)
        saveBtn.addTarget(self, action: #selector(savePresetTapped), for: .touchUpInside)
        saveBtn.translatesAutoresizingMaskIntoConstraints = false
        saveRow.addSubview(saveBtn)
        NSLayoutConstraint.activate([
            saveBtn.trailingAnchor.constraint(equalTo: saveRow.trailingAnchor, constant: -16),
            saveBtn.topAnchor.constraint(equalTo: saveRow.topAnchor, constant: 4),
            saveBtn.bottomAnchor.constraint(equalTo: saveRow.bottomAnchor, constant: -4)
        ])
        eqStack.addArrangedSubview(saveRow)
        eqStack.addArrangedSubview(separator())

        // Preamp (chỉ cắt, −30…0 dB)
        let preampBox = UIView()
        let preampTitle = UILabel()
        preampTitle.text = L("Preamp")
        preampTitle.font = Theme.regular(13)
        preampTitle.textColor = Theme.secondaryText
        preampTitle.translatesAutoresizingMaskIntoConstraints = false
        preampBox.addSubview(preampTitle)
        preampSlider.minimumValue = -30
        preampSlider.maximumValue = 0
        preampSlider.minimumTrackTintColor = Theme.accent
        preampSlider.addTarget(self, action: #selector(preampChanged(_:)), for: .valueChanged)
        preampSlider.translatesAutoresizingMaskIntoConstraints = false
        preampBox.addSubview(preampSlider)
        preampValue.font = Theme.regular(13)
        preampValue.textColor = Theme.secondaryText
        preampValue.textAlignment = .right
        preampValue.translatesAutoresizingMaskIntoConstraints = false
        preampBox.addSubview(preampValue)
        NSLayoutConstraint.activate([
            preampTitle.leadingAnchor.constraint(equalTo: preampBox.leadingAnchor, constant: 16),
            preampTitle.topAnchor.constraint(equalTo: preampBox.topAnchor, constant: 12),
            preampValue.trailingAnchor.constraint(equalTo: preampBox.trailingAnchor, constant: -16),
            preampValue.centerYAnchor.constraint(equalTo: preampSlider.centerYAnchor),
            preampValue.widthAnchor.constraint(equalToConstant: 52),
            preampSlider.leadingAnchor.constraint(equalTo: preampBox.leadingAnchor, constant: 16),
            preampSlider.trailingAnchor.constraint(equalTo: preampValue.leadingAnchor, constant: -12),
            preampSlider.topAnchor.constraint(equalTo: preampTitle.bottomAnchor, constant: 6),
            preampSlider.bottomAnchor.constraint(equalTo: preampBox.bottomAnchor, constant: -12)
        ])
        eqStack.addArrangedSubview(preampBox)
        eqStack.addArrangedSubview(separator())

        // Curve + nhãn tần số
        curve.onCommit = { [weak self] bands in
            EQManager.bandsDb = bands
            self?.curve.reload()
        }
        let curveWrap = UIView()
        curve.translatesAutoresizingMaskIntoConstraints = false
        curveWrap.addSubview(curve)
        NSLayoutConstraint.activate([
            curve.leadingAnchor.constraint(equalTo: curveWrap.leadingAnchor, constant: 8),
            curve.trailingAnchor.constraint(equalTo: curveWrap.trailingAnchor, constant: -8),
            curve.topAnchor.constraint(equalTo: curveWrap.topAnchor, constant: 8),
            curve.heightAnchor.constraint(equalToConstant: 170)
        ])
        let freqRow = UIStackView()
        freqRow.axis = .horizontal
        freqRow.distribution = .equalSpacing
        freqRow.translatesAutoresizingMaskIntoConstraints = false
        for label in EQBands.labels {
            let l = UILabel()
            l.text = label
            l.font = Theme.regular(11)
            l.textColor = Theme.secondaryText
            freqRow.addArrangedSubview(l)
        }
        curveWrap.addSubview(freqRow)
        NSLayoutConstraint.activate([
            freqRow.topAnchor.constraint(equalTo: curve.bottomAnchor, constant: 2),
            freqRow.leadingAnchor.constraint(equalTo: curve.leadingAnchor),
            freqRow.trailingAnchor.constraint(equalTo: curve.trailingAnchor),
            freqRow.bottomAnchor.constraint(equalTo: curveWrap.bottomAnchor, constant: -4)
        ])
        eqStack.addArrangedSubview(curveWrap)

        // Reset
        let resetRow = UIView()
        let resetBtn = UIButton(type: .system)
        resetBtn.setTitle(L("Đặt lại"), for: .normal)
        resetBtn.titleLabel?.font = Theme.semibold(15)
        resetBtn.setTitleColor(Theme.secondaryText, for: .normal)
        resetBtn.addTarget(self, action: #selector(resetTapped), for: .touchUpInside)
        resetBtn.translatesAutoresizingMaskIntoConstraints = false
        resetRow.addSubview(resetBtn)
        NSLayoutConstraint.activate([
            resetBtn.trailingAnchor.constraint(equalTo: resetRow.trailingAnchor, constant: -16),
            resetBtn.topAnchor.constraint(equalTo: resetRow.topAnchor, constant: 4),
            resetBtn.bottomAnchor.constraint(equalTo: resetRow.bottomAnchor, constant: -4)
        ])
        eqStack.addArrangedSubview(resetRow)
        stack.addArrangedSubview(eqCard)

        // Card 2: Reverb + Không gian
        let fxCard = card()
        let fxStack = section(fxCard)

        reverbDetail.font = Theme.regular(13)
        reverbDetail.textColor = Theme.secondaryText
        let chev = UIImageView(image: Icons.sfsymbol("chevron.right", size: 12))
        chev.tintColor = Theme.secondaryText
        let reverbRowV = row(title: "Reverb", detail: reverbDetail, accessory: chev)
        reverbRowV.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(openReverb)))
        reverbRowV.isUserInteractionEnabled = true
        fxStack.addArrangedSubview(reverbRowV)
        fxStack.addArrangedSubview(separator())

        spatialSwitch.isOn = SpatialSettings.enabled
        spatialSwitch.addTarget(self, action: #selector(spatialChanged(_:)), for: .valueChanged)
        fxStack.addArrangedSubview(row(title: L("Không gian"), accessory: spatialSwitch))
        stack.addArrangedSubview(fxCard)
    }

    // MARK: - Tương tác

    @objc private func enableChanged(_ sender: M3Switch) {
        EQManager.enabled = sender.isOn
    }

    @objc private func spatialChanged(_ sender: M3Switch) {
        SpatialSettings.enabled = sender.isOn
    }

    @objc private func preampChanged(_ sender: UISlider) {
        EQManager.preampDb = sender.value
        preampValue.text = "\(Int(sender.value)) dB"
    }

    @objc private func resetTapped() {
        EQManager.reset()
    }

    @objc private func openAutoEq() {
        navigationController?.pushViewController(AutoEqPickerViewController(), animated: true)
    }

    @objc private func openReverb() {
        ReverbPanelViewController.present(from: self)
    }

    @objc private func pickPreset() {
        let alert = UIAlertController(title: "Preset", message: nil, preferredStyle: .actionSheet)
        for p in EQManager.savedPresets {
            alert.addAction(UIAlertAction(title: p.name, style: .default) { _ in
                EQManager.apply(EQPreset(name: p.name, bands: p.bands, preamp: p.preamp))
            })
        }
        if !EQManager.savedPresets.isEmpty {
            alert.addAction(UIAlertAction(title: L("Xóa preset đã lưu…"), style: .default) { [weak self] _ in
                self?.pickPresetToDelete()
            })
        }
        for p in EQPresets.all {
            alert.addAction(UIAlertAction(title: p.name, style: .default) { _ in
                EQManager.apply(p)
            })
        }
        alert.addAction(UIAlertAction(title: L("Đóng"), style: .cancel))
        if let pop = alert.popoverPresentationController {
            pop.sourceView = presetButton
            pop.sourceRect = presetButton.bounds
        }
        present(alert, animated: true)
    }

    private func pickPresetToDelete() {
        let names = EQManager.savedPresets.map { $0.name }
        guard !names.isEmpty else { return }
        let alert = UIAlertController(title: L("Xóa preset"), message: nil, preferredStyle: .actionSheet)
        for n in names {
            alert.addAction(UIAlertAction(title: n, style: .destructive) { _ in
                EQManager.deletePreset(named: n)
            })
        }
        alert.addAction(UIAlertAction(title: L("Đóng"), style: .cancel))
        if let pop = alert.popoverPresentationController {
            pop.sourceView = presetButton
            pop.sourceRect = presetButton.bounds
        }
        present(alert, animated: true)
    }

    @objc private func savePresetTapped() {
        let alert = UIAlertController(title: L("Lưu preset"), message: L("Đặt tên cho curve hiện tại (trùng tên sẽ ghi đè)."),
                                      preferredStyle: .alert)
        alert.addTextField { tf in
            tf.placeholder = L("Tên preset")
            tf.autocapitalizationType = .words
        }
        alert.addAction(UIAlertAction(title: L("Lưu"), style: .default) { _ in
            if let name = alert.textFields?.first?.text {
                EQManager.savePreset(named: name)
            }
        })
        alert.addAction(UIAlertAction(title: L("Đóng"), style: .cancel))
        present(alert, animated: true)
    }

    // MARK: - Refresh

    @objc private func refresh() {
        enableSwitch.isOn = EQManager.enabled
        spatialSwitch.isOn = SpatialSettings.enabled
        presetButton.setTitle(EQManager.activePresetName, for: .normal)
        if let p = AutoEq.profile(id: EQManager.autoEqId) {
            autoEqDetail.text = p.name
        } else {
            autoEqDetail.text = L("Chọn mẫu tai nghe")
        }
        reverbDetail.text = ReverbSettings.enabled ? L("Đang bật") : L("Tắt")
        preampSlider.value = EQManager.preampDb
        preampValue.text = "\(Int(EQManager.preampDb)) dB"
        curve.reload()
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
