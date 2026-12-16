import Foundation

struct Provider: Equatable {
    let id: String
    let percent: Int
    let cost: Double?
    let reset: Date?
}

struct Meeting: Equatable {
    let start: Date
    let title: String
}

struct MeetingSlot: Equatable {
    let start: Date
    let titles: [String]

    init?(_ meetings: [Meeting], after now: Date) {
        guard let next = meetings.lazy.map(\.start).filter({ $0 > now }).min() else { return nil }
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

    static func day(_ now: Date) -> String {
        let calendar = Calendar(identifier: .gregorian)
        return String(format: "%04d-%02d-%02d", calendar.component(.year, from: now),
                      calendar.component(.month, from: now), calendar.component(.day, from: now))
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

    private struct Daily: Decodable {
        let date: String
        let totalCost: Double?
    }

    private struct Record: Decodable {
        let provider: String
        let usage: Usage?
        let daily: [Daily]?
    }

    private static func records(_ data: Data) -> [Record] {
        guard let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return rows.compactMap { row in
            guard row["error"] == nil || row["error"] is NSNull,
                  let json = try? JSONSerialization.data(withJSONObject: row) else { return nil }
            return try? JSONDecoder().decode(Record.self, from: json)
        }
    }

    static func providers(usage: Data, costs: Data, now: Date) -> [Provider] {
        let rows = records(usage)
        let local = records(costs)
        let today = day(now)
        return ["codex", "claude"].compactMap { id in
            guard let value = rows.first(where: { $0.provider == id })?.usage,
                  value.dataConfidence == nil || value.dataConfidence == "exact",
                  let timestamp = date(value.updatedAt),
                  (-60...900).contains(now.timeIntervalSince(timestamp)),
                  let week = [value.primary, value.secondary].compactMap({ $0 }).first(where: { $0.windowMinutes == 10080 }),
                  let percent = week.usedPercent, (0...100).contains(percent) else { return nil }
            let reset = date(week.resetsAt)
            if let reset, reset <= now { return nil }
            let dollars = local.first(where: { $0.provider == id })?.daily?.first(where: { $0.date == today })?.totalCost
            return Provider(id: id, percent: Int(percent.rounded()),
                            cost: dollars.flatMap { $0 >= 0 ? $0 : nil }, reset: reset)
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
