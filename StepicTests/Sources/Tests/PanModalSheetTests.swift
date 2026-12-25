@testable import Stepic

import Nimble
import PanModal
import UIKit
import XCTest

/// Shows bottom sheets over a course screen as the app does and checks that a user can see and tap them.
@MainActor
final class PanModalSheetTests: XCTestCase {
    private var host: SearchScreenHost?

    override func tearDown() {
        self.host?.close()
        self.host = nil
        super.tearDown()
    }

    func testBuyButtonIsVisibleAndTappableAfterLoading() throws {
        let sheet = self.makePurchaseSheet(initialState: .loading)
        try self.present(sheet)

        sheet.displayModal(viewModel: .init(state: .result(data: self.makePurchaseViewModel())))
        self.host?.waitForLateCallbacks()

        let buyButton = try self.buyButton(in: sheet)
        expect(buyButton.isEnabled) == true
        try self.expectVisibleAndTappable(buyButton)
    }

    /// The data makes the sheet lay out its content in `viewDidLoad`.
    func testBuyButtonIsVisibleAndTappableWithInitialData() throws {
        let sheet = self.makePurchaseSheet(initialState: .result(data: self.makePurchaseViewModel()))
        try self.present(sheet)

        let buyButton = try self.buyButton(in: sheet)
        expect(buyButton.isEnabled) == true
        try self.expectVisibleAndTappable(buyButton)
    }

    func testContinueButtonOfAgreementSheetIsVisibleAndTappable() throws {
        let sheet = AgreementModalViewController(isMarketingAgreementEnabled: false) { _ in }
        try self.present(sheet)

        try self.expectVisibleAndTappable(sheet.continueButton)
    }

    // MARK: Helpers

    private func present(_ sheet: PanModalPresentable.LayoutType) throws {
        let screen = UIViewController()
        self.host = try SearchScreenHost(screen: screen, presentation: .tab)

        screen.presentPanModalWithCustomModalPresentationStyle(sheet)

        expect(sheet.viewIfLoaded?.window).toEventuallyNot(beNil(), timeout: .seconds(5))
        expect(sheet.isBeingPresented).toEventually(beFalse(), timeout: .seconds(5))
        self.host?.waitForLateCallbacks()
    }

    private func expectVisibleAndTappable(_ view: UIView, line: UInt = #line) throws {
        let window = try XCTUnwrap(self.host?.window)
        let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        let centerInWindow = view.convert(center, to: window)

        var ancestor: UIView? = view
        while let current = ancestor, current !== window {
            if let mask = current.layer.mask as? CAShapeLayer {
                expect(line: line, mask.path?.contains(view.convert(center, to: current))) == true
            }
            expect(line: line, current.isHidden) == false
            expect(line: line, current.alpha) > 0
            ancestor = current.superview
        }

        expect(line: line, window.bounds.contains(centerInWindow)) == true
        expect(line: line, window.hitTest(centerInWindow, with: nil)?.isDescendant(of: view)) == true
    }

    private func makePurchaseSheet(
        initialState: CourseInfoPurchaseModal.ViewControllerState
    ) -> CourseInfoPurchaseModalViewController {
        CourseInfoPurchaseModalViewController(
            interactor: PurchaseInteractorStub(),
            initialState: initialState,
            isPromoCodeAvailable: false
        )
    }

    private func buyButton(in sheet: UIViewController) throws -> UIControl {
        try XCTUnwrap(
            self.subviews(of: sheet.view)
                .first { $0.accessibilityIdentifier == AccessibilityIdentifiers.Purchase.buyButton } as? UIControl
        )
    }

    private func subviews(of view: UIView) -> [UIView] {
        view.subviews.flatMap { [$0] + self.subviews(of: $0) }
    }

    private func makePurchaseViewModel() -> CourseInfoPurchaseModalViewModel {
        CourseInfoPurchaseModalViewModel(
            courseTitle: "Course",
            courseCoverImageURL: nil,
            disclaimer: "",
            price: .init(displayPrice: "$45.99", promoDisplayPrice: nil, promoCodeName: nil),
            wishlist: .init(title: "Wishlist", isInWishlist: false, isLoading: false)
        )
    }
}

private struct PurchaseInteractorStub: CourseInfoPurchaseModalInteractorProtocol {
    func doModalLoad(request: CourseInfoPurchaseModal.ModalLoad.Request) {}
    func doCheckPromoCode(request: CourseInfoPurchaseModal.CheckPromoCode.Request) {}
    func doPromoCodeDidChange(request: CourseInfoPurchaseModal.PromoCodeDidChange.Request) {}
    func doWishlistMainAction(request: CourseInfoPurchaseModal.WishlistMainAction.Request) {}
    func doStartLearningPresentation(request: CourseInfoPurchaseModal.StartLearningPresentation.Request) {}
    func doPurchaseCourse(request: CourseInfoPurchaseModal.PurchaseCourse.Request) {}
    func doRestorePurchase(request: CourseInfoPurchaseModal.RestorePurchase.Request) {}
    func doRevealPromoCodeInput(request: CourseInfoPurchaseModal.RevealPromoCodeInput.Request) {}
}
