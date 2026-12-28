import Foundation

struct WidgetSnapshot: Codable, Equatable, Sendable {
    static let kind = "DeskbitDashboard"
    static let lifetime: TimeInterval = 15 * 60

    struct Content: Codable, Equatable, Sendable {
        var providers: [Provider] = []
        var working = 0
        var waiting = 0
        var blocked = 0
        var failed = 0
        var meeting: MeetingSlot?
        var background: Kinabalu?
        var landscape: Landscape?

        var isEmpty: Bool {
            providers.isEmpty && working == 0 && waiting == 0 && blocked == 0 && failed == 0 && meeting == nil
        }
    }

    let date: Date
    let content: Content

    func visible(at time: Date, clockOnly: Bool = false) -> Content {
        guard !clockOnly, time >= date.addingTimeInterval(-60), time < date.addingTimeInterval(Self.lifetime) else {
            return Content(background: content.background, landscape: content.landscape)
        }
        var visible = content
        visible.providers.removeAll { $0.reset.map { $0 <= time } ?? false }
        if visible.meeting?.timeLabel(at: time) == nil { visible.meeting = nil }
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

extension WidgetSnapshot.Content {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        providers = try values.decode([Provider].self, forKey: .providers)
        working = try values.decode(Int.self, forKey: .working)
        waiting = try values.decode(Int.self, forKey: .waiting)
        blocked = try values.decodeIfPresent(Int.self, forKey: .blocked) ?? 0
        failed = try values.decode(Int.self, forKey: .failed)
        meeting = try values.decodeIfPresent(MeetingSlot.self, forKey: .meeting)
        background = try values.decodeIfPresent(Kinabalu.self, forKey: .background)
        landscape = try values.decodeIfPresent(Landscape.self, forKey: .landscape)
    }
}
