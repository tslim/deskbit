import AppKit

enum MenuIcon: CaseIterable {
    case idle, working, attention

    private var pixels: [String] {
        switch self {
        case .idle:
            return [
                "######..",
                "#######.",
                "##....##",
                "##....##",
                "##....##",
                "##....##",
                "#######.",
                "######.."
            ]
        case .working:
            return [
                "##........",
                ".##.......",
                "..##......",
                "...##.....",
                "..##......",
                ".##.......",
                "##...#####",
                ".....#####"
            ]
        case .attention:
            return [
                "####",
                "####",
                "####",
                ".##.",
                ".##.",
                "....",
                ".##.",
                ".##."
            ]
        }
    }

    var image: NSImage {
        let icon = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setFill()
            NSRect(x: 1, y: 16, width: 16, height: 2).fill()
            NSRect(x: 0, y: 5, width: 2, height: 12).fill()
            NSRect(x: 16, y: 5, width: 2, height: 12).fill()
            NSRect(x: 1, y: 4, width: 16, height: 2).fill()
            NSRect(x: 7, y: 2, width: 4, height: 2).fill()
            NSRect(x: 4, y: 0, width: 10, height: 2).fill()
            for (y, row) in pixels.enumerated() {
                let left = (18 - row.count) / 2
                for (x, pixel) in row.enumerated() where pixel == "#" {
                    NSRect(x: left + x, y: 14 - y, width: 1, height: 1).fill()
                }
            }
            return true
        }
        icon.isTemplate = true
        return icon
    }
}
