import AppKit

extension Dashboard {
    var menuIcon: MenuIcon {
        if agents.contains(where: { $0.phase == .failed }) { return .attention }
        if agents.contains(where: { $0.phase == .blocked }) { return .blocked }
        if agents.contains(where: { $0.phase == .waiting }) { return .attention }
        return agents.isEmpty ? .idle : .working
    }
}

enum MenuIcon: CaseIterable {
    case idle, working, blocked, attention

    private var pixels: [String] {
        switch self {
        case .idle:
            return ["#####.", "######", "##..##", "##..##", "##..##", "######", "#####."]
        case .working:
            return ["##.......", ".##......", "..##.....", "...##....", "..##.....", ".##..####", "##...####"]
        case .blocked:
            return [".######.", "##....##", ".....###", "...###..", "...##...", "........", "...##..."]
        case .attention:
            return ["####", "####", ".##.", ".##.", "....", ".##.", ".##."]
        }
    }

    var image: NSImage {
        let icon = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.setFill()
            let shape = NSBezierPath()
            shape.windingRule = .evenOdd
            func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, radius: CGFloat = 0) {
                shape.appendRoundedRect(NSRect(x: x, y: y, width: w, height: h), xRadius: radius, yRadius: radius)
            }
            box(1, 0, 16, 12, radius: 2)
            box(3, 1.5, 12, 9, radius: 1)
            box(3, 12, 12, 1)
            box(0, 13, 18, 5, radius: 1)
            for x: CGFloat in [2, 5, 8] {
                for y: CGFloat in [14, 16] {
                    box(x, y, 2, 1)
                }
            }
            shape.appendOval(in: NSRect(x: 12.5, y: 14, width: 3, height: 3))
            shape.fill()
            for (y, row) in pixels.enumerated() {
                let left = (18 - row.count) / 2
                for (x, pixel) in row.enumerated() where pixel == "#" {
                    NSRect(x: left + x, y: 3 + y, width: 1, height: 1).fill()
                }
            }
            return true
        }
        icon.isTemplate = true
        return icon
    }
}
