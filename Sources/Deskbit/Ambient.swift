import AppKit

extension Scenery {
    @MainActor func draw(alternate: Bool, rows: Int) -> Bool {
        guard (0...4).contains(rows) else { return false }
        let height = 128 - 20 * rows
        let name = assetName + (alternate ? "-alt" : "")
        guard let url = Bundle.module.url(forResource: name, withExtension: "png", subdirectory: "Art"),
              let image = NSImage(contentsOf: url), image.size.width >= 160, image.size.height >= 128
        else { return false }

        // The MiniToo takes the bottom center of the panorama. Rows cover the foreground.
        let left = floor((image.size.width - 160) / 2)
        image.draw(in: NSRect(x: 0, y: 128-height, width: 160, height: height),
                   from: NSRect(x: left, y: CGFloat(128-height), width: 160, height: CGFloat(height)),
                   operation: .copy, fraction: 1)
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
        guard draw(alternate: alternate, rows: 0) else { return nil }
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
