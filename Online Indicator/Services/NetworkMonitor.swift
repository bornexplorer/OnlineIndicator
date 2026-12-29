import Foundation
import Network

/// The kind of interface currently carrying the system's traffic.
nonisolated enum ActiveInterface: Equatable {
    case wifi
    case ethernet
    case other
    case none
}

class NetworkMonitor {

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "NetworkMonitorQueue")

    /// Separate monitor that is satisfied only while a wired Ethernet link is usable.
    private let ethernetMonitor = NWPathMonitor(requiredInterfaceType: .wiredEthernet)
    private let ethernetQueue = DispatchQueue(label: "EthernetMonitorQueue")

    /// True while an Ethernet connection (cable / adapter with a usable link) is present.
    private(set) var isEthernetAvailable: Bool = false

    var pathChangedHandler: (() -> Void)?

    /// Called on the main queue when the primary interface type changes (old, new).
    var interfaceChangedHandler: ((ActiveInterface, ActiveInterface) -> Void)?

    private(set) var isConnected: Bool = false
    private(set) var activeInterface: ActiveInterface = .none

    /// BSD name (e.g. "en0") of the primary interface, if any.
    private(set) var activeInterfaceName: String?

    /// Last interface that was actually carrying traffic (never `.none`).
    private(set) var lastActiveInterface: ActiveInterface = .wifi

    func startMonitoring() {
        monitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isConnected = path.status == .satisfied
                self.pathChangedHandler?()

                let previous = self.activeInterface
                self.apply(path)
                if self.activeInterface != previous {
                    self.interfaceChangedHandler?(previous, self.activeInterface)
                }
            }
        }

        monitor.start(queue: queue)

        ethernetMonitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async {
                guard let self else { return }
                let available = path.status == .satisfied
                guard available != self.isEthernetAvailable else { return }
                self.isEthernetAvailable = available
                NotificationCenter.default.post(name: .ethernetAvailabilityChanged, object: nil)
            }
        }
        ethernetMonitor.start(queue: ethernetQueue)
        isEthernetAvailable = ethernetMonitor.currentPath.status == .satisfied

        let current = monitor.currentPath
        isConnected = current.status == .satisfied
        apply(current)
    }

    // MARK: - Helpers

    private func apply(_ path: NWPath) {
        if path.status == .satisfied, let primary = path.availableInterfaces.first {
            activeInterfaceName = primary.name
            switch primary.type {
            case .wifi:        activeInterface = .wifi
            case .wiredEthernet: activeInterface = .ethernet
            default:           activeInterface = .other
            }
        } else {
            activeInterfaceName = nil
            activeInterface = .none
        }
        if activeInterface == .wifi || activeInterface == .ethernet {
            lastActiveInterface = activeInterface
        }
    }
}
