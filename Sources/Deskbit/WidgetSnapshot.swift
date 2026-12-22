import Foundation

struct WidgetSnapshot: Codable, Equatable, Sendable {
    static let kind = "DeskbitDashboard"
    static let lifetime: TimeInterval = 15 * 60

    struct Content: Codable, Equatable, Sendable {
        var providers: [Provider] = []
        var working = 0
        var waiting = 0
        var failed = 0
        var meeting: Appointment?
        var background: Kinabalu?

        var isEmpty: Bool {
            providers.isEmpty && working + waiting + failed == 0 && meeting == nil
        }
    }

    struct Appointment: Codable, Equatable, Sendable {
        let title: String
        let start: Date
    }

    let date: Date
    let content: Content

    func visible(at time: Date, clockOnly: Bool = false) -> Content {
        guard !clockOnly, time >= date.addingTimeInterval(-60), time < date.addingTimeInterval(Self.lifetime) else {
            return Content(background: content.background)
        }
        var visible = content
        visible.providers.removeAll { $0.reset.map { $0 <= time } ?? false }
        if let start = visible.meeting?.start, start <= time || !Calendar.current.isDate(start, inSameDayAs: time) {
            visible.meeting = nil
        }
        return visible
    }

    // The extension's normal home directory is its sandbox, not the user's home.
    static var file: URL? {
        guard let home = getpwuid(getuid())?.pointee.pw_dir else { return nil }
        return URL(fileURLWithPath: String(cString: home), isDirectory: true)
            .appendingPathComponent("Library/Application Support/Deskbit/Widget/snapshot.json")
    }

    static func read(from file: URL) -> Self? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }
}
