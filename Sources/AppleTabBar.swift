import UIKit

/// Thanh tab kiểu Apple Music: trải hết chiều ngang, nền mờ liền mạch, icon + nhãn,
/// tab đang chọn sáng màu chính (không nhuộm màu nhấn), ngăn cách bằng đường kẻ mảnh trên đỉnh.
final class AppleTabBar: UIView, TabBarControl {
    /// Phần chiều cao chứa icon + nhãn (phần còn lại là vùng chạm home indicator).
    static let itemHeight: CGFloat = 49

    var onSelect: ((Int) -> Void)?
    var onTapWhileCollapsed: (() -> Void)?
    weak var backdrop: UIView?

    private let blur = UIVisualEffectView(effect: UIBlurEffect(style: Theme.blurStyle))
    private let separator = UIView()
    private var buttons: [UIControl] = []
    private var iconViews: [UIImageView] = []
    private var labelViews: [UILabel] = []
    private let badge = UIView()
    private(set) var selectedIndex = 0

    init(icons: [UIImage], titles: [String]) {
        super.init(frame: .zero)
        blur.isUserInteractionEnabled = false
        addSubview(blur)

        separator.backgroundColor = Theme.separator
        separator.isUserInteractionEnabled = false
        addSubview(separator)

        for (i, image) in icons.enumerated() {
            let button = UIControl()
            button.tag = i
            let icon = UIImageView(image: image.withRenderingMode(.alwaysTemplate))
            icon.contentMode = .scaleAspectFit
            icon.isUserInteractionEnabled = false
            button.addSubview(icon)
            iconViews.append(icon)
            let label = UILabel()
            label.text = i < titles.count ? titles[i] : nil
            label.font = UIFont.systemFont(ofSize: 10, weight: .medium)
            label.textAlignment = .center
            label.isUserInteractionEnabled = false
            button.addSubview(label)
            labelViews.append(label)
            button.addTarget(self, action: #selector(tapped(_:)), for: .touchUpInside)
            addSubview(button)
            buttons.append(button)
        }

        badge.backgroundColor = Theme.accent
        badge.layer.cornerRadius = 4
        badge.isHidden = true
        badge.isUserInteractionEnabled = false
        addSubview(badge)
        applyTints(animated: false)
        NotificationCenter.default.addObserver(self, selector: #selector(accentChanged), name: .accentChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(themeChanged), name: .themeChanged, object: nil)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func accentChanged() {
        badge.backgroundColor = Theme.accent
    }

    @objc private func themeChanged() {
        blur.effect = UIBlurEffect(style: Theme.blurStyle)
        applyTints(animated: true)
    }

    // MARK: - TabBarControl

    func select(_ index: Int, animated: Bool) {
        guard index >= 0, index < buttons.count, index != selectedIndex else { return }
        selectedIndex = index
        applyTints(animated: animated)
    }

    func setCollapsed(_ value: Bool, animated: Bool) {}
    func adaptToBackdrop() {}

    func setBadge(visible: Bool) {
        badge.isHidden = !visible
    }

    @objc private func tapped(_ sender: UIControl) {
        Haptics.tap()
        let index = sender.tag
        if index != selectedIndex {
            selectedIndex = index
            applyTints(animated: true)
        }
        onSelect?(index)
    }

    private func applyTints(animated: Bool) {
        let changes = {
            for (i, icon) in self.iconViews.enumerated() {
                let on = i == self.selectedIndex
                icon.tintColor = on ? Theme.primaryText : Theme.secondaryText
                self.labelViews[i].textColor = on ? Theme.primaryText : Theme.secondaryText
                self.labelViews[i].font = UIFont.systemFont(ofSize: 10, weight: on ? .semibold : .medium)
            }
        }
        if animated {
            UIView.animate(withDuration: 0.2, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState], animations: changes, completion: nil)
        } else {
            changes()
        }
    }

    // MARK: - Bố cục

    override func layoutSubviews() {
        super.layoutSubviews()
        blur.frame = bounds
        separator.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 0.5)
        let count = max(1, buttons.count)
        let itemWidth = bounds.width / CGFloat(count)
        // Icon + nhãn căn giữa trong vùng itemHeight phía trên; phần dưới chừa cho home indicator.
        for (i, button) in buttons.enumerated() {
            button.frame = CGRect(x: itemWidth * CGFloat(i), y: 0, width: itemWidth, height: min(bounds.height, AppleTabBar.itemHeight))
            iconViews[i].frame = CGRect(x: 0, y: 6, width: itemWidth, height: 26)
            labelViews[i].frame = CGRect(x: 0, y: 30, width: itemWidth, height: 13)
        }
        if let last = buttons.last {
            badge.frame = CGRect(x: last.frame.midX + 8, y: last.frame.minY + 8, width: 8, height: 8)
        }
    }
}
