import Combine
import Foundation
import SysbarCore

/// One `RemoteMonitor` per device, so several can be sampled at once. Publishes whenever any of
/// them changes, which keeps the status dot on every device tab current.
@MainActor
final class RemoteMonitors: ObservableObject {
    private var monitors: [UUID: RemoteMonitor] = [:]
    private var changes: [UUID: AnyCancellable] = [:]
    private var stops: [UUID: Task<Void, Never>] = [:]

    func monitor(for id: UUID) -> RemoteMonitor {
        if let monitor = monitors[id] { return monitor }
        let monitor = RemoteMonitor()
        monitors[id] = monitor
        changes[id] = monitor.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
        return monitor
    }

    /// Starts sampling `device`, or leaves a running session alone so its graphs keep their history.
    func watch(_ device: RemoteDevice) {
        let monitor = monitor(for: device.id)
        if monitor.isMonitoring(device) { return }
        monitor.start(device, interval: device.interval)
    }

    /// Starts `device` afresh, after a failure the user asks to retry.
    func restart(_ device: RemoteDevice) {
        monitor(for: device.id).start(device, interval: device.interval)
    }

    /// The panel is open again: nothing stops while it is.
    func cancelScheduledStops() {
        stops.values.forEach { $0.cancel() }
        stops = [:]
    }

    /// After the panel closes, each device keeps being sampled for as long as it is set to, so its
    /// graphs cover that time when the panel opens again.
    func scheduleStops(for devices: [RemoteDevice]) {
        cancelScheduledStops()
        for device in devices {
            guard let monitor = monitors[device.id], let seconds = device.keepMonitoring.seconds else { continue }
            guard seconds > 0 else {
                monitor.stop()
                continue
            }
            stops[device.id] = Task {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                guard !Task.isCancelled else { return }
                monitor.stop()
            }
        }
    }

    /// Stops sessions of deleted devices, and reconnects those whose connection settings changed.
    func reconcile(with devices: [RemoteDevice]) {
        for (id, monitor) in monitors {
            guard let device = devices.first(where: { $0.id == id }) else {
                monitor.stop()
                continue
            }
            if monitor.isOutdated(by: device) { restart(device) }
        }
    }

    /// Closes every connection this run opened. Called as the app quits, so nothing outlives it.
    func closeConnections() {
        monitors.values.forEach { $0.closeConnections() }
    }
}
