import Combine
import CoreBluetooth
import Foundation
import OSLog

// The central manager delivers both delegates on the main queue.
@MainActor
final class MiniToo: NSObject, ObservableObject, @preconcurrency CBCentralManagerDelegate, @preconcurrency CBPeripheralDelegate {
    @Published private(set) var status = "No display changes"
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
    private var packets: ArraySlice<[UInt8]> = []
    private var frameStarted: TimeInterval = 0
    var onLiveReady: (@MainActor () -> Void)?
    private var number = 0
    private var awaitingReply = false
    enum Request {
        case find
        case live
        case clock(Int)
        case dashboard(Data, returnTo: Int? = nil)

        var packets: [[UInt8]] {
            switch self {
            case .find, .live: return []
            case .clock(let id): return [Packets.clock(id)]
            case .dashboard(let jpeg, _): return Packets.image(jpeg)
            }
        }

        var returnClock: Int? {
            if case .dashboard(_, let id) = self { return id }
            return nil
        }
    }

    @Published private var live: LiveDashboard?
    var isLive: Bool { live != nil }
    private var request = Request.find
    @Published private(set) var testedClock: Int?
    private var wire = Data()
    private var reply = Data()

    func resumeLiveIfNeeded() {
        guard !busy, !isLive, let session = LiveDashboard.resume(from: .standard) else { return }
        live = session
        begin(.live)
    }

    func start(_ request: Request) {
        guard !busy, !isLive else { return }
        if let id = request.returnClock, testedClock != id { return }
        if case .clock(let id) = request {
            guard id > 0 else { return }
            testedClock = nil
        }
        if case .live = request { live = LiveDashboard() }
        begin(request)
    }

    func stopLive() {
        guard isLive else { return }
        LiveDashboard.forget(in: .standard)
        live = nil
        finish("Live updates off. The last image may remain on screen.")
    }

    func updateLive(_ dashboard: Dashboard, at now: Date) {
        guard let live, !busy else { return }
        if radio == nil {
            if live.canRetry(at: now) { begin(.live) }
            return
        }
        guard peripheral?.state == .connected, writer != nil else {
            finish("Connection lost.")
            return
        }
        guard let jpeg = live.frame(dashboard, at: now) else { return }
        busy = true
        frameStarted = ProcessInfo.processInfo.systemUptime
        packets = Packets.image(jpeg)[...]
        send()
    }

    private func begin(_ request: Request) {
        self.request = request
        packets = request.packets[...]
        busy = true
        awaitingReply = false
        status = "Checking Bluetooth…"
        number = 0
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

    private func finish(_ message: String) {
        timeout?.cancel()
        timeout = nil
        radio?.stopScan()
        peripheral?.delegate = nil
        if let peripheral { radio?.cancelPeripheralConnection(peripheral) }
        radio?.delegate = nil
        radio = nil
        peripheral = nil
        writer = nil
        devices.removeAll()
        request = .find
        packets.removeAll()
        wire.removeAll()
        reply.removeAll()
        if let live, live.target != nil {
            live.disconnected(at: Date())
            status = message + " Retrying in 15 seconds."
        } else {
            live = nil
            status = message
        }
        busy = false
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
        case .poweredOff: finish("Turn on Bluetooth on your Mac."); return
        default: finish("Bluetooth is unavailable. Try again."); return
        }
        if let target = live?.target,
           let device = central.retrievePeripherals(withIdentifiers: [target]).first {
            devices[target] = device
            connect()
            return
        }
        status = "Looking for MiniToo-App (up to 20 seconds)…"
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
        status = "MiniToo found. Checking for other displays…"
        schedule(6) { [weak self] in self?.connect() }
    }

    private func connect() {
        radio?.stopScan()
        guard devices.count == 1, let device = devices.values.first else {
            finish("Found \(devices.count) MiniToo devices. Need exactly one.")
            return
        }
        status = "Connecting…"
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
        if central === radio { finish("Disconnected. Check the MiniToo screen.") }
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
        if case .find = request {
            finish("Found MiniToo display. No changes made.")
            return
        }
        device.setNotifyValue(true, for: notify)
    }

    func peripheral(_ device: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard device === peripheral else { return }
        guard error == nil, characteristic.isNotifying else { finish("No response channel."); return }
        if let live {
            guard live.remember(device.identifier, in: .standard) else {
                finish("Different MiniToo detected.")
                return
            }
            liveReady("Connected. Preparing live dashboard…")
        } else {
            send()
        }
    }

    private func liveReady(_ message: String) {
        timeout?.cancel()
        status = message
        busy = false
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isLive, !self.busy else { return }
            self.onLiveReady?()
        }
    }

    private func send() {
        guard !awaitingReply, !packets.isEmpty else { return }
        number += 1
        awaitingReply = true
        if case .clock = request { status = "Requesting native clock…" }
        else if status != "Sending dashboard…" { status = "Sending dashboard…" }
        reply.removeAll()
        wire = Packets.envelope(packets.removeFirst(), number: number)
        deadline(4, "No acknowledgement. Check the display.")
        writeNext()
    }

    private func writeNext() {
        guard let device = peripheral, let writer, !wire.isEmpty, device.canSendWriteWithoutResponse else { return }
        let part = wire.prefix(device.maximumWriteValueLength(for: .withoutResponse))
        device.writeValue(part, for: writer, type: .withoutResponse)
        wire.removeFirst(part.count)
        if !wire.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { [weak self] in self?.writeNext() }
        }
    }

    func peripheralIsReady(toSendWriteWithoutResponse device: CBPeripheral) {
        if device === peripheral { writeNext() }
    }

    func peripheral(_ device: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard device === peripheral, characteristic.uuid == notifyID, awaitingReply,
              let bytes = characteristic.value, error == nil, wire.isEmpty else { return }
        reply.append(bytes)
        guard reply.range(of: Packets.ack(number)) != nil else {
            reply = Data(reply.suffix(6))
            return
        }
        awaitingReply = false
        reply.removeAll()
        if !packets.isEmpty {
            schedule(0.02) { [weak self] in self?.send() }
        } else if isLive {
            let duration = ProcessInfo.processInfo.systemUptime - frameStarted
            Self.log.info("MiniToo acknowledged live dashboard in \(duration, privacy: .public) seconds")
            let time = Date().formatted(date: .omitted, time: .standard)
            liveReady("Live · \(time) · " + String(format: "%.1f s to send", duration))
        } else if let clock = request.returnClock {
            request = .clock(clock)
            status = "Clock request in 10 seconds…"
            schedule(10) { [weak self] in
                self?.packets = [Packets.clock(clock)]
                self?.send()
            }
        } else {
            if case .clock(let id) = request {
                testedClock = id
                finish("Request received. Check the native clock.")
            } else {
                finish("Snapshot sent.")
            }
        }
    }
}
