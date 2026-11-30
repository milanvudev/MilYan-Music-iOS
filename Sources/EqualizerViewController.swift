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
        buildPresetCard()
        // Trả view về rồi mới gán vào property — tránh truyền self.property vào method của self
        // (gây xung đột exclusivity động → crash SIGABRT trên một số máy).
        let bass = buildBandCard(title: L("Bass"), key: "bass")
        bassValue = bass.value
        bassSlider = bass.slider
        let treble = buildBandCard(title: L("Treble"), key: "treble")
        trebleValue = treble.value
        trebleSlider = treble.slider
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

    private func buildHint() {
        let l = UILabel()
        l.text = L("EQ xử lý trực tiếp trên luồng âm thanh — áp dụng ngay cả khi đang phát, không cần tải lại bài. Chỉ hoạt động với bài phát qua app (YouTube, Deezer, Tidal).")
        l.font = Theme.regular(12)
        l.textColor = Theme.secondaryText
        l.numberOfLines = 0
        stack.addArrangedSubview(l)
    }

    // MARK: - Sự kiện

    @objc private func enableChanged(_ sender: M3Switch) {
        EQManager.enabled = sender.isOn
    }

    @objc private func presetTapped(_ sender: UIButton) {
        EQManager.presetId = EQPreset.all[sender.tag].id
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
    }
}
