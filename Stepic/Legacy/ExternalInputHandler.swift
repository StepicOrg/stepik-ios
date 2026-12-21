import GoogleSignIn
import UIKit
import VK_ios_sdk

/// Handles inputs that open the app: URLs (authorization callbacks, widget links, Branch and other deep links),
/// user activities (universal links, Siri shortcuts, Spotlight) and quick actions.
///
/// With the scene lifecycle UIKit delivers them to the scene delegate, which passes them here
/// through `ExternalInputGate` once the interface is ready.
protocol ExternalInputHandling: AnyObject {
    /// Whether the URL completes a sign-in started on the authorization screen.
    /// Such URLs bypass `ExternalInputGate`: on first launch the gate waits for that screen to close.
    func isAuthorizationCallback(_ url: URL) -> Bool

    @discardableResult
    func openURL(_ url: URL, options: [UIApplication.OpenURLOptionsKey: Any]) -> Bool

    @discardableResult
    func continueUserActivity(_ userActivity: NSUserActivity) -> Bool

    func performShortcutItem(_ shortcutItem: UIApplicationShortcutItem) -> Bool
}

final class ExternalInputHandler: ExternalInputHandling {
    private let branchService: BranchService
    private let widgetService: WidgetService
    private let applicationShortcutService: ApplicationShortcutServiceProtocol
    private let siriShortcutsContinueUserActivityService: SiriShortcutsContinueUserActivityServiceProtocol
    private let spotlightContinueUserActivityService: SpotlightContinueUserActivityServiceProtocol

    init(
        branchService: BranchService,
        widgetService: WidgetService,
        applicationShortcutService: ApplicationShortcutServiceProtocol = ApplicationShortcutService(),
        siriShortcutsContinueUserActivityService: SiriShortcutsContinueUserActivityServiceProtocol =
            SiriShortcutsContinueUserActivityService(),
        spotlightContinueUserActivityService: SpotlightContinueUserActivityServiceProtocol =
            SpotlightContinueUserActivityService()
    ) {
        self.branchService = branchService
        self.widgetService = widgetService
        self.applicationShortcutService = applicationShortcutService
        self.siriShortcutsContinueUserActivityService = siriShortcutsContinueUserActivityService
        self.spotlightContinueUserActivityService = spotlightContinueUserActivityService
    }

    // MARK: Opening a URL-Specified Resource

    /// Matches the authorization branches of `openURL(_:options:)`.
    func isAuthorizationCallback(_ url: URL) -> Bool {
        let socialSchemes = [
            "vk\(StepikApplicationsInfo.SocialInfo.AppIds.vk)",
            "fb\(StepikApplicationsInfo.SocialInfo.AppIds.facebook)"
        ]
        if let scheme = url.scheme?.lowercased(),
           socialSchemes.contains(scheme) || scheme.hasPrefix("com.googleusercontent.apps.") {
            return true
        }

        return Parser.codeFromURL(url) != nil || url.getKeyVals()?["error"] == "social_signup_with_existing_email"
    }

    @discardableResult
    func openURL(_ url: URL, options: [UIApplication.OpenURLOptionsKey: Any]) -> Bool {
        let sourceApplicationOrNil = options[.sourceApplication] as? String

        if VKSdk.processOpen(url, fromApplication: sourceApplicationOrNil) {
            return true
        }
        if GIDSignIn.sharedInstance.handle(url) {
            return true
        }
        if url.scheme == "vk\(StepikApplicationsInfo.SocialInfo.AppIds.vk)"
            || url.scheme == "fb\(StepikApplicationsInfo.SocialInfo.AppIds.facebook)" {
            return true
        }

        if let code = Parser.codeFromURL(url) {
            // Auth token
            NotificationCenter.default.post(
                name: Foundation.Notification.Name(rawValue: "ReceivedAuthorizationCodeNotification"),
                object: self,
                userInfo: ["code": code]
            )
        } else if let queryDict = url.getKeyVals(),
                  let error = queryDict["error"], error == "social_signup_with_existing_email" {
            // Auth redirect with registered email
            let email = (queryDict["email"] ?? "").removingPercentEncoding
            if let topViewController = ControllerHelper.getTopViewController() as? AuthNavigationViewController {
                topViewController.route(from: .social, to: .email(email: email))
            }
        } else if self.branchService.canOpenWithBranch(url: url) {
            self.branchService.openURL(app: UIApplication.shared, open: url, options: options)
        } else if self.widgetService.canOpenRouteURL(url) {
            self.widgetService.openRouteURL(url)
        } else {
            // Other actions
            self.routeDeepLink(url)
        }

        return true
    }

    // MARK: Continuing User Activity and Handling Quick Actions

    @discardableResult
    func continueUserActivity(_ userActivity: NSUserActivity) -> Bool {
        if userActivity.activityType == NSUserActivityTypeBrowsingWeb {
            if let url = userActivity.webpageURL {
                if self.branchService.canOpenWithBranch(url: url) {
                    self.branchService.continueUserActivity(userActivity)
                } else {
                    self.routeDeepLink(url)
                }
                return true
            }
        }

        if self.siriShortcutsContinueUserActivityService.continueUserActivity(userActivity) {
            return true
        }
        if self.spotlightContinueUserActivityService.continueUserActivity(userActivity) {
            return true
        }

        return false
    }

    func performShortcutItem(_ shortcutItem: UIApplicationShortcutItem) -> Bool {
        self.applicationShortcutService.handleShortcutItem(shortcutItem)
    }

    // MARK: Private Helpers

    private func routeDeepLink(_ url: URL) {
        let deepLinkRoutingService = DeepLinkRoutingService()

        DispatchQueue.main.async {
            deepLinkRoutingService.route(path: url.absoluteString)
        }
    }
}
