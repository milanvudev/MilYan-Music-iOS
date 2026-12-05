import UIKit

/// Nền chọn bo góc khớp thẻ kính (thay cho hình chữ nhật phủ kín của UITableView).
final class RowSelectionView: UIView {
    override func draw(_ rect: CGRect) {
        Theme.chip.setFill()
        UIBezierPath(roundedRect: rect.insetBy(dx: 12, dy: 3), cornerRadius: 16).fill()
    }
}

/// Nền chọn kiểu Apple Music: mảng xám nhạt phủ cả chiều ngang hàng.
final class FlatSelectionView: UIView {
    override func draw(_ rect: CGRect) {
        Theme.selectionFill.setFill()
        UIBezierPath(rect: rect).fill()
    }
}

/// Một dòng bài hát.
/// Kiểu Apple Music: hàng phẳng, ảnh bìa vuông bo nhẹ, không thẻ kính.
/// Kiểu MilYan: thẻ kính nổi + ảnh bìa bo góc lớn hơn.
final class SongCell: UITableViewCell {
    static let reuseId = "SongCell"

    private let card = GlassPanel()
    private let thumb = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let downloadedIcon = UIImageView()
    private let moreButton = ControlButton(type: .custom)
    private let stack = UIStackView()
    private var representedURL: URL?
    var onMore: (() -> Void)?

    private var flatMode: Bool { return UIStyle.appleMusic }

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .default
        backgroundColor = .clear
        contentView.backgroundColor = .clear

        card.cornerRadius = Theme.Radius.card
        card.isUserInteractionEnabled = false
        card.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(card)

        thumb.translatesAutoresizingMaskIntoConstraints = false
        thumb.contentMode = .scaleAspectFill
        thumb.clipsToBounds = true
        thumb.backgroundColor = Theme.placeholder
        contentView.addSubview(thumb)

        titleLabel.textColor = Theme.primaryText
        subtitleLabel.textColor = Theme.secondaryText

        stack.addArrangedSubview(titleLabel)
        stack.addArrangedSubview(subtitleLabel)
        stack.axis = .vertical
        stack.spacing = Theme.Space.xs / 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)

        downloadedIcon.translatesAutoresizingMaskIntoConstraints = false
        downloadedIcon.image = Icons.check(14)
        downloadedIcon.tintColor = Theme.accent
        downloadedIcon.contentMode = .scaleAspectFit
        downloadedIcon.isHidden = true
        contentView.addSubview(downloadedIcon)

        moreButton.translatesAutoresizingMaskIntoConstraints = false
        moreButton.setImage(Icons.more(22), for: .normal)
        moreButton.tintColor = Theme.secondaryText
        moreButton.addTarget(self, action: #selector(moreTapped), for: .touchUpInside)
        contentView.addSubview(moreButton)

        NSLayoutConstraint.activate(baseConstraints())
        applyStyle()
    }

    /// Ràng buộc dùng chung cho cả hai kiểu; hằng số đổi theo `applyStyle` qua layout pass.
    private func baseConstraints() -> [NSLayoutConstraint] {
        [
            card.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            card.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            card.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 3),
            card.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -3),
            thumb.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            stack.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            stack.trailingAnchor.constraint(equalTo: downloadedIcon.leadingAnchor, constant: -6),
            downloadedIcon.trailingAnchor.constraint(equalTo: moreButton.leadingAnchor, constant: -2),
            downloadedIcon.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            downloadedIcon.widthAnchor.constraint(equalToConstant: 16),
            downloadedIcon.heightAnchor.constraint(equalToConstant: 16),
            moreButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),
            moreButton.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            moreButton.widthAnchor.constraint(equalToConstant: 44),
            moreButton.heightAnchor.constraint(equalToConstant: 44)
        ]
    }

    /// Đổi bố cục khi kiểu giao diện đổi (thẻ kính ↔ hàng phẳng).
    private var styleConstraints: [NSLayoutConstraint] = []

    private func applyStyle() {
        NSLayoutConstraint.deactivate(styleConstraints)
        styleConstraints.removeAll()
        card.isHidden = flatMode
        if flatMode {
            selectedBackgroundView = FlatSelectionView()
            thumb.layer.cornerRadius = Theme.Radius.artwork
            titleLabel.font = Theme.semibold(16)
            subtitleLabel.font = Theme.regular(14)
            styleConstraints = [
                thumb.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Theme.Space.lg),
                thumb.widthAnchor.constraint(equalToConstant: Theme.rowArtwork),
                thumb.heightAnchor.constraint(equalToConstant: Theme.rowArtwork),
                stack.leadingAnchor.constraint(equalTo: thumb.trailingAnchor, constant: Theme.Space.md)
            ]
        } else {
            selectedBackgroundView = RowSelectionView()
            thumb.layer.cornerRadius = 8
            titleLabel.font = Theme.bold(16)
            subtitleLabel.font = Theme.regular(14)
            styleConstraints = [
                thumb.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 28),
                thumb.widthAnchor.constraint(equalToConstant: 50),
                thumb.heightAnchor.constraint(equalToConstant: 50),
                stack.leadingAnchor.constraint(equalTo: thumb.trailingAnchor, constant: Theme.Space.md)
            ]
        }
        NSLayoutConstraint.activate(styleConstraints)
        contentView.sendSubviewToBack(card)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var entered = false

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, !entered else { return }
        entered = true
        materialEntrance(force: true)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        representedURL = nil
        thumb.image = nil
        onMore = nil
    }

    @objc private func moreTapped() {
        Haptics.tap()
        onMore?()
    }

    func configure(song: Song, isCurrent: Bool, showMore: Bool = true) {
        titleLabel.text = song.title
        titleLabel.textColor = isCurrent ? Theme.accent : Theme.primaryText
        subtitleLabel.text = song.subtitle.isEmpty ? song.artist : song.subtitle
        downloadedIcon.isHidden = !Library.shared.isDownloaded(song)
        moreButton.isHidden = !showMore
        representedURL = song.thumbnailURL
        thumb.image = nil
        if let url = song.thumbnailURL {
            ImageLoader.shared.load(url) { [weak self] image in
                guard let self = self, self.representedURL == url else { return }
                self.thumb.alpha = 0
                self.thumb.image = image
                UIView.animate(withDuration: 0.25) { self.thumb.alpha = 1 }
            }
        }
    }
}
