import SnapKit
import UIKit

extension CourseInfoShowcaseView {
    struct Appearance {
        let backgroundColor = UIColor.white.withAlphaComponent(0.12)
        let cornerRadius: CGFloat = 6

        let titleFont = Typography.title3Font
        let titleTextColor = UIColor.white

        let messageFont = Typography.subheadlineFont
        let messageTextColor = UIColor.white.withAlphaComponent(0.8)

        let stackViewSpacing: CGFloat = 12
        let stackViewInsets = LayoutInsets.default
    }
}

/// Placeholder card of a showcase course: explains that the course is explored on the website.
final class CourseInfoShowcaseView: UIView {
    let appearance: Appearance

    private lazy var titleLabel: UILabel = {
        let label = UILabel()
        label.font = self.appearance.titleFont
        label.textColor = self.appearance.titleTextColor
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        label.accessibilityTraits = .header
        return label
    }()

    private lazy var messageLabel: UILabel = {
        let label = UILabel()
        label.font = self.appearance.messageFont
        label.textColor = self.appearance.messageTextColor
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        return label
    }()

    private lazy var stackView: UIStackView = {
        let stackView = UIStackView(arrangedSubviews: [self.titleLabel, self.messageLabel])
        stackView.axis = .vertical
        stackView.spacing = self.appearance.stackViewSpacing
        return stackView
    }()

    // The header measures its content before layout, while this view may still be hidden
    // and have zero size, so the height is computed from the width of the superview.
    override var intrinsicContentSize: CGSize {
        let containerWidth = self.superview?.bounds.width ?? self.bounds.width
        let labelsWidth = max(
            0,
            containerWidth - self.appearance.stackViewInsets.left - self.appearance.stackViewInsets.right
        )
        let fittingSize = CGSize(width: labelsWidth, height: .greatestFiniteMagnitude)

        let titleHeight = self.titleLabel.sizeThatFits(fittingSize).height
        let messageHeight = self.messageLabel.sizeThatFits(fittingSize).height

        let height = self.appearance.stackViewInsets.top
            + titleHeight
            + self.appearance.stackViewSpacing
            + messageHeight
            + self.appearance.stackViewInsets.bottom
        return CGSize(width: UIView.noIntrinsicMetric, height: height.rounded(.up))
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
        self.invalidateIntrinsicContentSize()
    }

    func configure(title: String, message: String) {
        self.titleLabel.text = title
        self.messageLabel.text = message
        self.invalidateIntrinsicContentSize()
    }
}

extension CourseInfoShowcaseView: ProgrammaticallyInitializableViewProtocol {
    func setupView() {
        self.backgroundColor = self.appearance.backgroundColor
        self.layer.cornerRadius = self.appearance.cornerRadius
        self.clipsToBounds = true
    }

    func addSubviews() {
        self.addSubview(self.stackView)
    }

    func makeConstraints() {
        self.stackView.translatesAutoresizingMaskIntoConstraints = false
        self.stackView.snp.makeConstraints { make in
            make.top.leading.trailing.equalToSuperview().inset(self.appearance.stackViewInsets.edgeInsets)
            make.bottom.lessThanOrEqualToSuperview().offset(-self.appearance.stackViewInsets.bottom)
        }
    }
}
