import Combine
import CoreBluetooth
import Foundation
import OSLog

struct DisplayStatus {
    enum Kind {
        case idle, connecting, sending, success, warning, error
        case delivered(seconds: TimeInterval)
    }

    let kind: Kind
    let message: String

    init(_ kind: Kind, _ message: String) {
        self.kind = kind
        self.message = message
    }
}

// The central manager delivers both delegates on the main queue.
@MainActor
final class MiniToo: NSObject, ObservableObject, @preconcurrency CBCentralManagerDelegate, @preconcurrency CBPeripheralDelegate {
    @Published private(set) var status = DisplayStatus(.idle, "Live updates off")
    @Published private(set) var busy = false
    private static let log = Logger(subsystem: "com.tslim.deskbit", category: "Live")
    private let serviceID = CBUUID(string: "49535343-FE7D-4AE5-8FA9-9FAFD205E455")
    private let writeID = CBUUID(string: "49535343-8841-43F4-A8D4-ECBE34729BB3")
    private let notifyID = CBUUID(string: "49535343-1E4D-4BD9-BA61-23C647249616")
    private var radio: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var writer: CBCharacteristic?
    private var devices: [UUID: CBPeripheral] = [:]
    private var timeout: Task<Void, Never>?
    private var liveRecheck: (at: ContinuousClock.Instant, task: Task<Void, Never>)?
    private var packets: ArraySlice<[UInt8]> = []
    private var frameStarted: TimeInterval = 0
    var onLiveReady: (@MainActor () -> Void)?
    private var transfer = PacketWindow()
    private var liveBatchLimit = 4
    private(set) var sleeping = false
    private var pendingScene: LiveDashboard.Frame?
    private var sleepDeadline: Task<Void, Never>?
    private var allowSleep: (() -> Void)?

    enum Request { case find, live }

    @Published private var live: LiveDashboard?
    var isLive: Bool { live != nil }

    func resumeLiveIfNeeded() {
        guard !sleeping, !busy, !isLive, let session = LiveDashboard.resume(from: .standard) else { return }
        live = session
        begin()
    }

    func start(_ request: Request) {
        guard !sleeping, !busy, !isLive else { return }
        if case .live = request { live = LiveDashboard() }
        begin()
    }

    func stopLive() {
        guard isLive else { return }
        LiveDashboard.forget(in: .standard)
        live = nil
        finish("Live updates off. The last image may remain on screen.", kind: .idle)
    }

    func updateLive(_ dashboard: Dashboard, at now: Date, animated: Bool = false, clockOnly: Bool = false) {
        guard let live, !sleeping else { return }
        if busy {
            live.observeAgents(dashboard.agentCounts)
            return
        }
        if radio == nil {
            if live.canRetry(at: now) { begin() }
            return
        }
        guard peripheral?.state == .connected, writer != nil else {
            finish("Connection lost.")
            return
        }
        let frame = live.frame(dashboard, at: now, animated: animated, clockOnly: clockOnly)
        recheckLive(at: live.recheckAt)
        if let frame { upload(frame) }
    }

    private func upload(_ frame: LiveDashboard.Frame) {
        guard let image = live?.beginUpload(frame, sleeping: sleeping) else {
            finish("Could not encode display image.")
            return
        }
        Self.log.info("MiniToo upload: \(image.codec.rawValue, privacy: .public), \(image.blob.count, privacy: .public) bytes")
        busy = true
        status = DisplayStatus(.sending, sleeping ? "Sending landscape…" : "Sending dashboard…")
        frameStarted = ProcessInfo.processInfo.systemUptime
        packets = image.commands[...]
        send()
    }

    func prepareForSleep(background: Scenery, animated: Bool, completion: @escaping () -> Void) {
        guard !sleeping else { completion(); return }
        sleeping = true
        recheckLive(at: nil)
        guard isLive else { completion(); return }
        allowSleep = completion
        guard peripheral?.state == .connected, writer != nil, live?.target != nil,
              !busy || transfer.awaitingReply,
              let scene = background.ambient(animated: animated) else {
            finish("Live dashboard paused.", kind: .idle)
            return
        }
        sleepDeadline = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            self?.finish("Sleep transfer timed out.")
        }
        if busy {
            pendingScene = scene
        } else {
            upload(scene)
        }
    }

    func wake() {
        guard sleeping else { return }
        if allowSleep != nil { finish("Cancelled sleep transfer.", kind: .idle) }
        sleeping = false
        if isLive { begin() }
    }

    private func begin() {
        busy = true
        status = DisplayStatus(.connecting, "Checking Bluetooth…")
        radio = CBCentralManager(delegate: self, queue: .main)
        deadline(20, "Bluetooth unavailable. Check permission.")
    }

    private func schedule(_ seconds: TimeInterval, _ action: @escaping @MainActor () -> Void) {
        timeout?.cancel()
        timeout = Task {
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            action()
        }
    }

    private func deadline(_ seconds: TimeInterval, _ message: String) {
        schedule(seconds) { [weak self] in self?.finish(message) }
    }

    private func finish(_ message: String, kind: DisplayStatus.Kind = .error, transportFailure: Bool = false) {
        timeout?.cancel()
        timeout = nil
        recheckLive(at: nil)
        peripheral?.delegate = nil
        if let radio, radio.state == .poweredOn {
            if radio.isScanning { radio.stopScan() }
            if let peripheral { radio.cancelPeripheralConnection(peripheral) }
        }
        radio?.delegate = nil
        radio = nil
        peripheral = nil
        writer = nil
        devices.removeAll()
        packets.removeAll()
        transfer = PacketWindow()
        if let live, live.target != nil {
            live.disconnected(at: Date(), transportFailure: transportFailure)
            status = sleeping ? DisplayStatus(kind, message) : DisplayStatus(.warning, message + " Retrying in 15 seconds.")
        } else {
            live = nil
            status = DisplayStatus(kind, message)
        }
        busy = false
        pendingScene = nil
        sleepDeadline?.cancel()
        sleepDeadline = nil
        let completion = allowSleep
        allowSleep = nil
        if completion != nil { Self.log.info("Sleep: \(message, privacy: .public)") }
        completion?()
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central === radio, central.state != .unknown else { return }
        switch central.state {
        case .poweredOn:
            guard busy, peripheral == nil, !central.isScanning else { return }
        case .unauthorized:
            live = nil
            finish("Allow Deskbit in System Settings → Privacy & Security → Bluetooth.")
            return
        case .poweredOff: finish("Turn on Bluetooth on your Mac.", transportFailure: true); return
        default: finish("Bluetooth is unavailable. Try again.", transportFailure: true); return
        }
        if let target = live?.target,
           let device = central.retrievePeripherals(withIdentifiers: [target]).first {
            devices[target] = device
            connect()
            return
        }
        status = DisplayStatus(.connecting, "Looking for MiniToo-App (up to 20 seconds)…")
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        deadline(20, "No MiniToo-App found. Close the Divoom phone app and try again.")
        for device in central.retrieveConnectedPeripherals(withServices: [serviceID]) {
            consider(device, advertised: nil)
        }
    }

    nonisolated static func matchesDisplay(advertised: String?, cached: String?) -> Bool {
        let name = advertised?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return (name.isEmpty ? cached : name) == "Divoom MiniToo-App"
    }

    func centralManager(_ central: CBCentralManager, didDiscover candidate: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard central === radio, central.isScanning else { return }
        consider(candidate, advertised: advertisementData[CBAdvertisementDataLocalNameKey] as? String)
    }

    private func consider(_ candidate: CBPeripheral, advertised: String?) {
        guard live?.accepts(candidate.identifier) ?? true, devices[candidate.identifier] == nil,
              Self.matchesDisplay(advertised: advertised, cached: candidate.name) else { return }
        devices[candidate.identifier] = candidate
        guard devices.count == 1 else {
            finish("More than one MiniToo found. Keep only one in range.")
            return
        }
        status = DisplayStatus(.connecting, "MiniToo found. Checking for other displays…")
        schedule(6) { [weak self] in self?.connect() }
    }

    private func connect() {
        radio?.stopScan()
        guard devices.count == 1, let device = devices.values.first else {
            finish("Found \(devices.count) MiniToo devices. Need exactly one.")
            return
        }
        status = DisplayStatus(.connecting, "Connecting…")
        peripheral = device
        device.delegate = self
        deadline(15, "MiniToo connection timed out.")
        radio?.connect(device)
    }

    func centralManager(_ central: CBCentralManager, didConnect device: CBPeripheral) {
        guard central === radio else { return }
        device.discoverServices([serviceID])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect device: CBPeripheral, error: Error?) {
        if central === radio { finish("Could not connect to MiniToo.") }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral device: CBPeripheral, error: Error?) {
        if central === radio { finish("Disconnected. Check the MiniToo screen.", transportFailure: true) }
    }

    func peripheral(_ device: CBPeripheral, didDiscoverServices error: Error?) {
        guard device === peripheral else { return }
        guard error == nil, let service = device.services?.first(where: { $0.uuid == serviceID }) else { finish("Display service unavailable."); return }
        device.discoverCharacteristics([writeID, notifyID], for: service)
    }

    func peripheral(_ device: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard device === peripheral else { return }
        writer = service.characteristics?.first { $0.uuid == writeID && $0.properties.contains(.writeWithoutResponse) }
        guard error == nil, writer != nil, let notify = service.characteristics?.first(where: { $0.uuid == notifyID }) else {
            finish("Display channels unavailable.")
            return
        }
        if !isLive {
            finish("Found MiniToo display. No changes made.", kind: .success)
            return
        }
        device.setNotifyValue(true, for: notify)
    }

    func peripheral(_ device: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard device === peripheral else { return }
        guard error == nil, characteristic.isNotifying else { finish("No response channel.", transportFailure: true); return }
        guard let live, live.remember(device.identifier, in: .standard) else {
            finish("Different MiniToo detected.")
            return
        }
        liveReady(DisplayStatus(.connecting, "Connected. Preparing live dashboard…"))
    }

    private func liveReady(_ next: DisplayStatus) {
        timeout?.cancel()
        status = next
        busy = false
        recheckLive(at: .now)
    }

    private func recheckLive(at instant: ContinuousClock.Instant?) {
        guard liveRecheck?.at != instant else { return }
        liveRecheck?.task.cancel()
        liveRecheck = nil
        guard let instant else { return }
        let task = Task { [weak self] in
            do { try await Task.sleep(until: instant, clock: .continuous) } catch { return }
            guard let self, !Task.isCancelled else { return }
            self.liveRecheck = nil
            guard self.isLive, !self.busy, !self.sleeping else { return }
            self.onLiveReady?()
        }
        liveRecheck = (instant, task)
    }

    private func send() {
        guard !transfer.awaitingReply, !packets.isEmpty else { return }
        transfer.beginBatch(&packets, limit: liveBatchLimit)
        schedule(4) { [weak self] in
            guard let self else { return }
            if self.transfer.batchSize > 1 {
                self.liveBatchLimit = self.transfer.batchSize / 2
                Self.log.info("Missing acknowledgement. Retrying with up to \(self.liveBatchLimit) packets.")
            }
            self.finish("No acknowledgement. Check the display.", transportFailure: true)
        }
        writeNext()
    }

    private func writeNext() {
        guard let device = peripheral, let writer else { return }
        let limit = device.maximumWriteValueLength(for: .withoutResponse)
        while device.canSendWriteWithoutResponse, let part = transfer.take(limit) {
            device.writeValue(part, for: writer, type: .withoutResponse)
        }
    }

    func peripheralIsReady(toSendWriteWithoutResponse device: CBPeripheral) {
        if device === peripheral { writeNext() }
    }

    func peripheral(_ device: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard device === peripheral, characteristic.uuid == notifyID, error == nil,
              let bytes = characteristic.value, transfer.receive(bytes) else { return }
        if !packets.isEmpty {
            send()
            return
        }
        live?.acknowledged()
        if let scene = pendingScene {
            pendingScene = nil
            upload(scene)
        } else if allowSleep != nil {
            finish("Ambient landscape sent.", kind: .success)
        } else if isLive {
            let duration = ProcessInfo.processInfo.systemUptime - frameStarted
            Self.log.info("MiniToo acknowledged live dashboard in \(duration, privacy: .public) seconds")
            let time = Date().formatted(date: .omitted, time: .standard)
            liveReady(DisplayStatus(.delivered(seconds: duration), "Last sent \(time)"))
        }
    }
}
