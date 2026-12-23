import UIKit

protocol AgreementViewDelegate: AnyObject {
    func agreementViewDidToggle(_ view: AgreementView)
    func agreementView(_ view: AgreementView, didSelect document: AgreementDocument)
}

extension AgreementView {
    enum Appearance {
        static let checkboxSize: CGFloat = 44
        static let checkboxCenterX: CGFloat = 10
        static let checkboxImageSize: CGFloat = 20
        static let textLeading: CGFloat = 32

        static let checkedColor = UIColor.dynamic(light: .stepikVioletFixed, dark: .stepikViolet05Fixed)

        static var font: UIFont { UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: 16)) }
    }
}

/// A checkbox with the mandatory consent to the terms of use and personal data processing.
final class AgreementView: UIView {
    weak var delegate: AgreementViewDelegate?

    private(set) var isAccepted = false {
        didSet {
            self.checkbox.isSelected = self.isAccepted
            self.updateCheckboxColor()
        }
    }

    /// Highlights the checkbox after an attempt to continue without the consent.
    var isErrorHighlighted = false {
        didSet {
            self.updateCheckboxColor()
        }
    }

    private(set) lazy var checkbox: UIButton = {
        let button = UIButton(type: .custom)
        let configuration = UIImage.SymbolConfiguration(pointSize: Appearance.checkboxImageSize)
        button.setImage(UIImage(systemName: "square", withConfiguration: configuration), for: .normal)
        button.setImage(UIImage(systemName: "checkmark.square.fill", withConfiguration: configuration), for: .selected)
        button.accessibilityIdentifier = AccessibilityIdentifiers.Agreement.checkbox
        button.addTarget(self, action: #selector(self.checkboxTapped), for: .touchUpInside)
        return button
    }()

    private lazy var textView: UITextView = {
        let textView = UITextView()
        textView.isEditable = false
        textView.isScrollEnabled = false
        textView.backgroundColor = .clear
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.linkTextAttributes = [
            .foregroundColor: UIColor.stepikBlue,
            .underlineStyle: NSUnderlineStyle.single.rawValue
        ]
        textView.delegate = self
        return textView
    }()

    private lazy var checkboxCenterYConstraint = self.checkbox.centerYAnchor.constraint(equalTo: self.topAnchor)

    private lazy var linkAccessibilityElements = AgreementDocument.allCases.map { document in
        AgreementLinkAccessibilityElement(
            container: self,
            title: document.linkTitle,
            frameProvider: { [weak self] in self?.frame(of: document) ?? .zero },
            action: { [weak self] in self?.select(document) }
        )
    }

    /// VoiceOver reads the text once, as the checkbox label, and then offers each link separately.
    override var accessibilityElements: [Any]? {
        get { [self.checkbox] + self.linkAccessibilityElements }
        set {}
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        self.setup()
    }

    /// The touch area of the checkbox is larger than its image and goes beyond the bounds.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        super.point(inside: point, with: event) || self.checkbox.frame.contains(point)
    }

    private func setup() {
        self.backgroundColor = .clear

        self.addSubview(self.textView)
        self.addSubview(self.checkbox)
        self.textView.translatesAutoresizingMaskIntoConstraints = false
        self.checkbox.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            self.checkbox.centerXAnchor.constraint(equalTo: self.leadingAnchor, constant: Appearance.checkboxCenterX),
            self.checkboxCenterYConstraint,
            self.checkbox.widthAnchor.constraint(equalToConstant: Appearance.checkboxSize),
            self.checkbox.heightAnchor.constraint(equalToConstant: Appearance.checkboxSize),

            self.textView.topAnchor.constraint(equalTo: self.topAnchor),
            self.textView.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: Appearance.textLeading),
            self.textView.trailingAnchor.constraint(equalTo: self.trailingAnchor),
            self.textView.bottomAnchor.constraint(equalTo: self.bottomAnchor)
        ])

        self.updateText()
        self.updateCheckboxColor()

        self.registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: Self, _) in
            view.updateText()
        }
    }

    private func updateText() {
        let font = Appearance.font
        let text = String(
            format: NSLocalizedString("AgreementText", comment: ""),
            AgreementDocument.termsOfUse.linkTitle,
            AgreementDocument.privacyPolicy.linkTitle
        )
        let attributedText = NSMutableAttributedString(
            string: text,
            attributes: [.font: font, .foregroundColor: UIColor.stepikSystemPrimaryText]
        )
        for document in AgreementDocument.allCases {
            attributedText.addAttribute(
                .link,
                value: document.urlString,
                range: (text as NSString).range(of: document.linkTitle)
            )
        }

        self.textView.attributedText = attributedText
        self.checkbox.accessibilityLabel = text
        self.checkboxCenterYConstraint.constant = font.lineHeight / 2
    }

    private func updateCheckboxColor() {
        if self.isErrorHighlighted {
            self.checkbox.tintColor = .stepikRed
        } else {
            self.checkbox.tintColor = self.isAccepted ? Appearance.checkedColor : .stepikSystemPrimaryText
        }
    }

    private func frame(of document: AgreementDocument) -> CGRect {
        let range = (self.textView.text as NSString).range(of: document.linkTitle)
        guard range.location != NSNotFound,
              let start = self.textView.position(from: self.textView.beginningOfDocument, offset: range.location),
              let end = self.textView.position(from: start, offset: range.length),
              let textRange = self.textView.textRange(from: start, to: end) else {
            return .zero
        }

        let frame = self.textView.selectionRects(for: textRange)
            .map(\.rect)
            .filter { !$0.isEmpty }
            .reduce(CGRect.null) { $0.union($1) }
        return frame.isNull ? .zero : self.textView.convert(frame, to: self)
    }

    private func select(_ document: AgreementDocument) {
        self.delegate?.agreementView(self, didSelect: document)
    }

    @objc
    private func checkboxTapped() {
        self.isErrorHighlighted = false
        self.isAccepted.toggle()
        self.delegate?.agreementViewDidToggle(self)
    }
}

extension AgreementView: UITextViewDelegate {
    func textView(
        _ textView: UITextView,
        primaryActionFor textItem: UITextItem,
        defaultAction: UIAction
    ) -> UIAction? {
        guard case .link(let url) = textItem.content,
              let document = AgreementDocument.allCases.first(where: { $0.urlString == url.absoluteString }) else {
            return nil
        }
        return UIAction { [weak self] _ in self?.select(document) }
    }

    func textView(
        _ textView: UITextView,
        menuConfigurationFor textItem: UITextItem,
        defaultMenu: UIMenu
    ) -> UITextItem.MenuConfiguration? {
        nil
    }
}

private final class AgreementLinkAccessibilityElement: UIAccessibilityElement {
    private let frameProvider: () -> CGRect
    private let action: () -> Void

    override var accessibilityFrameInContainerSpace: CGRect {
        get { self.frameProvider() }
        set {}
    }

    init(container: UIView, title: String, frameProvider: @escaping () -> CGRect, action: @escaping () -> Void) {
        self.frameProvider = frameProvider
        self.action = action
        super.init(accessibilityContainer: container)
        self.accessibilityLabel = title
        self.accessibilityTraits = .link
    }

    override func accessibilityActivate() -> Bool {
        self.action()
        return true
    }
}
