import AppKit
import CLZO

enum Lossless {
    @MainActor static func rgb(_ image: NSBitmapImageRep) -> Data? {
        guard image.pixelsWide == 160, image.pixelsHigh == 128,
              !image.isPlanar, image.bitsPerPixel == 32, image.bitsPerSample == 8,
              image.samplesPerPixel == 4, image.bitmapFormat.isEmpty, image.bytesPerRow >= 640,
              let base = image.bitmapData else { return nil }
        var bytes = Data(count: 61440)
        let valid = bytes.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) -> Bool in
            for y in 0..<128 {
                let row = base + y * image.bytesPerRow
                for x in 0..<160 {
                    guard row[4*x+3] == 255 else { return false }
                    let i = 3 * (160*y + x)
                    raw[i] = row[4*x]
                    raw[i+1] = row[4*x+1]
                    raw[i+2] = row[4*x+2]
                }
            }
            return true
        }
        return valid ? bytes : nil
    }

    static func compress(_ rgb: Data) -> Data? {
        guard rgb.count == 61440 else { return nil }
        var data = Data(count: rgb.count + rgb.count / 16 + 67)
        let size = data.withUnsafeMutableBytes { output in
            rgb.withUnsafeBytes { input in
                verified_lzo(input.bindMemory(to: UInt8.self).baseAddress, input.count,
                             output.bindMemory(to: UInt8.self).baseAddress, output.count)
            }
        }
        guard size > 3 else { return nil }
        data.count = size
        guard data.suffix(3).elementsEqual([17,0,0]) else { return nil }
        return data
    }
}
