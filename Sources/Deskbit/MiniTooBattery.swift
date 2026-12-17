import CoreBluetooth
import Foundation
import IOBluetooth

struct MiniTooBattery: Equatable, Sendable {
    let percent: Int
    let charging: Bool

    static func read() async -> Self? {
        await Task.detached(priority: .utility) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
            process.arguments = ["-g", "accps"]
            process.environment = ["LC_ALL": "C"]
            let report = CommandOutput.read(process, timeout: 2)
            return parse(String(decoding: report, as: UTF8.self), bluetooth: connectedLevels)
        }.value
    }

    private static func connectedLevels() -> [Int?] {
        guard CBManager.authorization == .allowedAlways,
              let devices = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else { return [] }
        return devices.filter {
            ($0.name == "Divoom MiniToo-Audio" || $0.name == "Divoom MiniToo-App") && $0.isConnected()
        }.map { device in
            // macOS can drop the pmset entry on reconnect. This Bluetooth getter is undocumented.
            let key = "batteryPercentSingle"
            guard device.responds(to: NSSelectorFromString(key)) else { return nil }
            return (device.value(forKey: key) as? NSNumber)?.intValue
        }
    }

    static func parse(_ report: String, bluetooth: () -> [Int?] = { [] }) -> Self? {
        // pmset identifies the speaker by name, not by the saved BLE display UUID.
        let row = #/\s*-Divoom MiniToo-(?:Audio|App)\s+\(id=-?\d+\)\s+(\d{1,3})%;\s+(.+?)\s+present:\s+true\s*/#
        let matches = report.split(whereSeparator: \.isNewline).compactMap { $0.wholeMatch(of: row) }
        if matches.isEmpty {
            let levels = bluetooth()
            guard levels.count == 1, let percent = levels[0], (1...100).contains(percent) else { return nil }
            return Self(percent: percent, charging: false)
        }
        guard matches.count == 1, let match = matches.first,
              let percent = Int(match.1), percent <= 100 else { return nil }
        return Self(percent: percent, charging: match.2 == "charging")
    }
}
