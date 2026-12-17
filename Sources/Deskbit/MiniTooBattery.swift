import Foundation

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
            return parse(String(decoding: report, as: UTF8.self))
        }.value
    }

    static func parse(_ report: String) -> Self? {
        // pmset identifies the speaker by name, not by the saved BLE display UUID.
        let row = #/\s*-Divoom MiniToo-(?:Audio|App)\s+\(id=-?\d+\)\s+(\d{1,3})%;\s+(.+?)\s+present:\s+true\s*/#
        let matches = report.split(whereSeparator: \.isNewline).compactMap { $0.wholeMatch(of: row) }
        guard matches.count == 1, let match = matches.first,
              let percent = Int(match.1), percent <= 100 else { return nil }
        return Self(percent: percent, charging: match.2 == "charging")
    }
}
