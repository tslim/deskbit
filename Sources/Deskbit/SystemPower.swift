import AppKit
import IOKit.pwr_mgt
import OSLog

@MainActor
final class SystemPower {
    static let shared = SystemPower()

    // IOMessage.h defines these as C macros that Swift cannot import.
    private enum Message: UInt32 {
        case canSleep = 0xe0000270
        case willSleep = 0xe0000280
        case cancelled = 0xe0000290
        case awake = 0xe0000300
    }

    private var connection: io_connect_t = 0
    private var port: IONotificationPortRef?
    private var notifier: io_object_t = 0
    private weak var monitor: Monitor?

    private init() {}

    func observe(_ monitor: Monitor) {
        self.monitor = monitor
        guard connection == 0 else { return }
        connection = IORegisterForSystemPower(nil, &port, { _, _, raw, argument in
            let token = Int(bitPattern: argument)
            MainActor.assumeIsolated {
                SystemPower.shared.receive(raw, token: token)
            }
        }, &notifier)
        if connection != 0, let port {
            IONotificationPortSetDispatchQueue(port, .main)
        } else {
            Logger(subsystem: "com.tslim.deskbit", category: "Power").error("Power registration failed; using workspace notifications.")
            let center = NSWorkspace.shared.notificationCenter
            center.addObserver(self, selector: #selector(sleepFallback), name: NSWorkspace.willSleepNotification, object: nil)
            center.addObserver(self, selector: #selector(wakeFallback), name: NSWorkspace.didWakeNotification, object: nil)
        }
    }

    private func receive(_ raw: UInt32, token: Int) {
        switch Message(rawValue: raw) {
        case .canSleep:
            IOAllowPowerChange(connection, token)
        case .willSleep:
            guard let monitor else {
                IOAllowPowerChange(connection, token)
                return
            }
            monitor.link.prepareForSleep(background: monitor.dashboard.scene(at: Date()),
                                         animated: monitor.animated) { [connection] in
                IOAllowPowerChange(connection, token)
            }
        case .awake, .cancelled:
            monitor?.wake()
        case nil:
            break
        }
    }

    @objc private func sleepFallback() {
        guard let monitor else { return }
        monitor.link.prepareForSleep(background: monitor.dashboard.scene(at: Date()), animated: monitor.animated) {}
    }

    @objc private func wakeFallback() { monitor?.wake() }
}
