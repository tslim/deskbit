import AppKit

struct Dashboard {
    var providers: [Provider] = []
    var agents: [Agent] = []
    var meeting: MeetingSlot?

    var attention: Int { agents.filter { $0.phase != .running }.count }
    var agentCounts: [Phase: Int] {
        agents.reduce(into: [:]) { $0[$1.phase, default: 0] += 1 }
    }

    @MainActor
    func lossless(clock: Date? = nil, alternate: Bool = false) -> Data? {
        Lossless.rgb(render(previewTime: clock, alternate: alternate)).flatMap(Lossless.compress)
    }

    @MainActor
    func render(previewTime: Date? = nil, alternate: Bool = false) -> NSBitmapImageRep {
        let canvas = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 160, pixelsHigh: 128,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                      isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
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
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: .bold),
                                                       .foregroundColor: color(ink)]
            let t = NSString(string: s)
            let bounds = t.size(withAttributes: attrs)
            t.draw(at: NSPoint(x: CGFloat(x) - (right ? ceil(bounds.width) : 0),
                               y: CGFloat(128-y) - round(bounds.height / 2)), withAttributes: attrs)
        }

        let ground = 0x181934, cream = 0xfff2d1, peach = 0xffbf81
        rect(0, 0, 160, 128, ground)
        image("Kinabalu", 0, 0, 160, 68)
        if let previewTime {
            if alternate {
                rect(89, 15, 3, 1, peach)
                rect(90, 14, 1, 3, peach)
                rect(90, 15, 1, 1, cream)
                rect(100, 6, 1, 1, 0x976f98)

                let sun = 0xffe69a, sky = 0x644679, wing = 0x422e56
                for (x, y, background) in [(95, 24, sky), (103, 20, sun)] {
                    rect(x, y, 1, 1, background)
                    rect(x + 4, y, 1, 1, sun)
                    rect(x, y + 2, 1, 1, wing)
                    rect(x + 4, y + 2, 1, 1, wing)
                }

                let lake = 0x995679
                rect(103, 57, 13, 1, lake)
                rect(101, 57, 10, 1, peach)
                rect(113, 57, 5, 1, cream)
                rect(98, 60, 22, 1, lake)
                rect(100, 60, 14, 1, peach)
                rect(116, 60, 6, 1, peach)
                rect(105, 63, 8, 1, lake)
                rect(103, 63, 9, 1, sun)
                rect(102, 65, 8, 1, lake)
                rect(106, 65, 6, 1, peach)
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
            rect(121, 5, 35, 9, 0x332f59)
            for (i, letter) in month.enumerated() {
                if let rows = letters[letter] { glyph(rows, x: 122 + 6*i, y: 6, scale: 1) }
            }
            glyph(digits[day / 10], x: 143, y: 6, scale: 1)
            glyph(digits[day % 10], x: 149, y: 6, scale: 1)
        }

        var y = 117
        if let meeting {
            let time = meeting.start.formatted(date: .omitted, time: .shortened)
            let font = NSFont.systemFont(ofSize: 12, weight: .bold)
            let timeWidth = ceil((time as NSString).size(withAttributes: [.font: font]).width)
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            let frame = NSRect(x: 8, y: CGFloat(128-y-8), width: max(0, 153 - timeWidth - 8 - 6), height: 16)
            (meeting.label as NSString).draw(in: frame, withAttributes: [
                .font: font, .foregroundColor: color(peach), .paragraphStyle: style
            ])
            text(time, 153, y, 12, cream, right: true)
            y -= 21
        }
        for provider in providers.prefix(2).reversed() {
            let ink = provider.id == "codex" ? 0x7fcaff : 0xff9c6b
            image(provider.id, 8, y-7, 15, 15)
            let width = provider.cost == nil ? 84 : 44
            rect(29, y-3, width, 7, 0x443e5d)
            rect(29, y-3, Int((Double(width) * Double(provider.percent) / 100).rounded()), 7, ink)
            for tick in 1..<8 { rect(29 + width*tick/8, y-3, 1, 7, ground) }
            text("\(provider.percent)%", 63+width, y, 12, ink, right: true)
            if let cost = provider.cost {
                let price = String(format: cost >= 100 ? "$%.0f" : "$%.2f", cost)
                text(price, 154, y, price.count > 6 ? 10 : 12, cream, right: true)
            }
            y -= 20
        }
        if !agents.isEmpty {
            rect(0, y-8, 160, 20, ground)
            let counts = agentCounts
            let states = Phase.allCases.filter { counts[$0] != nil }
            let spacing = 148 / states.count
            let size: CGFloat = states.count == 2 ? 10 : 11
            let font = NSFont.systemFont(ofSize: size, weight: .bold)
            for (index, state) in states.enumerated() {
                let x = 8 + index * spacing
                image("agent-" + state.rawValue, x, y-7, 15, 15)
                let count = String(counts[state, default: 0])
                let name = state == .running ? "working" : state.rawValue
                let label = count + " " + name
                let fits = (label as NSString).size(withAttributes: [.font: font]).width <= CGFloat(spacing - 21)
                text(fits ? label : count, x+21, y, size, cream)
            }
        }
        return canvas
    }
}
