import CZstd
import Foundation

enum Zstd {
    static func compress(_ rgb: Data) -> Data? {
        guard rgb.count == 122880 else { return nil }
        let bound = ZSTD_compressBound(rgb.count)
        guard ZSTD_isError(bound) == 0, bound > 0 else { return nil }
        var data = Data(count: bound)
        let size = data.withUnsafeMutableBytes { output in
            rgb.withUnsafeBytes { input in
                verified_zstd(input.baseAddress, input.count, output.baseAddress, output.count)
            }
        }
        guard size > 0 else { return nil }
        data.count = size
        return data
    }
}
