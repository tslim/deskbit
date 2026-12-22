import SwiftUI
import WidgetKit

struct DeskbitEntry: TimelineEntry {
    let date: Date
    let content: WidgetSnapshot.Content

    static func sample(at date: Date) -> Self {
        Self(date: date, content: .init(providers: [
            Provider(id: "codex", percent: 39, reset: date.addingTimeInterval(280800)),
            Provider(id: "claude", percent: 72, reset: date.addingTimeInterval(45000))
        ], working: 2, waiting: 1,
        meeting: .init(title: "Design review", start: date.addingTimeInterval(3600))))
    }
}

struct DeskbitTimeline: TimelineProvider {
    func placeholder(in context: Context) -> DeskbitEntry {
        context.family == .systemSmall ? DeskbitEntry(date: Date(), content: .init()) : .sample(at: Date())
    }

    private func load() -> WidgetSnapshot? {
        WidgetSnapshot.file.flatMap { WidgetSnapshot.read(from: $0) }
    }

    func getSnapshot(in context: Context, completion: @escaping (DeskbitEntry) -> Void) {
        let now = Date()
        if context.isPreview {
            completion(placeholder(in: context))
        } else {
            let content = load()?.visible(at: now, clockOnly: context.family == .systemSmall)
            completion(DeskbitEntry(date: now, content: content ?? .init()))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DeskbitEntry>) -> Void) {
        let now = Date()
        let snapshot = load()
        let clockOnly = context.family == .systemSmall
        let minute = floor(now.timeIntervalSince1970 / 60) * 60
        var entries = [DeskbitEntry(date: now, content: snapshot?.visible(at: now, clockOnly: clockOnly) ?? .init())]
        for offset in 1...60 {
            let date = Date(timeIntervalSince1970: minute + Double(offset * 60))
            let content = snapshot?.visible(at: date, clockOnly: clockOnly) ?? .init()
            // On macOS 15 and later the system advances the clock without new entries.
            if #available(macOS 15, *), let last = entries.last, last.content == content,
               content.meeting?.timeLabel(at: last.date) == content.meeting?.timeLabel(at: date),
               content.providers.isEmpty, content.background != nil || Kinabalu.at(last.date) == Kinabalu.at(date),
               Calendar.current.isDate(last.date, inSameDayAs: date) { continue }
            entries.append(DeskbitEntry(date: date, content: content))
        }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(1800))))
    }
}

@main
struct DeskbitWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.kind, provider: DeskbitTimeline()) { entry in
            DeskbitView(date: entry.date, content: entry.content)
                .containerBackground(for: .widget) { DeskbitView.navy }
        }
        .configurationDisplayName("Deskbit")
        .description("Kundasang or Tanjung Aru, weekly AI usage, coding sessions and today’s meetings.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}
