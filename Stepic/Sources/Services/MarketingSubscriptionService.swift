import Foundation
import PromiseKit

protocol MarketingSubscriptionServiceProtocol: AnyObject {
    /// Saves the choice made before a social authorization. Does nothing unless this authorization created the account.
    func saveSignUpChoice(isSubscribed: Bool, for user: User, authorization: SocialAuthorizationTiming)
    /// Repeats the request if the choice made on sign-up has not reached the server yet.
    func retryPendingUpdate()

    func fetchIsSubscribed(profileID: Profile.IdType) -> Promise<Bool>
    func update(isSubscribed: Bool, profileID: Profile.IdType) -> Promise<Void>
}

/// Tells whether an account was created by the given social authorization.
///
/// The server does not report it, so the join date is compared with the start of the authorization. Both are
/// in server time, because the device clock may be wrong.
struct SocialAuthorizationTiming {
    /// Device time.
    let startDate: Date
    /// Device time.
    let responseDate: Date
    /// Server time, `nil` if the response does not contain it.
    let serverResponseDate: Date?

    func didCreateAccount(joinDate: Date?) -> Bool {
        guard let joinDate, let serverResponseDate = self.serverResponseDate else {
            return false
        }

        let duration = self.responseDate.timeIntervalSince(self.startDate)
        return duration >= 0 && joinDate >= serverResponseDate.addingTimeInterval(-duration)
    }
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

    /// Every account keeps its own choice, so another account on the same device can not discard it.
    private var pendingUpdates: [Profile.IdType: PendingUpdate] {
        get {
            self.userDefaults
                .data(forKey: Key.pendingUpdates.rawValue)
                .flatMap { try? JSONDecoder().decode([Profile.IdType: PendingUpdate].self, from: $0) } ?? [:]
        }
        set {
            self.userDefaults.set(
                newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue),
                forKey: Key.pendingUpdates.rawValue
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

    func saveSignUpChoice(isSubscribed: Bool, for user: User, authorization: SocialAuthorizationTiming) {
        guard authorization.didCreateAccount(joinDate: user.joinDate) else {
            return
        }

        self.pendingUpdates[user.profile] = PendingUpdate(
            userID: user.id,
            isSubscribed: isSubscribed,
            date: self.now()
        )
        self.retryPendingUpdate()
    }

    func retryPendingUpdate() {
        guard !self.pendingUpdates.isEmpty else {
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
        self.pendingUpdates[profileID] = nil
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
        let now = self.now()
        self.pendingUpdates = self.pendingUpdates.filter {
            now.timeIntervalSince($0.value.date) < Self.pendingUpdateLifetime
        }

        guard self.userAccountService.isAuthorized,
              let userID = self.userAccountService.currentUserID,
              let (profileID, pendingUpdate) = self.pendingUpdates.first(where: { $0.value.userID == userID }) else {
            return .value(())
        }

        return self.send(isSubscribed: pendingUpdate.isSubscribed, profileID: profileID).done {
            if self.pendingUpdates[profileID] == pendingUpdate {
                self.pendingUpdates[profileID] = nil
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
        case pendingUpdates = "marketingSubscriptionPendingUpdates"
    }

    private struct PendingUpdate: Codable, Equatable {
        let userID: User.IdType
        let isSubscribed: Bool
        let date: Date
    }
}
