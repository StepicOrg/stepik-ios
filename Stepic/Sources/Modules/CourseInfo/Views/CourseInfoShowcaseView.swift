import SnapKit
import UIKit

extension CourseInfoShowcaseView {
    struct Appearance {
        let backgroundColor = UIColor.white.withAlphaComponent(0.12)
        let cornerRadius: CGFloat = 6
        let insets = LayoutInsets(top: 14, left: 16, bottom: 14, right: 16)

        let textColor = UIColor.white
        let textTopOffset: CGFloat = 20
    }
}

/// Tells that a showcase course should be opened on the website.
final class CourseInfoShowcaseView: UIView {
    let appearance: Appearance

    private lazy var titleLabel = self.makeLabel(textStyle: .title2)
    private lazy var textLabel = self.makeLabel(textStyle: .body)

    private var lastKnownWidth: CGFloat = 0

    override var intrinsicContentSize: CGSize {
        let availableWidth = self.bounds.width - self.appearance.insets.left - self.appearance.insets.right
        let size = CGSize(
            width: availableWidth > 0 ? availableWidth : .greatestFiniteMagnitude,
            height: .greatestFiniteMagnitude
        )

        let height = self.appearance.insets.top
            + ceil(self.titleLabel.sizeThatFits(size).height)
            + self.appearance.textTopOffset
            + ceil(self.textLabel.sizeThatFits(size).height)
            + self.appearance.insets.bottom

        return CGSize(width: UIView.noIntrinsicMetric, height: height)
    }

    init(frame: CGRect = .zero, appearance: Appearance = Appearance()) {
        self.appearance = appearance
        super.init(frame: frame)

        self.setupView()
        self.addSubviews()
        self.makeConstraints()
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        if self.lastKnownWidth != self.bounds.width {
            self.lastKnownWidth = self.bounds.width
            self.invalidateIntrinsicContentSize()
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        self.invalidateIntrinsicContentSize()
    }

    func configure(title: String, text: String) {
        self.titleLabel.text = title
        self.textLabel.text = text
        self.invalidateIntrinsicContentSize()
    }

    private func makeLabel(textStyle: UIFont.TextStyle) -> UILabel {
        let label = UILabel()
        label.font = .preferredFont(forTextStyle: textStyle)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = self.appearance.textColor
        label.numberOfLines = 0
        return label
    }
}

extension CourseInfoShowcaseView: ProgrammaticallyInitializableViewProtocol {
    func setupView() {
        self.backgroundColor = self.appearance.backgroundColor
        self.layer.cornerRadius = self.appearance.cornerRadius
        self.clipsToBounds = true
    }

    func addSubviews() {
        self.addSubview(self.titleLabel)
        self.addSubview(self.textLabel)
    }

    func makeConstraints() {
        self.titleLabel.translatesAutoresizingMaskIntoConstraints = false
        self.titleLabel.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(self.appearance.insets.top)
            make.leading.equalToSuperview().offset(self.appearance.insets.left)
            make.trailing.equalToSuperview().offset(-self.appearance.insets.right)
        }

        self.textLabel.translatesAutoresizingMaskIntoConstraints = false
        self.textLabel.snp.makeConstraints { make in
            make.top.equalTo(self.titleLabel.snp.bottom).offset(self.appearance.textTopOffset)
            make.leading.trailing.equalTo(self.titleLabel)
            make.bottom.lessThanOrEqualToSuperview().offset(-self.appearance.insets.bottom)
        }
    }
}
