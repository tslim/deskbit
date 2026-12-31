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
    var end: Date?
}

struct MeetingSlot: Codable, Equatable, Sendable {
    let title: String
    let start: Date
    var end: Date?

    var startTime: String {
        let calendar = Calendar(identifier: .gregorian)
        return String(format: "%02d:%02d", calendar.component(.hour, from: start), calendar.component(.minute, from: start))
    }

    func timeLabel(at now: Date) -> String? {
        if start > now {
            guard Calendar.current.isDate(start, inSameDayAs: now) else { return nil }
            let seconds = start.timeIntervalSince(now)
            return seconds > 15 * 60 ? startTime : "in \(Int(ceil(seconds / 60)))m"
        }
        guard let end, end > now else { return nil }
        let minutes = Int(ceil(end.timeIntervalSince(now) / 60))
        if minutes < 60 { return "\(minutes)m left" }
        let remainder = minutes % 60
        return remainder == 0 ? "\(minutes / 60)h left" : "\(minutes / 60)h \(remainder)m left"
    }
}

extension MeetingSlot {
    init?(_ meetings: [Meeting], at now: Date) {
        var group = meetings.filter { $0.start <= now && ($0.end ?? $0.start) > now }
        if group.isEmpty {
            guard let next = meetings.lazy.map(\.start).filter({ $0 > now }).min(),
                  Calendar.current.isDate(next, inSameDayAs: now) else { return nil }
            group = meetings.filter { $0.start == next }
        }
        guard let first = group.min(by: { $0.start < $1.start }) else { return nil }
        if group.count > 1 {
            title = "\(group.count) events"
        } else {
            let name = first.title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            title = name.isEmpty ? "Meeting" : name
        }
        start = first.start
        end = group.compactMap(\.end).min()
    }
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
        providers(rows: records(usage), now: now)
    }

    static func providers(usages: [Data], now: Date) -> [Provider] {
        providers(rows: usages.flatMap(records), now: now)
    }

    private static func providers(rows: [Record], now: Date) -> [Provider] {
        ["codex", "claude", "cursor"].compactMap { id in
            guard let value = rows.first(where: { $0.provider == id })?.usage,
                  value.dataConfidence == nil || value.dataConfidence == "exact",
                  let timestamp = date(value.updatedAt),
                  (-60...900).contains(now.timeIntervalSince(timestamp))
            else { return nil }
            // Codex and Claude report a weekly window; Cursor reports its monthly
            // billing-cycle window (variable minutes) as the primary window.
            let window: Window?
            if id == "cursor" {
                window = value.primary ?? value.secondary
                guard let window, window.windowMinutes != nil || window.resetsAt != nil else { return nil }
            } else {
                window = [value.primary, value.secondary].compactMap({ $0 }).first(where: { $0.windowMinutes == 10080 })
            }
            guard let window, let percent = window.usedPercent, (0...100).contains(percent) else { return nil }
            let reset = date(window.resetsAt)
            if let reset, reset <= now { return nil }
            return Provider(id: id, percent: Int(percent.rounded()), reset: reset)
        }
    }

    // Keep a provider through a failed CodexBar refresh until the last good
    // reading would have expired. A closed CodexBar window should not blank Cursor.
    static func merging(previous: [Provider], next: [Provider], seen: [String: Date],
                        now: Date) -> (providers: [Provider], seen: [String: Date]) {
        var seen = seen
        for provider in next { seen[provider.id] = now }
        let held = previous.filter { provider in
            guard !next.contains(where: { $0.id == provider.id }),
                  let at = seen[provider.id], now.timeIntervalSince(at) < 900
            else { return false }
            return provider.reset.map { $0 > now } ?? true
        }
        let combined = next + held
        let providers = ["codex", "claude", "cursor"].compactMap { id in combined.first { $0.id == id } }
        seen = seen.filter { now.timeIntervalSince($0.value) < 900 }
        return (providers, seen)
    }

    private struct Events: Decodable {
        struct Event: Decodable {
            struct EventTime: Decodable { let dateTime: String? }
            struct Guest: Decodable {
                let isMe: Bool?
                let responseStatus: String?
                enum CodingKeys: String, CodingKey { case isMe = "self", responseStatus }
            }
            let status, summary, eventType: String?
            let start, end: EventTime?
            let endTimeUnspecified: Bool?
            let attendees: [Guest]?
        }
        let events: [Event]
    }

    static func meetings(_ data: Data, now: Date) -> [Meeting]? {
        guard let list = try? JSONDecoder().decode(Events.self, from: data) else { return nil }
        return list.events.compactMap { event -> Meeting? in
            guard event.status != "cancelled", event.eventType == nil || event.eventType == "default",
                  event.attendees?.contains(where: { $0.isMe == true && $0.responseStatus == "declined" }) != true,
                  let start = date(event.start?.dateTime) else { return nil }
            let end = event.endTimeUnspecified == true ? nil : date(event.end?.dateTime)
            guard (end ?? start) > now else { return nil }
            return Meeting(start: start, title: event.summary ?? "Meeting", end: end)
        }.sorted { $0.start < $1.start }
    }
}
