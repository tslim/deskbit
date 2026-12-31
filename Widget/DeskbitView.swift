import SwiftUI
import WidgetKit

struct DeskbitView: View {
    @Environment(\.widgetFamily) private var familyEnvironment
    var familyOverride: WidgetFamily? = nil
    private var family: WidgetFamily { familyOverride ?? familyEnvironment }
    private var large: Bool { family == .systemLarge }
    let date: Date
    let content: WidgetSnapshot.Content

    static let navy = Color(red: 24/255, green: 25/255, blue: 52/255)
    private let cream = Color(red: 1, green: 0.95, blue: 0.82)
    private let peach = Color(red: 1, green: 0.75, blue: 0.51)
    private let scrim = Color(red: 24/255, green: 25/255, blue: 52/255).opacity(0.62)

    var body: some View {
        GeometryReader { size in
            ZStack(alignment: large ? .bottom : .trailing) {
                landscape(wide: large || (family == .systemMedium && content.isEmpty),
                          clockFraction: family == .systemMedium && !content.isEmpty ? 0.43 : 1)
                if family != .systemSmall && !content.isEmpty {
                    if large {
                        rows.fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 14).padding(.bottom, 20)
                            .frame(maxWidth: .infinity)
                            .background(alignment: .top) { scrimBand(vertical: true) }
                    } else {
                        rows.frame(width: size.size.width * 0.57)
                            .frame(maxHeight: .infinity)
                            .background { scrimBand(vertical: false) }
                    }
                }
            }
        }
        .foregroundStyle(cream)
        .monospacedDigit()
    }

    private func scrimBand(vertical: Bool) -> some View {
        ZStack(alignment: vertical ? .top : .leading) {
            scrim
            LinearGradient(stops: [
                .init(color: Self.navy.opacity(0), location: 0),
                .init(color: scrim, location: 1)
            ], startPoint: vertical ? .top : .leading, endPoint: vertical ? .bottom : .trailing)
            .frame(width: vertical ? nil : 18, height: vertical ? 18 : nil)
        }
    }

    private func art(_ name: String) -> Image {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Art"),
              let image = NSImage(contentsOf: url) else { return Image(systemName: "mountain.2") }
        return Image(nsImage: image).interpolation(.none).resizable()
    }

    @ViewBuilder private var clock: some View {
        if #available(macOS 15, *) {
            Text(.currentDate, format: Date.VerbatimFormatStyle(
                format: "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
                timeZone: .autoupdatingCurrent, calendar: .autoupdatingCurrent))
        } else {
            Text(time(date))
        }
    }

    private var dateLabel: Text {
        let style = Date.FormatStyle().month(.abbreviated).day(.twoDigits)
            .locale(Locale(identifier: "en_US_POSIX"))
        return Text(verbatim: date.formatted(style).uppercased())
    }

    private func landscape(wide: Bool, clockFraction: CGFloat) -> some View {
        let scene = Scenery(landscape: content.landscape ?? .kundasang, phase: content.background ?? .at(date))
        return Color.clear
            .overlay(alignment: .top) {
                art(scene.assetName).scaledToFill()
            }
            .clipped()
            .overlay {
                LinearGradient(stops: [
                    .init(color: Self.navy.opacity(0.28), location: 0),
                    .init(color: .clear, location: 0.45),
                    .init(color: .clear, location: 1)
                ], startPoint: .top, endPoint: .bottom)
            }
            .overlay {
                GeometryReader { geometry in
                    let size = wide ? min(60, floor(geometry.size.width / 28) * 5) : 30
                    let dateSize: CGFloat = wide ? 20 : 12.5
                    HStack(alignment: .top, spacing: 4) {
                        clock.font(.custom("DeskbitPixel", fixedSize: size))
                        Spacer(minLength: 0)
                        dateLabel.font(.custom("DeskbitPixel", fixedSize: dateSize))
                            .padding(.top, (size - dateSize) / 10)
                    }
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .shadow(color: Self.navy, radius: 0, x: 1, y: 2)
                    .padding(.horizontal, wide ? 16 : 11)
                    .padding(.top, 10)
                    .frame(width: geometry.size.width * clockFraction, alignment: .leading)
                }
            }
    }

    private func time(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    private var iconSize: CGFloat { large ? 30 : 16 }
    private var rowSpacing: CGFloat { large ? 12 : 10 }

    private func sessionGap(_ phases: Int) -> CGFloat {
        if large && phases < 3 { return 8 }
        if !large && phases == 4 { return 2 }
        return 4
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: rowSpacing) {
            let phases = [content.working, content.waiting, content.blocked, content.failed].filter { $0 > 0 }.count
            if phases > 0 {
                HStack(spacing: 2 * sessionGap(phases)) {
                    sessions(content.working, "running", "working", phases)
                    sessions(content.waiting, "waiting", "waiting", phases)
                    sessions(content.blocked, "blocked", "blocked", phases)
                    sessions(content.failed, "failed", "failed", phases)
                }
                .font(.system(size: large ? (phases == 3 ? 14 : 20) : 12, weight: .bold))
                .minimumScaleFactor(phases == 4 ? 0.6 : 0.75)
            }
            if !content.providers.isEmpty {
                Grid(alignment: .trailing, horizontalSpacing: large ? 10 : 5, verticalSpacing: rowSpacing) {
                    ForEach(content.providers, id: \.id) { provider in
                        quota(provider)
                    }
                }
            }
            if let meeting = content.meeting, let label = meeting.timeLabel(at: date) {
                HStack(spacing: 5) {
                    Text(meeting.title).foregroundStyle(peach).privacySensitive()
                    Spacer(minLength: 0)
                    Text(label).fixedSize()
                        .foregroundStyle(meeting.start <= date ? Color(red: 119/255, green: 235/255, blue: 197/255) : cream)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .font(.system(size: large ? 22 : 12, weight: .bold))
        .lineLimit(1)
        .shadow(color: Self.navy, radius: 0, x: 1, y: 1)
        .padding(.horizontal, large ? 17 : 12)
    }

    @ViewBuilder private func sessions(_ count: Int, _ icon: String, _ label: String, _ phases: Int) -> some View {
        if count > 0 {
            let size = phases == 3 ? min(iconSize, 22) : iconSize
            HStack(spacing: sessionGap(phases)) {
                art("agent-" + icon).frame(width: size, height: size)
                if phases <= (large ? 3 : 2) {
                    Text("\(count) \(label)")
                } else {
                    Text("\(count)")
                }
            }
            .frame(maxWidth: phases == 4 ? .infinity : nil, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(count) \(label)")
        }
    }

    private func quota(_ provider: Provider) -> some View {
        let tint = provider.id == "codex" ? Color(red: 0.5, green: 0.79, blue: 1)
            : provider.id == "cursor" ? Color(red: 0.91, green: 0.91, blue: 0.91)
            : Color(red: 1, green: 0.61, blue: 0.42)
        return GridRow {
            art(provider.id).frame(width: iconSize, height: iconSize)
                .accessibilityLabel(provider.id.capitalized)
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Color.white.opacity(0.17)
                    tint.frame(width: geometry.size.width * CGFloat(provider.percent) / 100)
                }
                .mask {
                    HStack(spacing: large ? 2 : 1) {
                        ForEach(0..<8, id: \.self) { _ in Rectangle() }
                    }
                }
            }.frame(height: large ? 14 : 7).accessibilityHidden(true)
            Text("\(provider.percent)%").foregroundStyle(tint).fixedSize()
            if let countdown = provider.resetCountdown(at: date) {
                Text(countdown).font(.system(size: large ? 20 : 11, weight: .bold))
                    .fixedSize()
                    .accessibilityLabel("Resets in \(countdown)")
            }
        }
    }
}
