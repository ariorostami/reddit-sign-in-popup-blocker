import Foundation
import Network
import Observation

/// Whether the device is online, and whether the connection costs money.
@MainActor @Observable
final class NetworkStatus {
    private(set) var isOnline = true
    /// Cellular, or Wi-Fi shared from a phone. Quality and autoplay settings treat it as cellular.
    private(set) var isCellular = false
    @ObservationIgnored private let monitor = NWPathMonitor()

    init(isMonitoring: Bool = true) {
        guard isMonitoring else { return }
        monitor.pathUpdateHandler = { @Sendable [weak self] path in
            let online = path.status == .satisfied, expensive = path.isExpensive
            Task { @MainActor in
                guard let self else { return }
                if self.isOnline != online { self.isOnline = online }
                if self.isCellular != expensive { self.isCellular = expensive }
            }
        }
        monitor.start(queue: DispatchQueue(label: "skerry.network"))
    }

    deinit { monitor.cancel() }
}
