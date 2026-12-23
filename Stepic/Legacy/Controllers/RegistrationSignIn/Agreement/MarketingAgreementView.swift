import UIKit

extension MarketingAgreementView {
    enum Appearance {
        static let textSpacing: CGFloat = 4

        static var subtitleFont: UIFont {
            UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .systemFont(ofSize: 13))
        }
    }
}

/// A checkbox with the optional consent to marketing emails. The whole view, including the text, toggles it.
final class MarketingAgreementView: UIControl {
    /// The subscription requires an explicit action of the user.
    static let isSelectedByDefault = false

    override var isSelected: Bool {
        didSet {
            self.updateCheckbox()
        }
    }

    override var accessibilityTraits: UIAccessibilityTraits {
        get { self.isSelected ? [.button, .selected] : .button }
        set {}
    }

    private lazy var checkboxImageView: UIImageView = {
        let imageView = UIImageView()
        imageView.contentMode = .center
        imageView.preferredSymbolConfiguration = .init(pointSize: AgreementView.Appearance.checkboxImageSize)
        return imageView
    }()

    private lazy var titleLabel = self.makeLabel(
        text: NSLocalizedString("MarketingAgreementText", comment: ""),
        color: .stepikSystemPrimaryText
    )

    private lazy var subtitleLabel = self.makeLabel(
        text: NSLocalizedString("MarketingAgreementDescription", comment: ""),
        color: .stepikSystemSecondaryText
    )

    private lazy var checkboxCenterYConstraint = self.checkboxImageView.centerYAnchor.constraint(
        equalTo: self.topAnchor
    )

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        self.isSelected = Self.isSelectedByDefault

        self.isAccessibilityElement = true
        self.accessibilityLabel = NSLocalizedString("MarketingAgreementText", comment: "")
        self.accessibilityHint = NSLocalizedString("MarketingAgreementDescription", comment: "")
        self.accessibilityIdentifier = AccessibilityIdentifiers.Agreement.marketingCheckbox

        [self.checkboxImageView, self.titleLabel, self.subtitleLabel].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            self.addSubview($0)
        }

        NSLayoutConstraint.activate([
            self.checkboxImageView.centerXAnchor.constraint(
                equalTo: self.leadingAnchor,
                constant: AgreementView.Appearance.checkboxCenterX
            ),
            self.checkboxCenterYConstraint,

            self.titleLabel.topAnchor.constraint(equalTo: self.topAnchor),
            self.titleLabel.leadingAnchor.constraint(
                equalTo: self.leadingAnchor,
                constant: AgreementView.Appearance.textLeading
            ),
            self.titleLabel.trailingAnchor.constraint(equalTo: self.trailingAnchor),

            self.subtitleLabel.topAnchor.constraint(
                equalTo: self.titleLabel.bottomAnchor,
                constant: Appearance.textSpacing
            ),
            self.subtitleLabel.leadingAnchor.constraint(equalTo: self.titleLabel.leadingAnchor),
            self.subtitleLabel.trailingAnchor.constraint(equalTo: self.titleLabel.trailingAnchor),
            self.subtitleLabel.bottomAnchor.constraint(equalTo: self.bottomAnchor)
        ])

        self.updateFonts()
        self.updateCheckbox()
        self.addTarget(self, action: #selector(self.toggle), for: .touchUpInside)

        self.registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: Self, _) in
            view.updateFonts()
        }
    }

    private func makeLabel(text: String, color: UIColor) -> UILabel {
        let label = UILabel()
        label.text = text
        label.textColor = color
        label.numberOfLines = 0
        label.setContentCompressionResistancePriority(.required, for: .vertical)
        return label
    }

    private func updateFonts() {
        let font = AgreementView.Appearance.font
        self.titleLabel.font = font
        self.subtitleLabel.font = Appearance.subtitleFont
        self.checkboxCenterYConstraint.constant = font.lineHeight / 2
    }

    private func updateCheckbox() {
        self.checkboxImageView.image = UIImage(systemName: self.isSelected ? "checkmark.square.fill" : "square")
        self.checkboxImageView.tintColor = self.isSelected
            ? AgreementView.Appearance.checkedColor
            : .stepikSystemPrimaryText
    }

    @objc
    private func toggle() {
        self.isSelected.toggle()
    }
}
