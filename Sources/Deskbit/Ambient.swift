import AppKit

extension Scenery {
    @MainActor func draw(alternate: Bool) -> Bool {
        let name = assetName + (alternate ? "-alt" : "")
        guard let url = Bundle.module.url(forResource: name, withExtension: "png", subdirectory: "Art"),
              let image = NSImage(contentsOf: url), image.size.width >= 160, image.size.height >= 128
        else { return false }

        // The MiniToo takes the bottom center of the panorama. Data rows overlay the foreground.
        let left = floor((image.size.width - 160) / 2)
        image.draw(in: NSRect(x: 0, y: 0, width: 160, height: 128),
                   from: NSRect(x: left, y: 0, width: 160, height: 128),
                   operation: .copy, fraction: 1)
        return true
    }

    @MainActor func ambientImage(alternate: Bool) -> NSBitmapImageRep? {
        guard let canvas = Dashboard.canvas(),
              let context = NSGraphicsContext(bitmapImageRep: canvas) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        context.imageInterpolation = .none
        guard draw(alternate: alternate) else { return nil }
        return canvas
    }

    @MainActor func ambient(animated: Bool) -> LiveDashboard.Frame? {
        LiveDashboard.Frame(animated: animated) { ambientImage(alternate: $0) }
    }
}
