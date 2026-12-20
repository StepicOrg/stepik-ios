//
//  BranchService.swift
//  Stepic
//
//  Created by Ostrenkiy on 12/11/2018.
//  Copyright © 2018 Alex Karpov. All rights reserved.
//

import BranchSDK
import Foundation

final class BranchService {
    private let deepLinkRoutingService: DeepLinkRoutingService
    private let scheduleNavigation: (@escaping () -> Void) -> Void

    /// - Parameter scheduleNavigation: Runs the routing to a link of a started session on the main queue,
    ///   for example once the interface is ready.
    init(
        deepLinkRoutingService: DeepLinkRoutingService,
        scheduleNavigation: @escaping (@escaping () -> Void) -> Void
    ) {
        self.deepLinkRoutingService = deepLinkRoutingService
        self.scheduleNavigation = scheduleNavigation
    }

    convenience init(scheduleNavigation: @escaping (@escaping () -> Void) -> Void) {
        self.init(
            deepLinkRoutingService: DeepLinkRoutingService(courseViewSource: .deepLink(url: "branch")),
            scheduleNavigation: scheduleNavigation
        )
    }

    func setup(launchOptions: [UIApplication.LaunchOptionsKey: Any]?) {
        Branch.getInstance().initSession(launchOptions: launchOptions) { params, _ in
            guard let data = params as? [String: AnyObject] else {
                return
            }

            self.scheduleNavigation { [weak self] in
                self?.deepLinkRoutingService.route(DeepLinkRoute(branchData: data))
            }
        }
    }

    func continueUserActivity(_ userActivity: NSUserActivity) {
        Branch.getInstance().continue(userActivity)
    }

    func openURL(
        app: UIApplication,
        open url: URL,
        options: [UIApplication.OpenURLOptionsKey: Any]
    ) {
        Branch.getInstance().application(app, open: url, options: options)
    }

    func canOpenWithBranch(url: URL) -> Bool {
        url.host == "stepik.app.link" || url.host == "stepik-alternate.app.link"
    }
}

// MARK: - DeepLinkRoute branch extension -

extension DeepLinkRoute {
    private enum BranchPayload: String {
        case screen
        case course
    }

    private enum BranchDeepLink: String {
        case course
    }

    init?(branchData data: [String: AnyObject]) {
        guard let screen = data[BranchPayload.screen.rawValue] as? String,
              let branchDeepLink = BranchDeepLink(rawValue: screen) else {
            return nil
        }

        switch branchDeepLink {
        case .course:
            if let idString = data[BranchPayload.course.rawValue] as? String,
               let id = Int(idString) {
                self = .course(courseID: id)
                return
            }
        }

        return nil
    }
}
