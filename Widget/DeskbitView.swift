import SwiftUI
import WidgetKit

struct DeskbitView: View {
    let date: Date
    let content: WidgetSnapshot.Content

    static let navy = Color(red: 24/255, green: 25/255, blue: 52/255)
    private let cream = Color(red: 1, green: 0.95, blue: 0.82)
    private let peach = Color(red: 1, green: 0.75, blue: 0.51)

    var body: some View {
        GeometryReader { size in
            let dashboard = !content.isEmpty
            HStack(spacing: 0) {
                landscape.frame(width: dashboard ? size.size.width * 0.43 : size.size.width)
                if dashboard {
                    rows.frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Self.navy)
                }
            }
        }
        .foregroundStyle(cream)
        .monospacedDigit()
    }

    private func art(_ name: String) -> Image {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Art"),
              let image = NSImage(contentsOf: url) else { return Image(systemName: "mountain.2") }
        return Image(nsImage: image).interpolation(.none).resizable()
    }

    private var landscape: some View {
        ZStack(alignment: .leading) {
            Color.clear.overlay {
                art(Kinabalu.at(date).rawValue).scaledToFill()
            }.clipped()
            LinearGradient(colors: [Self.navy.opacity(0.54), .clear, .clear, Self.navy.opacity(0.82)],
                           startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 0) {
                if #available(macOS 15, *) {
                    Text(.currentDate, format: Date.VerbatimFormatStyle(
                        format: "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
                        timeZone: .autoupdatingCurrent, calendar: .autoupdatingCurrent))
                } else {
                    Text(time(date))
                }
                Spacer()
                Text(date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()).uppercased())
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
            }
            .lineLimit(1).minimumScaleFactor(0.65)
            .font(.system(size: 35, weight: .heavy, design: .monospaced))
            .shadow(color: Self.navy, radius: 0, x: 1, y: 2)
            .padding(13)
        }
    }

    private func time(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 10) {
            if content.working + content.waiting + content.failed > 0 {
                HStack(spacing: 9) {
                    sessions(content.working, "running", "working")
                    sessions(content.waiting, "waiting", "waiting")
                    sessions(content.failed, "failed", "failed")
                }
            }
            ForEach(content.providers, id: \.id) { provider in
                quota(provider)
            }
            if let meeting = content.meeting {
                HStack(spacing: 5) {
                    Text(meeting.title).foregroundStyle(peach).privacySensitive()
                    Spacer(minLength: 0)
                    Text(time(meeting.start)).fixedSize()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .font(.system(size: 12, weight: .semibold))
        .lineLimit(1)
        .padding(.horizontal, 13)
    }

    @ViewBuilder private func sessions(_ count: Int, _ icon: String, _ label: String) -> some View {
        if count > 0 {
            HStack(spacing: 4) {
                art("agent-" + icon).frame(width: 15, height: 15)
                if [content.working, content.waiting, content.failed].filter({ $0 > 0 }).count == 1 {
                    Text("\(count) \(label)")
                } else {
                    Text("\(count)")
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(count) \(label)")
        }
    }

    private func quota(_ provider: Provider) -> some View {
        let codex = provider.id == "codex"
        let tint = codex ? Color(red: 0.5, green: 0.79, blue: 1) : Color(red: 1, green: 0.61, blue: 0.42)
        return VStack(spacing: 4) {
            HStack(spacing: 5) {
                art(provider.id).frame(width: 15, height: 15)
                Text(codex ? "Codex" : "Claude")
                Spacer(minLength: 0)
                if let countdown = provider.resetCountdown(at: date) {
                    Text(countdown).font(.system(size: 11)).foregroundStyle(cream.opacity(0.85))
                }
                Text("\(provider.percent)%").foregroundStyle(tint)
            }.minimumScaleFactor(0.8)
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Color.white.opacity(0.17)
                    tint.frame(width: geometry.size.width * CGFloat(provider.percent) / 100)
                }
                .mask {
                    HStack(spacing: 2) {
                        ForEach(0..<8, id: \.self) { _ in Rectangle() }
                    }
                }
            }.frame(height: 6).accessibilityHidden(true)
        }
    }
}
