import Foundation
import PromiseKit

protocol MarketingSubscriptionServiceProtocol: AnyObject {
    /// Has to be called right before a social authorization starts. Pass `nil` if the user was not asked.
    func prepareSignUpChoice(isSubscribed: Bool?)
    /// Saves the prepared choice after the authorization. Does nothing unless this authorization created the account.
    func saveSignUpChoice(for user: User)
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
        userAccountService: UserAccountService(),
        fetchServerDate: { [authAPI = AuthAPI()] in authAPI.fetchServerDate() }
    )

    /// An older choice may contradict the one made later on another device.
    private static let pendingUpdateLifetime: TimeInterval = 24 * 60 * 60

    /// The `Date` header has no fractions of a second, so an account that joined within the same one may be older.
    private static let serverDatePrecision: TimeInterval = 1

    private let profilesNetworkService: ProfilesNetworkServiceProtocol
    private let userAccountService: UserAccountServiceProtocol
    private let fetchServerDate: () -> Promise<Date>
    private let userDefaults: UserDefaults
    private let now: () -> Date

    private var lastRequest = Guarantee.value(())
    private var signUpChoice: SignUpChoice?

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
        fetchServerDate: @escaping () -> Promise<Date>,
        userDefaults: UserDefaults = .standard,
        now: @escaping () -> Date = Date.init
    ) {
        self.profilesNetworkService = profilesNetworkService
        self.userAccountService = userAccountService
        self.fetchServerDate = fetchServerDate
        self.userDefaults = userDefaults
        self.now = now
    }

    func prepareSignUpChoice(isSubscribed: Bool?) {
        self.signUpChoice = isSubscribed.map {
            SignUpChoice(isSubscribed: $0, authorizationStartDate: self.fetchServerDate())
        }
    }

    func saveSignUpChoice(for user: User) {
        let choice = self.signUpChoice
        self.signUpChoice = nil

        // The server does not report whether the authorization created the account. An account that joined after
        // the server time requested before the authorization is new, however long the responses take.
        guard let choice,
              let startDate = choice.authorizationStartDate.value,
              let joinDate = user.joinDate,
              joinDate.timeIntervalSince(startDate) >= Self.serverDatePrecision else {
            return
        }

        self.pendingUpdates[user.profile] = PendingUpdate(
            userID: user.id,
            isSubscribed: choice.isSubscribed,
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

    private struct SignUpChoice {
        let isSubscribed: Bool
        /// Server time.
        let authorizationStartDate: Promise<Date>
    }

    private struct PendingUpdate: Codable, Equatable {
        let userID: User.IdType
        let isSubscribed: Bool
        let date: Date
    }
}
