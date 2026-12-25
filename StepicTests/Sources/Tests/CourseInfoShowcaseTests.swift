@testable import Stepic

import Nimble
import PromiseKit
import SwiftyJSON
import UIKit
import XCTest

@MainActor
final class CourseInfoShowcaseTests: XCTestCase {
    private let presenterSpy = CourseInfoPresenterSpy()
    private let remoteConfigValues = RemoteConfigValuesStub()
    private var courses: [Course] = []
    private var host: SearchScreenHost?

    override func tearDown() {
        self.host?.close()
        self.host = nil
        self.courses.forEach(CoreDataHelper.shared.context.delete)
        self.courses = []
        super.tearDown()
    }

    // MARK: Model

    func testProductKindParsing() {
        let expectations: [(json: String?, kind: Course.ProductKind?)] = [
            ("showcase", .showcase),
            ("plain", .plain),
            ("future_kind", nil),
            (nil, nil)
        ]

        for (json, kind) in expectations {
            let course = self.makeCourse(kind: json, isPaid: false)

            expect(course.productKindString == json) == true
            expect(course.productKind == kind) == true
            expect(course.isShowcase) == (kind == .showcase)
        }
    }

    func testShowcaseURL() {
        expect(StepikURLFactory().makeCoursePromo(id: 191)?.absoluteString)
            == "\(StepikApplicationsInfo.stepikURL)/course/191/promo"
    }

    // MARK: Interactor

    func testPaidShowcaseIsShownWithoutMobileTier() {
        let interactor = self.makeInteractor(course: self.makeCourse(kind: "showcase", isPaid: true))
        interactor.doCourseRefresh(request: .init())

        expect(self.presenterSpy.isCourseShown).toEventually(beTrue(), timeout: .seconds(5))
    }

    func testPaidShowcaseDoesNotOfferRestoringPurchase() {
        let provider = CourseInfoProviderStub(course: self.makeCourse(kind: "showcase", isPaid: true))
        let interactor = self.makeInteractor(provider: provider, isAuthorized: true)
        interactor.doCourseRefresh(request: .init())

        expect(self.presenterSpy.isCourseShown).toEventually(beTrue(), timeout: .seconds(5))
        expect(self.presenterSpy.isRestorePurchaseAvailable) == false
        expect(provider.mobileTierFetchesCount) == 0
    }

    func testPaidPlainCourseIsNotShownWithoutMobileTier() {
        let interactor = self.makeInteractor(course: self.makeCourse(kind: "plain", isPaid: true))
        // The first request reads the cache and does not report a failure, the second one goes to the network
        interactor.doCourseRefresh(request: .init())
        interactor.doOnlineModeReset(request: .init())

        expect(self.presenterSpy.courseResults).toEventuallyNot(beEmpty(), timeout: .seconds(5))
        expect(self.presenterSpy.isCourseShown) == false
    }

    func testMainActionOpensShowcaseWithoutAuthorization() {
        let course = self.makeCourse(kind: "showcase", isPaid: false)
        let interactor = self.makeInteractor(course: course)
        interactor.doCourseRefresh(request: .init())
        expect(self.presenterSpy.isCourseShown).toEventually(beTrue(), timeout: .seconds(5))

        interactor.doMainCourseAction(request: .init())

        expect(self.presenterSpy.showcaseCoursesIDs) == [course.id]
        expect(self.presenterSpy.authorizationsCount) == 0
    }

    // MARK: Screen

    func testShowcaseHeader() throws {
        let screen = try self.showScreen(course: self.makeCourse(kind: "showcase", isPaid: true))
        let button = try self.actionButton(in: screen)
        let card = try self.card(in: screen)

        expect(button.title(for: .normal)) == NSLocalizedString("CourseInfoShowcaseOpenInBrowser", comment: "")
        expect(button.isEnabled) == true
        expect(card.isHidden) == false
        expect(self.texts(in: card).last).to(
            contain(NSLocalizedString("CourseInfoShowcaseWishlistText", comment: ""))
        )
        try self.expectCardFits(in: screen)
    }

    func testShowcaseTextDoesNotOfferUnavailableWishlist() throws {
        let screen = try self.showScreen(
            course: self.makeCourse(kind: "showcase", isPaid: false),
            isWishlistAvailable: false
        )

        expect(self.texts(in: try self.card(in: screen))) == [
            NSLocalizedString("CourseInfoShowcaseTitle", comment: ""),
            NSLocalizedString("CourseInfoShowcaseText", comment: "")
        ]
    }

    func testShowcaseHeaderFitsLargerTextAndOtherWidths() throws {
        let screen = try self.showScreen(course: self.makeCourse(kind: "showcase", isPaid: true))
        let initialHeight = try self.card(in: screen).bounds.height
        let window = try XCTUnwrap(self.host?.window)

        window.traitOverrides.preferredContentSizeCategory = .accessibilityLarge
        window.layoutIfNeeded()
        expect(try self.card(in: screen).bounds.height).toEventually(beGreaterThan(initialHeight))
        try self.expectCardFits(in: screen)

        window.traitOverrides.preferredContentSizeCategory = .large
        window.frame.size.width -= 60
        window.layoutIfNeeded()
        expect(try self.card(in: screen).bounds.height).toEventually(beGreaterThanOrEqualTo(initialHeight))
        try self.expectCardFits(in: screen)
    }

    func testOtherCoursesKeepOrdinaryHeader() throws {
        for kind in ["plain", "future_kind", nil] {
            let screen = try self.showScreen(course: self.makeCourse(kind: kind, isPaid: false))

            expect(try self.actionButton(in: screen).title(for: .normal))
                == NSLocalizedString("WidgetButtonJoin", comment: "")
            expect(try self.card(in: screen).isHidden) == true
            try self.expectActionButtonBelowNavigationBar(in: screen)

            self.host?.close()
        }
    }

    // MARK: Helpers

    private func makeCourse(kind: String?, isPaid: Bool) -> Course {
        var json = TestData.courseWithoutDefaultPromoCode
        json["title"].string = "Data Science"
        json["is_paid"].bool = isPaid
        json["product_kind"].string = kind
        let course = Course(json: json)
        self.courses.append(course)
        return course
    }

    private func makeInteractor(course: Course) -> CourseInfoInteractor {
        self.makeInteractor(provider: CourseInfoProviderStub(course: course), isAuthorized: false)
    }

    private func makeInteractor(provider: CourseInfoProviderStub, isAuthorized: Bool) -> CourseInfoInteractor {
        self.remoteConfigValues.values[.purchaseFlow] = CoursePurchaseFlowType.iap.rawValue

        return .makeStubbed(
            provider: provider,
            presenter: self.presenterSpy,
            remoteConfigValues: self.remoteConfigValues,
            isAuthorized: isAuthorized
        )
    }

    private func showScreen(course: Course, isWishlistAvailable: Bool = true) throws -> CourseInfoViewController {
        let screen = CourseInfoViewController(
            interactor: CourseInfoInteractorStub(),
            availableTabs: [.info],
            initialTab: .info
        )
        let host = try SearchScreenHost(screen: screen, presentation: .tab)
        self.host = host

        let presenter = CourseInfoPresenter(urlFactory: StepikURLFactory())
        presenter.viewController = screen
        presenter.presentCourse(
            response: .init(
                result: .success(
                    .init(
                        course: course,
                        isWishlistAvailable: isWishlistAvailable,
                        isCourseRevenueAvailable: false,
                        coursePurchaseFlow: .iap,
                        promoCode: nil,
                        mobileTier: nil,
                        shouldCheckIAPPurchaseSupport: course.isPaid,
                        isSupportedIAPPurchase: false,
                        isRestorePurchaseAvailable: false
                    )
                )
            )
        )
        host.window.layoutIfNeeded()
        return screen
    }

    private func subviews<View: UIView>(_ type: View.Type, in view: UIView) -> [View] {
        view.subviews.flatMap { subview in
            [subview as? View].compactMap { $0 } + self.subviews(type, in: subview)
        }
    }

    private func actionButton(in screen: UIViewController) throws -> UIButton {
        try XCTUnwrap(
            self.subviews(UIButton.self, in: screen.view).first { $0.accessibilityIdentifier == "actionButton" }
        )
    }

    private func card(in screen: UIViewController) throws -> CourseInfoShowcaseView {
        try XCTUnwrap(self.subviews(CourseInfoShowcaseView.self, in: screen.view).first)
    }

    private func texts(in card: UIView) -> [String] {
        self.subviews(UILabel.self, in: card).compactMap(\.text)
    }

    private func expectActionButtonBelowNavigationBar(in screen: UIViewController, line: UInt = #line) throws {
        let button = try self.actionButton(in: screen)
        let buttonFrame = button.convert(button.bounds, to: screen.view)
        expect(line: line, buttonFrame.minY) >= screen.view.safeAreaInsets.top

        // The bar takes the touches even where it is transparent.
        let window = try XCTUnwrap(self.host?.window)
        for y in [buttonFrame.minY + 1, buttonFrame.midY] {
            let point = screen.view.convert(CGPoint(x: buttonFrame.midX, y: y), to: window)
            expect(line: line, window.hitTest(point, with: nil)?.isDescendant(of: screen.view)) == true
        }
    }

    /// Checks the layout from the design: 45 pt around the card, 14 and 16 pt inside it, 16 pt below it.
    private func expectCardFits(in screen: UIViewController) throws {
        let card = try self.card(in: screen)
        let header = try XCTUnwrap(self.subviews(CourseInfoHeaderView.self, in: screen.view).first)
        let button = try self.actionButton(in: screen)
        let labels = self.subviews(UILabel.self, in: card)
        let cardFrame = card.convert(card.bounds, to: header)
        let buttonFrame = button.convert(button.bounds, to: header)
        expect(buttonFrame.height).to(beCloseTo(44, within: 0.5))
        expect(buttonFrame.width).to(beCloseTo(header.bounds.width * 264 / 414, within: 2))
        let safeAreaWidth = header.safeAreaLayoutGuide.layoutFrame.width

        expect(cardFrame.width).to(beCloseTo(safeAreaWidth - 90, within: 1))
        expect(header.bounds.maxY - cardFrame.maxY).to(beCloseTo(16, within: 1))
        expect(buttonFrame.minY) >= header.safeAreaInsets.top

        for label in labels {
            let fittingSize = label.sizeThatFits(CGSize(width: label.bounds.width, height: .greatestFiniteMagnitude))
            expect(label.bounds.height) >= floor(fittingSize.height)
            expect(label.frame.minX).to(beCloseTo(16, within: 1))
        }
        expect(card.bounds.maxY - (labels.map(\.frame.maxY).max() ?? 0)).to(beCloseTo(14, within: 2))
    }
}
