import AppMetricaCore
import FirebaseAnalytics
import Foundation

protocol AnalyticsEngine: AnyObject {
    func sendAnalyticsEvent(named name: String, parameters: [String: Any]?, forceSend: Bool)
}

extension AnalyticsEngine {
    func sendAnalyticsEvent(named name: String) {
        self.sendAnalyticsEvent(named: name, parameters: nil, forceSend: false)
    }
}

// MARK: - FirebaseAnalyticsEngine: AnalyticsEngine -

final class FirebaseAnalyticsEngine: AnalyticsEngine {
    /// Firebase rejects string parameter values longer than this.
    private static let maximumStringValueLength = 100

    private let logEvent: (String, [String: Any]?) -> Void

    init(logEvent: @escaping (String, [String: Any]?) -> Void = FirebaseAnalytics.Analytics.logEvent) {
        self.logEvent = logEvent
    }

    func sendAnalyticsEvent(named name: String, parameters: [String: Any]?, forceSend: Bool) {
        guard name != "Course card seen" else {
            return
        }

        let processedName = self.processString(name)
        let processedParameters: [String: Any]? = {
            guard let parameters = parameters else {
                return nil
            }

            return Dictionary(
                uniqueKeysWithValues: parameters.compactMap { name, value in
                    self.processValue(value).map { (self.processString(name), $0) }
                }
            )
        }()

        self.logEvent(processedName, processedParameters)

        if LaunchArguments.analyticsDebugEnabled {
            print("Logging Firebase event: \(processedName), parameters: \(String(describing: processedParameters))")
        }
    }

    /// Returns nil for an empty value, because Firebase does not accept `NSNull`.
    private func processValue(_ value: Any) -> Any? {
        // A nil optional stored as `Any` is bridged to `NSNull`.
        if (value as AnyObject) is NSNull {
            return nil
        }

        if let string = value as? String {
            return self.truncate(string)
        }

        return value
    }

    /// Counts UTF-16 units, as `NSString` does, and never splits a composed character.
    private func truncate(_ string: String) -> String {
        let nsString = string as NSString

        guard nsString.length > Self.maximumStringValueLength else {
            return string
        }

        let endIndex = nsString.rangeOfComposedCharacterSequence(at: Self.maximumStringValueLength).location
        return nsString.substring(to: endIndex)
    }

    private func processString(_ string: String) -> String {
        guard string.containsWhitespace else {
            return string
        }

        return string
            .replacingOccurrences(of: " ", with: "_")
            .lowercased()
    }
}

// MARK: - AppMetricaAnalyticsEngine: AnalyticsEngine -

final class AppMetricaAnalyticsEngine: AnalyticsEngine {
    init() {}

    func sendAnalyticsEvent(named name: String, parameters: [String: Any]?, forceSend: Bool) {
        AppMetrica.reportEvent(name: name, parameters: parameters) { error in
            if LaunchArguments.analyticsDebugEnabled {
                print(
                    """
                    ERROR Logging AppMetrica event: \(name), parameters: \(String(describing: parameters)), \
                    error = \(error)
                    """
                )
            }
        }

        if LaunchArguments.analyticsDebugEnabled {
            print("Logging AppMetrica event: \(name), parameters: \(String(describing: parameters))")
        }
    }
}

// MARK: - StepikAnalyticsEngine: AnalyticsEngine -

final class StepikAnalyticsEngine: AnalyticsEngine {
    private static let batchSize = 30

    private let stepikMetricsNetworkService: StepikMetricsNetworkServiceProtocol
    private let networkReachabilityService: NetworkReachabilityServiceProtocol

    private var queue = Queue<JSONDictionary>()

    private let synchronizationQueue = DispatchQueue(
        label: "com.AlexKarpov.Stepic.StepikAnalyticsEngine",
        qos: .background
    )
    // TODO: Replace with pthread_mutex_t
    private let lock = NSLock()

    private let requestSemaphore = DispatchSemaphore(value: 1)

    init(
        stepikMetricsNetworkService: StepikMetricsNetworkServiceProtocol = StepikMetricsNetworkService(),
        networkReachabilityService: NetworkReachabilityServiceProtocol = NetworkReachabilityService()
    ) {
        self.stepikMetricsNetworkService = stepikMetricsNetworkService
        self.networkReachabilityService = networkReachabilityService

        self.deserializeQueueState()
        self.listenForChangesInNetworkReachabilityStatus()
    }

    // MARK: Protocol Conforming

    func sendAnalyticsEvent(named name: String, parameters: [String: Any]?, forceSend: Bool) {
        self.synchronizationQueue.async {
            self.handleEvent(name: name, parameters: parameters, forceSend: forceSend)

            if LaunchArguments.analyticsDebugEnabled {
                print("Logging Stepik event: \(name), parameters: \(String(describing: parameters))")
            }
        }
    }

    // MARK: Private API

    private func handleEvent(name: String, parameters: [String: Any]?, forceSend: Bool) {
        guard let eventParameters = parameters else {
            return
        }

        self.lock.lock()
        defer { self.lock.unlock() }

        self.queue.enqueue(eventParameters)

        self.serializeQueueState()
        self.sendEventsIfNeeded(forceSend: forceSend)
    }

    private func sendEventsIfNeeded(forceSend: Bool = false) {
        self.synchronizationQueue.async {
            self.requestSemaphore.wait()

            self.lock.lock()
            defer { self.lock.unlock() }

            let shouldSendEvents = self.queue.count >= Self.batchSize || forceSend
            guard shouldSendEvents else {
                self.requestSemaphore.signal()
                return
            }

            var queueCopy = self.queue
            var events = [JSONDictionary]()

            for _ in 0..<Self.batchSize {
                if let event = queueCopy.dequeue() {
                    events.append(event)
                } else {
                    break
                }
            }

            self.sendEvents(events)
        }
    }

    private func sendEvents(_ events: [JSONDictionary]) {
        self.stepikMetricsNetworkService.sendBatchMetrics(events).done {
            self.lock.lock()
            defer { self.lock.unlock() }

            for _ in 0..<events.count {
                _ = self.queue.dequeue()
            }

            self.serializeQueueState()
            self.sendEventsIfNeeded()

            if LaunchArguments.analyticsDebugEnabled {
                print("StepikAnalyticsEngine :: done send batch metrics")
            }
        }.ensure {
            self.requestSemaphore.signal()
        }.catch { error in
            if LaunchArguments.analyticsDebugEnabled {
                print("StepikAnalyticsEngine :: failed send batch metrics with error = \(error)")
            }
        }
    }

    private func listenForChangesInNetworkReachabilityStatus() {
        self.networkReachabilityService.startListening { networkReachabilityStatus in
            if networkReachabilityStatus == .reachable {
                self.sendEventsIfNeeded()
            }
        }
    }

    // MARK: Persistence

    private func serializeQueueState() {
        self.synchronizationQueue.async {
            do {
                var queueCopy = self.queue
                var events = [JSONDictionary]()

                for _ in 0..<queueCopy.count {
                    if let event = queueCopy.dequeue() {
                        events.append(event)
                    } else {
                        break
                    }
                }

                let encodedData = try JSONSerialization.data(withJSONObject: events, options: [])
                let fileURL = self.getQueueFileURL()

                try encodedData.write(to: fileURL, options: .atomic)
            } catch {
                print("StepikAnalyticsEngine :: failed serialize queue state with error = \(error)")
            }
        }
    }

    private func deserializeQueueState() {
        let fileURL = self.getQueueFileURL()

        guard let data = try? Data(contentsOf: fileURL) else {
            return
        }

        do {
            guard let events = try JSONSerialization.jsonObject(with: data, options: []) as? [JSONDictionary] else {
                return print("StepikAnalyticsEngine :: failed deserialize queue state")
            }

            for event in events {
                self.queue.enqueue(event)
            }
        } catch {
            print("StepikAnalyticsEngine :: failed deserialize queue state with error = \(error)")
        }
    }

    private func getQueueFileURL() -> URL {
        let paths = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)
        let documentsDirectory = paths[0]
        return documentsDirectory.appendingPathComponent("StepikAnalyticsEngineQueueState.txt")
    }
}
