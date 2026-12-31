import AppKit

struct Dashboard {
    var providers: [Provider] = []
    var agents: [Agent] = []
    var meeting: MeetingSlot?
    var background: Kinabalu?
    var landscape: Landscape = .kundasang

    func scene(at time: Date) -> Scenery {
        Scenery(landscape: landscape, phase: background ?? .at(time))
    }

    func activeProviders(at time: Date) -> [Provider] {
        providers.filter { provider in provider.reset.map { $0 > time } ?? true }
    }

    var attention: Int { agents.filter { $0.phase != .running }.count }
    var agentCounts: [Phase: Int] {
        agents.reduce(into: [:]) { $0[$1.phase, default: 0] += 1 }
    }

    @MainActor
    static func canvas() -> NSBitmapImageRep? {
        NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 160, pixelsHigh: 128,
                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                         isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
    }

    @MainActor
    func render(previewTime: Date = Date(), alternate: Bool = false) -> NSBitmapImageRep {
        let canvas = Self.canvas()!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: canvas)
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current?.imageInterpolation = .none

        func color(_ hex: Int) -> NSColor {
            NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                    blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        func rect(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ ink: Int) {
            color(ink).setFill()
            NSRect(x: x, y: 128-y-h, width: w, height: h).fill()
        }
        func image(_ name: String, _ x: Int, _ y: Int, _ w: Int, _ h: Int) {
            guard let url = Bundle.module.url(forResource: name, withExtension: "png", subdirectory: "Art"),
                  let picture = NSImage(contentsOf: url) else { return }
            picture.draw(in: NSRect(x: x, y: 128-y-h, width: w, height: h))
        }
        func text(_ s: String, _ x: Int, _ y: Int, _ size: CGFloat, _ ink: Int, right: Bool = false) {
            let font = NSFont.systemFont(ofSize: size, weight: .bold)
            let t = NSString(string: s)
            let bounds = t.size(withAttributes: [.font: font])
            let origin = NSPoint(x: CGFloat(x) - (right ? ceil(bounds.width) : 0),
                                 y: CGFloat(128-y) - round(bounds.height / 2))
            t.draw(at: NSPoint(x: origin.x + 1, y: origin.y - 1),
                   withAttributes: [.font: font, .foregroundColor: color(0x241c39)])
            t.draw(at: origin, withAttributes: [.font: font, .foregroundColor: color(ink)])
        }

        let ground = 0x181934, cream = 0xfff2d1, peach = 0xffbf81
        rect(0, 0, 160, 128, ground)
        let sky = scene(at: previewTime)
        let visible = activeProviders(at: previewTime).prefix(3)
        let meetingTime = meeting?.timeLabel(at: previewTime)
        let rows = visible.count + (agents.isEmpty ? 0 : 1) + (meetingTime == nil ? 0 : 1)
        _ = sky.draw(alternate: alternate)
        if rows > 0 {
            let band = visible.count * 20 + (agents.isEmpty ? 0 : 20) + (meetingTime == nil ? 0 : 21)
            // Keep the landscape visible under the data with a translucent scrim.
            for i in 0..<5 {
                NSColor(srgbRed: 24/255, green: 25/255, blue: 52/255, alpha: CGFloat(i + 1) / 5 * 0.62).setFill()
                NSRect(x: 0, y: CGFloat(band + 4 - i), width: 160, height: 1).fill()
            }
            NSColor(srgbRed: 24/255, green: 25/255, blue: 52/255, alpha: 0.62).setFill()
            NSRect(x: 0, y: 0, width: 160, height: CGFloat(band)).fill()
        }

        let calendar = Calendar(identifier: .gregorian)
        let hour = calendar.component(.hour, from: previewTime)
        let minute = calendar.component(.minute, from: previewTime)
        let digits = [
            [14,17,17,17,17,17,14], [4,12,4,4,4,4,14], [14,17,1,2,4,8,31],
            [30,1,1,14,1,1,30], [2,6,10,18,31,2,2], [31,16,16,30,1,1,30],
            [14,16,16,30,17,17,14], [31,1,2,4,4,4,4], [14,17,17,14,17,17,14],
            [14,17,17,15,1,1,14]
        ]
        let letters: [Character: [Int]] = [
            "A": [14,17,17,31,17,17,17], "B": [30,17,17,30,17,17,30],
            "C": [14,17,16,16,16,17,14], "D": [30,17,17,17,17,17,30],
            "E": [31,16,16,30,16,16,31], "F": [31,16,16,30,16,16,16],
            "G": [14,17,16,23,17,17,14], "J": [7,2,2,2,2,18,12],
            "L": [16,16,16,16,16,16,31], "M": [17,27,21,21,17,17,17],
            "N": [17,25,21,19,17,17,17], "O": [14,17,17,17,17,17,14],
            "P": [30,17,17,30,16,16,16], "R": [30,17,17,30,20,18,17],
            "S": [15,16,16,14,1,1,30], "T": [31,4,4,4,4,4,4],
            "U": [17,17,17,17,17,17,14], "V": [17,17,17,17,17,10,4],
            "Y": [17,17,10,4,4,4,4]
        ]
        func glyph(_ rows: [Int], x: Int, y: Int, scale: Int) {
            for (dx, dy, ink) in [(1, max(1, scale - 1), 0x241c39), (0, 0, cream)] {
                for (row, mask) in rows.enumerated() {
                    for col in 0..<5 where mask & (16 >> col) != 0 {
                        rect(x + col*scale + dx, y + row*scale + dy, scale, scale, ink)
                    }
                }
            }
        }
        let numerals = [hour / 10, hour % 10, minute / 10, minute % 10]
        for (x, digit) in zip([6, 24, 48, 66], numerals) {
            glyph(digits[digit], x: x, y: 6, scale: 3)
        }
        if !alternate { glyph([0,0,16,0,0,16,0], x: 42, y: 6, scale: 3) }

        let day = calendar.component(.day, from: previewTime)
        let months = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]
        let month = months[calendar.component(.month, from: previewTime) - 1]
        for (i, letter) in month.enumerated() {
            if let rows = letters[letter] { glyph(rows, x: 122 + 6*i, y: 6, scale: 1) }
        }
        glyph(digits[day / 10], x: 143, y: 6, scale: 1)
        glyph(digits[day % 10], x: 149, y: 6, scale: 1)

        var y = 117
        if let meeting, let time = meetingTime {
            let font = NSFont.systemFont(ofSize: 12, weight: .bold)
            let timeWidth = ceil((time as NSString).size(withAttributes: [.font: font]).width)
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            let frame = NSRect(x: 8, y: CGFloat(128-y-8), width: max(0, 153 - timeWidth - 8 - 6), height: 16)
            (meeting.title as NSString).draw(in: frame.offsetBy(dx: 1, dy: -1), withAttributes: [
                .font: font, .foregroundColor: color(0x241c39), .paragraphStyle: style
            ])
            (meeting.title as NSString).draw(in: frame, withAttributes: [
                .font: font, .foregroundColor: color(peach), .paragraphStyle: style
            ])
            text(time, 153, y, 12, meeting.start <= previewTime ? 0x77ebc5 : cream, right: true)
            y -= 21
        }
        let usage = visible.map {
            (provider: $0, percent: "\($0.percent)%", countdown: $0.resetCountdown(at: previewTime))
        }
        func labelWidth(_ value: String, size: CGFloat) -> Int {
            let font = NSFont.systemFont(ofSize: size, weight: .bold)
            return Int(ceil((value as NSString).size(withAttributes: [.font: font]).width))
        }
        let barStart = 29, rightEdge = 154, gap = 5
        let percentWidth = usage.map { labelWidth($0.percent, size: 12) }.max() ?? 0
        let countdownWidth = usage.compactMap(\.countdown).map { labelWidth($0, size: 11) }.max() ?? 0
        let percentEdge = countdownWidth == 0 ? rightEdge : rightEdge - countdownWidth - gap
        let barWidth = max(0, percentEdge - percentWidth - gap - barStart)

        for (provider, percent, countdown) in usage.reversed() {
            let ink = provider.id == "codex" ? 0x7fcaff : provider.id == "cursor" ? 0xe8e8e8 : 0xff9c6b
            image(provider.id, 8, y-7, 15, 15)
            rect(barStart, y-3, barWidth, 7, 0x443e5d)
            rect(barStart, y-3, Int((Double(barWidth) * Double(provider.percent) / 100).rounded()), 7, ink)
            for tick in 1..<8 { rect(barStart + barWidth*tick/8, y-3, 1, 7, ground) }
            text(percent, percentEdge, y, 12, ink, right: true)
            if let countdown {
                text(countdown, rightEdge, y, 11, cream, right: true)
            }
            y -= 20
        }
        if !agents.isEmpty {
            let counts = agentCounts
            let states = Phase.allCases.filter { counts[$0] != nil }
            let spacing = 148 / states.count
            let offset = states.count == 4 ? 18 : 21
            let available = spacing - offset
            let size: CGFloat = states.count == 2 ? 10 : 11
            for (index, state) in states.enumerated() {
                let x = 8 + index * spacing
                image("agent-" + state.rawValue, x, y-7, 15, 15)
                let count = String(counts[state, default: 0])
                let name = state == .running ? "working" : state.rawValue
                let label = count + " " + name
                if labelWidth(label, size: size) <= available {
                    text(label, x+offset, y, size, cream)
                } else {
                    let width = labelWidth(count, size: size)
                    let scale = min(1, CGFloat(available - 2) / CGFloat(width))
                    text(count, x+offset, y, size * scale, cream)
                }
            }
        }
        return canvas
    }
}
