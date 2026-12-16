import AppKit

extension Kinabalu {
    @MainActor func draw(clock: Bool, alternate: Bool, rows: Int) -> Bool {
        let stem = clock ? rawValue : "Ambient-\(self)"
        let name = stem + (alternate ? "-alt" : "")
        guard let url = Bundle.module.url(forResource: name, withExtension: "png", subdirectory: "Art"),
              let image = NSImage(contentsOf: url), image.size == NSSize(width: 160, height: 128)
        else { return false }

        func band(_ source: Range<Int>, into target: Range<Int>) {
            image.draw(in: NSRect(x: 0, y: 128-target.upperBound, width: 160, height: target.count),
                       from: NSRect(x: 0, y: 128-source.upperBound, width: 160, height: source.count),
                       operation: .copy, fraction: 1)
        }

        // Keep the clock and sky at native resolution. Fit the ridge above the data rows.
        let height = 128 - rows * 20
        switch rows {
        case 0, 1:
            band(0..<height, into: 0..<height)
        case 2:
            band(0..<65, into: 0..<65)
            band(72..<104, into: 65..<height)
        default:
            band(0..<33, into: 0..<33)
            band(33..<68, into: 33..<height)
        }
        if rows > 0 {
            for y in 0..<5 {
                NSColor(srgbRed: 24/255, green: 25/255, blue: 52/255, alpha: CGFloat(y)/5).setFill()
                NSRect(x: 0, y: 128-height+4-y, width: 160, height: 1).fill()
            }
        }
        return true
    }

    @MainActor func ambientImage(alternate: Bool) -> NSBitmapImageRep? {
        guard let canvas = Dashboard.canvas(),
              let context = NSGraphicsContext(bitmapImageRep: canvas) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        context.imageInterpolation = .none
        guard draw(clock: false, alternate: alternate, rows: 0) else { return nil }
        return canvas
    }

    @MainActor func ambient(animated: Bool) -> LiveDashboard.Frame? {
        func encode(_ alternate: Bool) -> Data? {
            guard let image = ambientImage(alternate: alternate),
                  let rgb = Lossless.rgb(image) else { return nil }
            return Lossless.compress(rgb)
        }
        guard let primary = encode(false) else { return nil }
        let alternate = animated ? encode(true) : nil
        guard !animated || alternate != nil else { return nil }
        return LiveDashboard.Frame(primary: primary, alternate: alternate)
    }
}
