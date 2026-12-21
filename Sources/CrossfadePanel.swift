import UIKit

/// Bảng "Chuyển bài mượt": Tắt / Liền mạch / thanh kéo hoà âm 1–30 giây + công tắc Automix.
final class CrossfadePanel: UIView {
    /// mode: -1 = tắt, 0 = liền mạch, 1...30 = số giây hoà âm. automix: vào đúng nhịp.
    var onChange: ((Int, Bool) -> Void)?
    var onClose: (() -> Void)?

    private let card = UIView()
    private let titleLabel = UILabel()
    private let valueLabel = UILabel()
    private let doneButton = UIButton(type: .system)
    private let offButton = UIButton(type: .system)
    private let gaplessButton = UIButton(type: .system)
    private let slider = UISlider()
    private let minLabel = UILabel()
    private let maxLabel = UILabel()
    private let autoIcon = UIImageView()
    private let autoTitle = UILabel()
    private let autoDetail = UILabel()
    private let autoText = UIStackView()
    private let autoSwitch = UISwitch()
    private var mode: Int
    private var automix: Bool

    init(mode: Int, automix: Bool) {
        self.mode = mode
        self.automix = automix
        super.init(frame: .zero)
        backgroundColor = UIColor.black.withAlphaComponent(0.35)
        let tap = UITapGestureRecognizer(target: self, action: #selector(backgroundTapped))
        addGestureRecognizer(tap)

        card.backgroundColor = Theme.card
        card.layer.cornerRadius = 24
        card.translatesAutoresizingMaskIntoConstraints = false
        addSubview(card)

        titleLabel.text = L("Chuyển bài mượt")
        titleLabel.font = RoundedFont.font(17, index: 5)
        titleLabel.textColor = Theme.primaryText
        doneButton.setTitle(L("Xong"), for: .normal)
        doneButton.titleLabel?.font = RoundedFont.font(16, index: 4)
        doneButton.setTitleColor(Theme.accent, for: .normal)
        doneButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        valueLabel.font = RoundedFont.font(13, index: 3)
        valueLabel.textColor = Theme.secondaryText

        for (button, title) in [(offButton, L("Tắt")), (gaplessButton, L("Liền mạch"))] {
            button.setTitle(title, for: .normal)
            button.titleLabel?.font = RoundedFont.font(15, index: 4)
            button.layer.cornerRadius = 18
            button.clipsToBounds = true
            button.addTarget(self, action: #selector(modeTapped(_:)), for: .touchUpInside)
        }
        offButton.tag = -1
        gaplessButton.tag = 0

        slider.minimumValue = 1
        slider.maximumValue = 30
        slider.minimumTrackTintColor = Theme.accent
        slider.maximumTrackTintColor = Theme.separator
        slider.addTarget(self, action: #selector(sliderMoved), for: .valueChanged)
        slider.addTarget(self, action: #selector(sliderSnapped), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        minLabel.text = "1s"
        maxLabel.text = "30s"
        for label in [minLabel, maxLabel] {
            label.font = RoundedFont.font(12, index: 2)
            label.textColor = Theme.secondaryText
        }
        minLabel.textAlignment = .left
        maxLabel.textAlignment = .right

        autoIcon.image = Icons.sfsymbol("waveform.badge.magnifyingglass", size: 16) ?? Icons.music(16)
        autoIcon.tintColor = .white
        autoIcon.contentMode = .scaleAspectFit
        autoIcon.backgroundColor = Theme.accent
        autoIcon.layer.cornerRadius = 8
        autoIcon.clipsToBounds = true
        autoIcon.translatesAutoresizingMaskIntoConstraints = false

        autoTitle.text = L("Automix")
        autoTitle.font = RoundedFont.font(15, index: 5)
        autoTitle.textColor = Theme.primaryText
        let measured = AutoMixEngine.shared.measuredCount
        autoDetail.text = measured > 0
            ? L("Tự hoà theo nhịp · đã phân tích \(measured) bài")
            : L("Tự hoà theo nhịp & cấu trúc bài hát")
        autoDetail.font = RoundedFont.font(12, index: 2)
        autoDetail.textColor = Theme.secondaryText
        autoDetail.numberOfLines = 1
        autoText.axis = .vertical
        autoText.spacing = 2
        autoText.alignment = .leading
        autoText.addArrangedSubview(autoTitle)
        autoText.addArrangedSubview(autoDetail)
        autoText.translatesAutoresizingMaskIntoConstraints = false

        autoSwitch.isOn = automix
        autoSwitch.onTintColor = Theme.accent
        autoSwitch.translatesAutoresizingMaskIntoConstraints = false
        autoSwitch.addTarget(self, action: #selector(autoToggled), for: .valueChanged)

        let stack = UIStackView(arrangedSubviews: [
            headerRow(), valueLabel, modeRow(), sliderBlock(), autoRow()
        ])
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)

        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: centerXAnchor),
            card.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 16),
            card.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -16),
            card.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 18),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -20),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -18),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 380)
        ])
        slider.setContentHuggingPriority(.defaultLow, for: .horizontal)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) chưa được hỗ trợ") }

    private func headerRow() -> UIView {
        let row = UIView()
        row.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        doneButton.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(titleLabel)
        row.addSubview(doneButton)
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            doneButton.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            doneButton.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            row.heightAnchor.constraint(equalToConstant: 30)
        ])
        return row
    }

    private func modeRow() -> UIView {
        let row = UIView()
        row.translatesAutoresizingMaskIntoConstraints = false
        for button in [offButton, gaplessButton] {
            button.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(button)
        }
        NSLayoutConstraint.activate([
            offButton.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            offButton.topAnchor.constraint(equalTo: row.topAnchor),
            offButton.bottomAnchor.constraint(equalTo: row.bottomAnchor),
            gaplessButton.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            gaplessButton.topAnchor.constraint(equalTo: row.topAnchor),
            gaplessButton.bottomAnchor.constraint(equalTo: row.bottomAnchor),
            gaplessButton.leadingAnchor.constraint(equalTo: offButton.trailingAnchor, constant: 10),
            offButton.widthAnchor.constraint(equalTo: gaplessButton.widthAnchor),
            row.heightAnchor.constraint(equalToConstant: 36)
        ])
        return row
    }

    private func sliderBlock() -> UIView {
        let block = UIView()
        block.translatesAutoresizingMaskIntoConstraints = false
        let bounds = UIStackView(arrangedSubviews: [minLabel, maxLabel])
        bounds.axis = .horizontal
        bounds.distribution = .equalSpacing
        bounds.translatesAutoresizingMaskIntoConstraints = false
        block.addSubview(slider)
        block.addSubview(bounds)
        NSLayoutConstraint.activate([
            slider.topAnchor.constraint(equalTo: block.topAnchor),
            slider.leadingAnchor.constraint(equalTo: block.leadingAnchor),
            slider.trailingAnchor.constraint(equalTo: block.trailingAnchor),
            slider.heightAnchor.constraint(equalToConstant: 28),
            bounds.topAnchor.constraint(equalTo: slider.bottomAnchor, constant: 0),
            bounds.leadingAnchor.constraint(equalTo: block.leadingAnchor),
            bounds.trailingAnchor.constraint(equalTo: block.trailingAnchor),
            bounds.bottomAnchor.constraint(equalTo: block.bottomAnchor)
        ])
        return block
    }

    private func autoRow() -> UIView {
        let row = UIView()
        row.translatesAutoresizingMaskIntoConstraints = false
        row.backgroundColor = Theme.chip
        row.layer.cornerRadius = 14
        let content = UIView()
        content.translatesAutoresizingMaskIntoConstraints = false
        let tap = UITapGestureRecognizer(target: self, action: #selector(autoRowTapped))
        content.addGestureRecognizer(tap)
        for v in [autoIcon, autoText] as [UIView] { content.addSubview(v) }
        row.addSubview(content)
        row.addSubview(autoSwitch)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            content.topAnchor.constraint(equalTo: row.topAnchor),
            content.bottomAnchor.constraint(equalTo: row.bottomAnchor),
            content.trailingAnchor.constraint(equalTo: autoSwitch.leadingAnchor, constant: -10),
            autoIcon.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            autoIcon.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            autoIcon.widthAnchor.constraint(equalToConstant: 30),
            autoIcon.heightAnchor.constraint(equalToConstant: 30),
            autoText.leadingAnchor.constraint(equalTo: autoIcon.trailingAnchor, constant: 12),
            autoText.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            autoText.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            autoSwitch.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -10),
            autoSwitch.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: 58)
        ])
        return row
    }

    private func refresh() {
        valueLabel.text = SettingsViewController.crossfadeTitle(mode)
        for (button, selected) in [(offButton, mode < 0), (gaplessButton, mode == 0)] {
            button.backgroundColor = selected ? Theme.accent : Theme.chip
            button.setTitleColor(selected ? .white : Theme.secondaryText, for: .normal)
        }
        // Thanh kéo chỉ phản ánh chế độ hoà âm; Tắt/Liền mạch vẫn chỉnh được bằng nút.
        if mode > 0 { slider.setValue(Float(mode), animated: false) }
    }

    @objc private func modeTapped(_ sender: UIButton) {
        mode = sender.tag
        Haptics.tap()
        refresh()
        onChange?(mode, automix)
    }

    @objc private func sliderMoved() {
        mode = max(1, min(30, Int(slider.value.rounded())))
        refresh()
        onChange?(mode, automix)
    }

    @objc private func sliderSnapped() {
        slider.setValue(Float(mode > 0 ? mode : 6), animated: true)
    }

    @objc private func autoToggled() {
        automix = autoSwitch.isOn
        onChange?(mode, automix)
    }

    @objc private func autoRowTapped() {
        autoSwitch.setOn(!autoSwitch.isOn, animated: true)
        autoToggled()
    }

    @objc private func backgroundTapped() { onClose?() }
    @objc private func closeTapped() { onClose?() }
}
