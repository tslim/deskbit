import Foundation

struct Provider: Codable, Equatable, Sendable {
    let id: String
    let percent: Int
    let reset: Date?

    func resetCountdown(at now: Date) -> String? {
        guard let reset, reset > now else { return nil }
        // Use the displayed minutes so both animation frames match the live clock.
        let minutes = Int(floor(reset.timeIntervalSince1970 / 60) - floor(now.timeIntervalSince1970 / 60))
        let hours = minutes / 60
        if hours >= 24 { return "\(hours / 24)d \(hours % 24)h" }
        if hours > 0 { return "\(hours)h \(minutes % 60)m" }
        return minutes > 0 ? "\(minutes)m" : "<1m"
    }
}

struct Meeting: Equatable {
    let start: Date
    let title: String
}

struct MeetingSlot: Equatable {
    let start: Date
    let titles: [String]

    init?(_ meetings: [Meeting], after now: Date) {
        guard let next = meetings.lazy.map(\.start).filter({ $0 > now }).min(),
              Calendar.current.isDate(next, inSameDayAs: now) else { return nil }
        start = next
        titles = meetings.filter { $0.start == next }.map { meeting in
            let title = meeting.title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return title.isEmpty ? "Meeting" : title
        }
    }

    var startTime: String {
        let calendar = Calendar(identifier: .gregorian)
        return String(format: "%02d:%02d", calendar.component(.hour, from: start), calendar.component(.minute, from: start))
    }

    var label: String { titles.count == 1 ? titles[0] : "\(titles.count) events" }
}

enum Readings {
    static func date(_ value: String?) -> Date? {
        guard let value else { return nil }
        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: value) { return date }
        iso.formatOptions.insert(.withFractionalSeconds)
        return iso.date(from: value)
    }

    private struct Window: Decodable {
        let windowMinutes: Int?
        let usedPercent: Double?
        let resetsAt: String?
    }

    private struct Usage: Decodable {
        let primary, secondary: Window?
        let updatedAt, dataConfidence: String?
    }

    private struct Record: Decodable {
        let provider: String
        let usage: Usage?
    }

    private static func records(_ data: Data) -> [Record] {
        guard let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return rows.compactMap { row in
            guard row["error"] == nil || row["error"] is NSNull,
                  let json = try? JSONSerialization.data(withJSONObject: row) else { return nil }
            return try? JSONDecoder().decode(Record.self, from: json)
        }
    }

    static func providers(usage: Data, now: Date) -> [Provider] {
        let rows = records(usage)
        return ["codex", "claude"].compactMap { id in
            guard let value = rows.first(where: { $0.provider == id })?.usage,
                  value.dataConfidence == nil || value.dataConfidence == "exact",
                  let timestamp = date(value.updatedAt),
                  (-60...900).contains(now.timeIntervalSince(timestamp)),
                  let week = [value.primary, value.secondary].compactMap({ $0 }).first(where: { $0.windowMinutes == 10080 }),
                  let percent = week.usedPercent, (0...100).contains(percent) else { return nil }
            let reset = date(week.resetsAt)
            if let reset, reset <= now { return nil }
            return Provider(id: id, percent: Int(percent.rounded()), reset: reset)
        }
    }

    private struct Events: Decodable {
        struct Event: Decodable {
            struct Start: Decodable { let dateTime: String? }
            struct Guest: Decodable {
                let isMe: Bool?
                let responseStatus: String?
                enum CodingKeys: String, CodingKey { case isMe = "self", responseStatus }
            }
            let status, summary, eventType: String?
            let start: Start?
            let attendees: [Guest]?
        }
        let events: [Event]
    }

    static func meetings(_ data: Data, now: Date) -> [Meeting]? {
        guard let list = try? JSONDecoder().decode(Events.self, from: data) else { return nil }
        return list.events.compactMap { event -> Meeting? in
            guard event.status != "cancelled", event.eventType == nil || event.eventType == "default",
                  event.attendees?.contains(where: { $0.isMe == true && $0.responseStatus == "declined" }) != true,
                  let start = date(event.start?.dateTime), start > now else { return nil }
            return Meeting(start: start, title: event.summary ?? "Meeting")
        }.sorted { $0.start < $1.start }
    }
}
