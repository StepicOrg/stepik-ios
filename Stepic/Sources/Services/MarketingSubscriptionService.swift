import Foundation
import PromiseKit

protocol MarketingSubscriptionServiceProtocol: AnyObject {
    /// Saves the choice made before a social authorization. Does nothing for an account that existed before it.
    func saveSignUpChoice(isSubscribed: Bool, for user: User)
    /// Repeats the request if the choice made on sign-up has not reached the server yet.
    func retryPendingUpdate()

    func fetchIsSubscribed(profileID: Profile.IdType) -> Promise<Bool>
    func update(isSubscribed: Bool, profileID: Profile.IdType) -> Promise<Void>
}

/// Reads and changes the subscription to marketing emails in the user's profile.
///
/// Requests run one after another, so a late retry can not overwrite a newer choice. Use the `default` instance:
/// separate instances do not wait for each other.
final class MarketingSubscriptionService: MarketingSubscriptionServiceProtocol {
    static let `default` = MarketingSubscriptionService(
        profilesNetworkService: ProfilesNetworkService(profilesAPI: ProfilesAPI()),
        userAccountService: UserAccountService()
    )

    /// An older choice may contradict the one made later on another device.
    private static let pendingUpdateLifetime: TimeInterval = 24 * 60 * 60

    private let profilesNetworkService: ProfilesNetworkServiceProtocol
    private let userAccountService: UserAccountServiceProtocol
    private let userDefaults: UserDefaults
    private let now: () -> Date

    private var lastRequest = Guarantee.value(())

    private var pendingUpdate: PendingUpdate? {
        get {
            self.userDefaults
                .data(forKey: Key.pendingUpdate.rawValue)
                .flatMap { try? JSONDecoder().decode(PendingUpdate.self, from: $0) }
        }
        set {
            self.userDefaults.set(
                newValue.flatMap { try? JSONEncoder().encode($0) },
                forKey: Key.pendingUpdate.rawValue
            )
        }
    }

    init(
        profilesNetworkService: ProfilesNetworkServiceProtocol,
        userAccountService: UserAccountServiceProtocol,
        userDefaults: UserDefaults = .standard,
        now: @escaping () -> Date = Date.init
    ) {
        self.profilesNetworkService = profilesNetworkService
        self.userAccountService = userAccountService
        self.userDefaults = userDefaults
        self.now = now
    }

    func saveSignUpChoice(isSubscribed: Bool, for user: User) {
        guard user.didJustRegister else {
            return
        }

        self.pendingUpdate = PendingUpdate(
            userID: user.id,
            profileID: user.profile,
            isSubscribed: isSubscribed,
            date: self.now()
        )
        self.retryPendingUpdate()
    }

    func retryPendingUpdate() {
        guard self.pendingUpdate != nil else {
            return
        }

        self.enqueue { self.sendPendingUpdate() }.cauterize()
    }

    func fetchIsSubscribed(profileID: Profile.IdType) -> Promise<Bool> {
        self.retryPendingUpdate()
        return self.enqueue {
            self.fetchProfile(id: profileID).map(\.subscribedForMarketing)
        }
    }

    func update(isSubscribed: Bool, profileID: Profile.IdType) -> Promise<Void> {
        self.pendingUpdate = nil
        return self.enqueue {
            self.send(isSubscribed: isSubscribed, profileID: profileID)
        }
    }

    // MARK: Private API

    private func enqueue<T>(_ request: @escaping () -> Promise<T>) -> Promise<T> {
        let result = self.lastRequest.then { request() }
        self.lastRequest = result.asVoid().recover { _ in }
        return result
    }

    private func sendPendingUpdate() -> Promise<Void> {
        guard let pendingUpdate = self.pendingUpdate else {
            return .value(())
        }

        guard self.now().timeIntervalSince(pendingUpdate.date) < Self.pendingUpdateLifetime else {
            self.pendingUpdate = nil
            return .value(())
        }

        guard self.userAccountService.isAuthorized,
              self.userAccountService.currentUserID == pendingUpdate.userID else {
            return .value(())
        }

        return self.send(
            isSubscribed: pendingUpdate.isSubscribed,
            profileID: pendingUpdate.profileID
        ).done {
            if self.pendingUpdate == pendingUpdate {
                self.pendingUpdate = nil
            }
        }
    }

    /// The request replaces the whole profile, so it has to be based on the current server state.
    private func send(isSubscribed: Bool, profileID: Profile.IdType) -> Promise<Void> {
        self.fetchProfile(id: profileID).then { profile -> Promise<Void> in
            let previousValue = profile.subscribedForMarketing
            guard previousValue != isSubscribed else {
                return .value(())
            }

            profile.subscribedForMarketing = isSubscribed

            return self.profilesNetworkService.update(profile: profile).asVoid().recover { error -> Promise<Void> in
                // The profile is a shared managed object. It must not keep a value that the server has not accepted.
                profile.subscribedForMarketing = previousValue
                throw error
            }
        }
    }

    private func fetchProfile(id: Profile.IdType) -> Promise<Profile> {
        self.profilesNetworkService.fetch(id: id).map { profile in
            guard let profile else {
                throw Error.profileNotFound
            }
            return profile
        }
    }

    // MARK: Inner Types

    enum Error: Swift.Error {
        case profileNotFound
    }

    private enum Key: String {
        case pendingUpdate = "marketingSubscriptionPendingUpdate"
    }

    private struct PendingUpdate: Codable, Equatable {
        let userID: User.IdType
        let profileID: Profile.IdType
        let isSubscribed: Bool
        let date: Date
    }
}
