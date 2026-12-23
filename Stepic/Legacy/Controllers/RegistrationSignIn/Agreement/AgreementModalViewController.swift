import PanModal
import UIKit

extension AgreementModalViewController {
    enum Appearance {
        static let headerAspectRatio: CGFloat = 136.0 / 414.0
        static let insets = NSDirectionalEdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
        static let spacing: CGFloat = 16
        static let closeButtonSize: CGFloat = 44
        static let closeButtonInset: CGFloat = 8
        static let continueButtonHeight: CGFloat = 48
        static let continueButtonCornerRadius: CGFloat = 7

        static func font(size: CGFloat, weight: UIFont.Weight = .regular) -> UIFont {
            UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: size, weight: weight))
        }
    }
}

/// Asks for the mandatory consent, and optionally for the one to marketing emails, before the authorization
/// with a social network.
/// Any way of closing the sheet except the continue button cancels the authorization.
final class AgreementModalViewController: UIViewController {
    /// Receives the choice about marketing emails, or `nil` if the user was not asked.
    private let onAccept: (Bool?) -> Void

    /// The optional consent, `nil` if the feature is turned off.
    let marketingAgreementView: MarketingAgreementView?

    private(set) lazy var agreementView: AgreementView = {
        let view = AgreementView()
        view.delegate = self
        return view
    }()

    private(set) lazy var errorLabel: UILabel = {
        let label = self.makeLabel(font: Appearance.font(size: 16))
        label.text = NSLocalizedString("AgreementError", comment: "")
        label.textColor = .stepikRed
        label.isHidden = true
        label.alpha = 0
        return label
    }()

    private(set) lazy var continueButton: UIButton = {
        let button = UIButton(type: .system)
        button.setTitle(NSLocalizedString("Continue", comment: ""), for: .normal)
        button.setTitleColor(.stepikBackground, for: .normal)
        button.titleLabel?.font = Appearance.font(size: 16)
        button.titleLabel?.adjustsFontForContentSizeCategory = true
        button.backgroundColor = .stepikGreen
        button.layer.cornerRadius = Appearance.continueButtonCornerRadius
        button.accessibilityIdentifier = AccessibilityIdentifiers.Agreement.continueButton
        button.addTarget(self, action: #selector(self.continueTapped), for: .touchUpInside)
        return button
    }()

    private lazy var closeButton: UIButton = {
        let button = UIButton(type: .system)
        let configuration = UIImage.SymbolConfiguration(pointSize: 28)
            .applying(UIImage.SymbolConfiguration(hierarchicalColor: .stepikSystemPrimaryText))
        button.setImage(UIImage(systemName: "xmark.circle.fill", withConfiguration: configuration), for: .normal)
        button.accessibilityLabel = NSLocalizedString("Close", comment: "")
        button.accessibilityIdentifier = AccessibilityIdentifiers.Agreement.closeButton
        button.addTarget(self, action: #selector(self.closeTapped), for: .touchUpInside)
        return button
    }()

    private lazy var titleLabel: UILabel = {
        let label = self.makeLabel(font: Appearance.font(size: 18, weight: .semibold))
        label.text = NSLocalizedString("AgreementTitle", comment: "")
        label.textColor = .stepikSystemPrimaryText
        label.accessibilityTraits = .header
        return label
    }()

    private lazy var headerImageView: UIImageView = {
        let imageView = UIImageView(image: UIImage(named: "agreement-modal-header"))
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        return imageView
    }()

    private let scrollView = UIScrollView()
    private let contentView = UIView()
    private var contentHeight: CGFloat = 0

    init(isMarketingAgreementEnabled: Bool, onAccept: @escaping (Bool?) -> Void) {
        self.marketingAgreementView = isMarketingAgreementEnabled ? MarketingAgreementView() : nil
        self.onAccept = onAccept
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = .stepikBackground
        self.setupLayout()

        self.registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (viewController: Self, _) in
            viewController.view.setNeedsLayout()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        self.updateSheetHeight()
    }

    private func setupLayout() {
        let bodyStackView = UIStackView(
            arrangedSubviews: [
                self.titleLabel,
                self.agreementView,
                self.marketingAgreementView,
                self.errorLabel,
                self.continueButton
            ].compactMap { $0 }
        )
        bodyStackView.axis = .vertical
        bodyStackView.spacing = Appearance.spacing

        self.scrollView.contentInsetAdjustmentBehavior = .never
        self.scrollView.alwaysBounceVertical = false

        self.view.addSubview(self.scrollView)
        self.scrollView.addSubview(self.contentView)
        [self.headerImageView, bodyStackView, self.closeButton].forEach(self.contentView.addSubview)
        [self.scrollView, self.contentView, self.headerImageView, bodyStackView, self.closeButton].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
        }

        let safeArea = self.view.safeAreaLayoutGuide
        let contentGuide = self.scrollView.contentLayoutGuide
        let insets = Appearance.insets

        NSLayoutConstraint.activate([
            self.scrollView.topAnchor.constraint(equalTo: self.view.topAnchor),
            self.scrollView.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
            self.scrollView.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
            self.scrollView.bottomAnchor.constraint(equalTo: self.view.bottomAnchor),

            self.contentView.topAnchor.constraint(equalTo: contentGuide.topAnchor),
            self.contentView.leadingAnchor.constraint(equalTo: contentGuide.leadingAnchor),
            self.contentView.trailingAnchor.constraint(equalTo: contentGuide.trailingAnchor),
            self.contentView.bottomAnchor.constraint(equalTo: contentGuide.bottomAnchor),
            self.contentView.widthAnchor.constraint(equalTo: self.scrollView.frameLayoutGuide.widthAnchor),

            self.headerImageView.topAnchor.constraint(equalTo: self.contentView.topAnchor),
            self.headerImageView.leadingAnchor.constraint(equalTo: self.contentView.leadingAnchor),
            self.headerImageView.trailingAnchor.constraint(equalTo: self.contentView.trailingAnchor),
            self.headerImageView.heightAnchor.constraint(
                equalTo: self.headerImageView.widthAnchor,
                multiplier: Appearance.headerAspectRatio
            ),

            self.closeButton.topAnchor.constraint(
                equalTo: self.contentView.topAnchor,
                constant: Appearance.closeButtonInset
            ),
            self.closeButton.leadingAnchor.constraint(
                equalTo: safeArea.leadingAnchor,
                constant: Appearance.closeButtonInset
            ),
            self.closeButton.widthAnchor.constraint(equalToConstant: Appearance.closeButtonSize),
            self.closeButton.heightAnchor.constraint(equalToConstant: Appearance.closeButtonSize),

            bodyStackView.topAnchor.constraint(equalTo: self.headerImageView.bottomAnchor, constant: insets.top),
            bodyStackView.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor, constant: insets.leading),
            bodyStackView.trailingAnchor.constraint(equalTo: safeArea.trailingAnchor, constant: -insets.trailing),
            bodyStackView.bottomAnchor.constraint(equalTo: self.contentView.bottomAnchor, constant: -insets.bottom),

            self.continueButton.heightAnchor.constraint(
                greaterThanOrEqualToConstant: Appearance.continueButtonHeight
            )
        ])
    }

    private func makeLabel(font: UIFont) -> UILabel {
        let label = UILabel()
        label.font = font
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        return label
    }

    private func updateSheetHeight() {
        // The scroll view updates its content size in its own layout pass, after the one of the root view.
        self.scrollView.layoutIfNeeded()

        let newHeight = self.scrollView.contentSize.height
        guard abs(newHeight - self.contentHeight) > 0.5 else {
            return
        }

        self.contentHeight = newHeight
        self.panModalSetNeedsLayoutUpdate()
        self.panModalTransition(to: .longForm)
    }

    private func setErrorHidden(_ isHidden: Bool) {
        self.agreementView.isErrorHighlighted = !isHidden
        guard self.errorLabel.isHidden != isHidden else {
            return
        }

        // Inside an animation the stack view postpones its layout, and the new height would come too late.
        self.errorLabel.isHidden = isHidden
        // The content and the sheet have to move in one animation, otherwise the button leaves the sheet.
        self.panModalAnimate({
            self.errorLabel.alpha = isHidden ? 0 : 1
            self.updateSheetHeight()
            self.view.layoutIfNeeded()
        })
    }

    @objc
    private func closeTapped() {
        self.dismiss(animated: true)
    }

    @objc
    private func continueTapped() {
        guard self.agreementView.isAccepted else {
            self.setErrorHidden(false)
            UIAccessibility.post(notification: .announcement, argument: self.errorLabel.text)
            return
        }

        self.continueButton.isEnabled = false
        // The authorization presents its own screens, so the sheet has to be gone by then.
        self.dismiss(animated: true) { [onAccept, marketingAgreementView] in
            onAccept(marketingAgreementView?.isSelected)
        }
    }
}

extension AgreementModalViewController: PanModalPresentable {
    var panScrollable: UIScrollView? { self.scrollView }

    var showDragIndicator: Bool { false }
}

extension AgreementModalViewController: AgreementViewDelegate {
    func agreementViewDidToggle(_ view: AgreementView) {
        self.setErrorHidden(true)
    }

    func agreementView(_ view: AgreementView, didSelect document: AgreementDocument) {
        document.present(from: self)
    }
}
