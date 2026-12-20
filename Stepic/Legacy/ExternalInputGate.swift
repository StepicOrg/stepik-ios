import Foundation

/// Holds navigation caused by external inputs (URLs, user activities, quick actions, notification taps,
/// Branch links) until the interface can show it, then runs it once, in arrival order.
///
/// The interface is ready when the scene's root view controller has appeared and the scene is in the
/// foreground and active. A cold launch therefore waits for the first appearance of the root, and an input
/// that arrives while the app is in the background or inactive waits for the scene to become active again.
///
/// The app has a single scene (`UIApplicationSupportsMultipleScenes` is `false`), so one gate serves the app.
@MainActor
final class ExternalInputGate {
    /// Identifies inputs that must not be queued twice, for example the same link opened again
    /// before the first one was delivered. Inputs without a key are never merged.
    enum Key: Hashable {
        case url(URL)
        case shortcutItem(type: String)
    }

    private struct PendingInput {
        let key: Key?
        let action: () -> Void
    }

    private var isSceneActive = false
    private var didRootAppear = false
    private var pendingInputs: [PendingInput] = []
    private var isDelivering = false

    var isReady: Bool { self.isSceneActive && self.didRootAppear }

    /// Runs `action` now when the interface is ready, otherwise once it becomes ready.
    ///
    /// - Returns: `false` when the input is dropped because its `key` matches a pending input.
    @discardableResult
    func enqueue(key: Key? = nil, _ action: @escaping () -> Void) -> Bool {
        if let key = key, self.pendingInputs.contains(where: { $0.key == key }) {
            return false
        }

        self.pendingInputs.append(PendingInput(key: key, action: action))
        self.deliverIfReady()
        return true
    }

    func sceneDidBecomeActive() {
        self.isSceneActive = true
        self.deliverIfReady()
    }

    func sceneWillResignActive() {
        self.isSceneActive = false
    }

    func rootDidAppear() {
        self.didRootAppear = true
        self.deliverIfReady()
    }

    /// A reconnected scene creates a new root, so inputs wait for its appearance again.
    func sceneDidDisconnect() {
        self.isSceneActive = false
        self.didRootAppear = false
    }

    private func deliverIfReady() {
        // An action may enqueue another input: it is appended and delivered by the running loop.
        guard !self.isDelivering else {
            return
        }

        self.isDelivering = true
        defer { self.isDelivering = false }

        while self.isReady, !self.pendingInputs.isEmpty {
            let input = self.pendingInputs.removeFirst()
            input.action()
        }
    }
}
