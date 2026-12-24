@testable import Stepic

import Mockingjay
import Nimble
import UIKit
import XCTest

@MainActor
final class AgreementTests: XCTestCase {
    private var window: UIWindow?

    override func setUp() {
        super.setUp()
        // The consent only lets the flow continue. No request may leave the test.
        self.stub(everything, failure(NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)))
        self.setMarketingAgreementEnabled(false)
    }

    override func tearDown() {
        self.window?.rootViewController?.dismiss(animated: false)
        self.window?.isHidden = true
        self.window = nil
        DebugRemoteConfig.shared.setValue(nil, forKey: .isAuthMarketingAgreementEnabled)
        super.tearDown()
    }

    // MARK: Agreement

    func testLinksOpenRussianDocumentsInEveryLanguage() throws {
        expect(AgreementDocument.termsOfUse.urlString) == "https://welcome.stepik.org/ru/terms"
        expect(AgreementDocument.privacyPolicy.urlString) == "https://welcome.stepik.org/ru/privacy"

        for language in ["en", "ru"] {
            let path = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj"))
            let bundle = try XCTUnwrap(Bundle(path: path))
            for key in [
                "AgreementText", "AgreementTermsLinkTitle", "AgreementPrivacyLinkTitle", "AgreementError",
                "MarketingAgreementText", "MarketingAgreementDescription", "SettingsCellTitleMarketingSubscription"
            ] {
                expect(bundle.localizedString(forKey: key, value: nil, table: nil))
                    .toNot(equal(key), description: "\(language) \(key)")
            }
        }
    }

    func testAgreementIsNotAcceptedByDefault() {
        let view = AgreementView()

        expect(view.isAccepted) == false
        expect(view.checkbox.isSelected) == false
    }

    func testAgreementOffersCheckboxAndBothLinksToVoiceOver() throws {
        let view = AgreementView(frame: CGRect(x: 0, y: 0, width: 300, height: 100))
        view.layoutIfNeeded()
        let delegate = AgreementDelegateSpy()
        view.delegate = delegate

        let elements = try XCTUnwrap(view.accessibilityElements as? [NSObject])
        expect(elements.count) == 3
        expect(elements.first) === view.checkbox

        for element in elements.dropFirst() {
            expect(element.accessibilityTraits) == .link
            XCTAssertTrue(element.accessibilityActivate())
            let frame = try XCTUnwrap(element as? UIAccessibilityElement).accessibilityFrameInContainerSpace
            expect(frame.isEmpty) == false
        }
        expect(delegate.selectedDocuments) == [.termsOfUse, .privacyPolicy]
    }

    // MARK: Registration

    func testRegistrationWithoutAgreementShowsErrorAndDoesNotStart() throws {
        let viewController = try self.makeFilledRegistration()

        viewController.onRegisterClick(self)

        XCTAssertFalse(self.isLoading(viewController))
        expect(viewController.errorMessage?.string) == NSLocalizedString("AgreementError", comment: "")
        expect(viewController.agreementView.isErrorHighlighted) == true
        expect(viewController.registerButton.isEnabled) == true
    }

    func testAcceptingAgreementClearsErrorAndStartsRegistration() throws {
        let viewController = try self.makeFilledRegistration()
        viewController.onRegisterClick(self)

        viewController.agreementView.checkbox.sendActions(for: .touchUpInside)

        XCTAssertNil(viewController.errorMessage)
        expect(viewController.agreementView.isErrorHighlighted) == false

        viewController.onRegisterClick(self)

        XCTAssertTrue(self.isLoading(viewController))
    }

    func testRevokedAgreementBlocksRegistration() throws {
        let viewController = try self.makeFilledRegistration()
        viewController.agreementView.checkbox.sendActions(for: .touchUpInside)
        viewController.agreementView.checkbox.sendActions(for: .touchUpInside)

        viewController.onRegisterClick(self)

        XCTAssertFalse(self.isLoading(viewController))
        XCTAssertNotNil(viewController.errorMessage)
    }

    func testTogglingAgreementKeepsServerValidationError() throws {
        let viewController = try self.makeFilledRegistration()
        viewController.state = .validationError(message: "E-mail is taken")

        viewController.agreementView.checkbox.sendActions(for: .touchUpInside)

        expect(viewController.errorMessage?.string).to(contain("E-mail is taken"))
        expect(viewController.registerButton.isEnabled) == false
    }

    func testRegistrationContentIsReachableOnSmallScreen() throws {
        // On iPhone Duo such a window has a compact height, and the shorter layout for it fits 400 pt without scrolling.
        let viewController = try self.makeFilledRegistration(size: CGSize(width: 320, height: 300))

        viewController.onRegisterClick(self)
        viewController.view.layoutIfNeeded()

        let scrollView = try XCTUnwrap(viewController.scrollView)
        let button = try XCTUnwrap(viewController.registerButton)
        expect(scrollView.contentSize.height) > scrollView.bounds.height
        expect(button.frame.maxY) <= scrollView.contentSize.height
        expect(button.frame.minY) >= viewController.alertLabel.frame.maxY
        expect(viewController.alertLabel.frame.minY) >= viewController.agreementView.frame.maxY
        expect(viewController.agreementView.frame.height) > 0
    }

    // MARK: Social authorization

    func testSocialProviderAsksForAgreementFirst() throws {
        let (social, modal) = try self.openAgreementModal()

        XCTAssertNil(social.presenter?.pendingAuthProviderInfo)

        modal.continueButton.sendActions(for: .touchUpInside)

        expect(modal.errorLabel.isHidden) == false
        expect(modal.agreementView.isErrorHighlighted) == true
        XCTAssertTrue(social.presentedViewController === modal)
        XCTAssertNil(social.presenter?.pendingAuthProviderInfo)
    }

    func testModalGrowsToFitError() throws {
        let (_, modal) = try self.openAgreementModal()
        let initialHeight = modal.view.frame.height

        modal.continueButton.sendActions(for: .touchUpInside)

        expect(modal.view.frame.height) >= initialHeight + modal.errorLabel.intrinsicContentSize.height

        modal.agreementView.checkbox.sendActions(for: .touchUpInside)

        expect(modal.view.frame.height) == initialHeight
    }

    func testContinueButtonStaysInPlaceWhileErrorAppears() throws {
        let (_, modal) = try self.openAgreementModal()
        let initialMaxY = try self.visibleFrame(of: modal.continueButton).maxY

        modal.continueButton.sendActions(for: .touchUpInside)

        var maxShift: CGFloat = 0
        var sheetPositions = Set<CGFloat>()
        let end = Date(timeIntervalSinceNow: 1)
        while Date() < end {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.01))
            maxShift = max(maxShift, abs(try self.visibleFrame(of: modal.continueButton).maxY - initialMaxY))
            sheetPositions.insert(try self.visibleFrame(of: modal.view).minY.rounded())
        }

        expect(maxShift) <= 1
        // Several positions prove that the sheet was sampled while moving.
        expect(sheetPositions.count) > 3
    }

    func testModalIsFlushWithScreenEdges() throws {
        let (_, modal) = try self.openAgreementModal()
        let window = try XCTUnwrap(self.window)

        let sheetFrame = modal.view.convert(modal.view.bounds, to: window)
        expect(sheetFrame.minX) == 0
        expect(sheetFrame.width) == window.bounds.width
        expect(sheetFrame.maxY).to(beCloseTo(window.bounds.maxY, within: 0.5))
        expect(sheetFrame.minY) > window.safeAreaInsets.top

        let buttonFrame = modal.continueButton.convert(modal.continueButton.bounds, to: window)
        let expectedMaxY = window.bounds.maxY - window.safeAreaInsets.bottom
            - AgreementModalViewController.Appearance.insets.bottom
        expect(buttonFrame.maxY).to(beCloseTo(expectedMaxY, within: 0.5))
    }

    func testClosingModalCancelsSocialAuthorization() throws {
        let (social, modal) = try self.openAgreementModal()
        modal.agreementView.checkbox.sendActions(for: .touchUpInside)

        modal.dismiss(animated: false)

        expect(social.presentedViewController).toEventually(beNil(), timeout: .seconds(5))
        XCTAssertNil(social.presenter?.pendingAuthProviderInfo)
    }

    func testAcceptedModalContinuesOnceAfterDismissal() throws {
        let root = try self.show(UIViewController())
        var acceptedCount = 0
        var wasDismissed = false
        let modal = AgreementModalViewController(isMarketingAgreementEnabled: false) { [weak root] _ in
            acceptedCount += 1
            wasDismissed = root?.presentedViewController == nil
        }
        root.presentPanModalWithCustomModalPresentationStyle(modal)
        self.waitForPresentation(of: modal)

        modal.continueButton.sendActions(for: .touchUpInside)
        modal.agreementView.checkbox.sendActions(for: .touchUpInside)
        expect(modal.errorLabel.isHidden) == true
        expect(acceptedCount) == 0

        modal.continueButton.sendActions(for: .touchUpInside)

        expect(acceptedCount).toEventually(equal(1), timeout: .seconds(5))
        XCTAssertTrue(wasDismissed)
    }

    // MARK: Marketing emails

    func testMarketingAgreementIsHiddenWhenFeatureIsOff() throws {
        let registration = try self.makeFilledRegistration()
        XCTAssertNil(registration.marketingAgreementView)

        let (_, modal) = try self.openAgreementModal()
        XCTAssertNil(modal.marketingAgreementView)
    }

    func testMarketingAgreementReportsItsStateToVoiceOver() {
        let view = MarketingAgreementView()

        expect(view.isSelected) == false
        expect(view.accessibilityTraits) == .button

        view.sendActions(for: .touchUpInside)

        expect(view.isSelected) == true
        expect(view.accessibilityTraits) == [.button, .selected]
        expect(view.accessibilityLabel) == NSLocalizedString("MarketingAgreementText", comment: "")
    }

    func testMarketingAgreementDoesNotAffectMandatoryOneInRegistration() throws {
        self.setMarketingAgreementEnabled(true)
        let viewController = try self.makeFilledRegistration()
        let marketingView = try XCTUnwrap(viewController.marketingAgreementView)

        marketingView.sendActions(for: .touchUpInside)
        expect(viewController.agreementView.isAccepted) == false
        viewController.onRegisterClick(self)
        XCTAssertFalse(self.isLoading(viewController))

        marketingView.sendActions(for: .touchUpInside)
        expect(viewController.agreementView.isErrorHighlighted) == true

        viewController.agreementView.checkbox.sendActions(for: .touchUpInside)
        expect(marketingView.isSelected) == false
        viewController.onRegisterClick(self)
        XCTAssertTrue(self.isLoading(viewController))
    }

    func testRegistrationWithMarketingAgreementIsReachableOnSmallScreen() throws {
        self.setMarketingAgreementEnabled(true)
        let viewController = try self.makeFilledRegistration(size: CGSize(width: 320, height: 400))
        let marketingView = try XCTUnwrap(viewController.marketingAgreementView)

        viewController.onRegisterClick(self)
        viewController.view.layoutIfNeeded()

        let scrollView = try XCTUnwrap(viewController.scrollView)
        expect(marketingView.frame.height) > 0
        expect(marketingView.frame.minY) >= viewController.agreementView.frame.maxY
        expect(viewController.alertLabel.frame.minY) >= marketingView.frame.maxY
        expect(viewController.registerButton.frame.minY) >= viewController.alertLabel.frame.maxY
        expect(viewController.registerButton.frame.maxY) <= scrollView.contentSize.height
    }

    func testModalPassesMarketingChoice() throws {
        let cases: [(isEnabled: Bool, tapsCount: Int, expected: Bool?)] = [
            (false, 0, nil), (true, 0, false), (true, 1, true)
        ]
        for (isEnabled, tapsCount, expected) in cases {
            let root = try self.show(UIViewController())
            var choices: [Bool?] = []
            let modal = AgreementModalViewController(isMarketingAgreementEnabled: isEnabled) { choices.append($0) }
            root.presentPanModalWithCustomModalPresentationStyle(modal)
            self.waitForPresentation(of: modal)

            for _ in 0..<tapsCount {
                modal.marketingAgreementView?.sendActions(for: .touchUpInside)
            }
            modal.continueButton.sendActions(for: .touchUpInside)
            expect(modal.errorLabel.isHidden) == false
            expect(choices.isEmpty) == true

            modal.agreementView.checkbox.sendActions(for: .touchUpInside)
            modal.continueButton.sendActions(for: .touchUpInside)

            expect(choices.count).toEventually(equal(1), timeout: .seconds(5))
            XCTAssertEqual(choices.first, .some(expected))
        }
    }

    // MARK: Helpers

    private func setMarketingAgreementEnabled(_ isEnabled: Bool) {
        DebugRemoteConfig.shared.setValue(isEnabled ? "true" : "false", forKey: .isAuthMarketingAgreementEnabled)
    }

    private func waitForPresentation(of viewController: UIViewController) {
        expect(viewController.isBeingPresented).toEventually(beFalse(), timeout: .seconds(5))
    }

    /// Frame on the screen at the current moment of an animation.
    private func visibleFrame(of view: UIView) throws -> CGRect {
        let window = try XCTUnwrap(self.window?.layer.presentation())
        let layer = try XCTUnwrap(view.layer.presentation())
        return layer.convert(layer.bounds, to: window)
    }

    private func isLoading(_ viewController: RegistrationViewController) -> Bool {
        if case .loading = viewController.state {
            return true
        }
        return false
    }

    private func show<T: UIViewController>(_ viewController: T, size: CGSize? = nil) throws -> T {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        if let size {
            window.frame = CGRect(origin: .zero, size: size)
        }
        window.rootViewController = viewController
        window.isHidden = false
        window.layoutIfNeeded()
        self.window = window
        return viewController
    }

    private func makeFilledRegistration(size: CGSize? = nil) throws -> RegistrationViewController {
        let storyboard = UIStoryboard(name: "Auth", bundle: nil)
        let viewController = try self.show(
            XCTUnwrap(
                storyboard.instantiateViewController(withIdentifier: "Registration") as? RegistrationViewController
            ),
            size: size
        )
        for textField in [
            viewController.nameTextField, viewController.emailTextField, viewController.passwordTextField
        ] {
            textField?.text = "test"
            textField?.sendActions(for: .editingChanged)
        }
        expect(viewController.registerButton.isEnabled) == true
        return viewController
    }

    private func openAgreementModal() throws -> (SocialAuthViewController, AgreementModalViewController) {
        let storyboard = UIStoryboard(name: "Auth", bundle: nil)
        let social = try self.show(
            XCTUnwrap(storyboard.instantiateViewController(withIdentifier: "SocialAuth") as? SocialAuthViewController)
        )
        social.collectionView(social.collectionView, didSelectItemAt: IndexPath(item: 0, section: 0))
        let modal = try XCTUnwrap(social.presentedViewController as? AgreementModalViewController)
        self.waitForPresentation(of: modal)
        return (social, modal)
    }
}

private final class AgreementDelegateSpy: AgreementViewDelegate {
    private(set) var selectedDocuments: [AgreementDocument] = []

    func agreementViewDidToggle(_ view: AgreementView) {}

    func agreementView(_ view: AgreementView, didSelect document: AgreementDocument) {
        self.selectedDocuments.append(document)
    }
}
