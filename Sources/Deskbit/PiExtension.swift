import Foundation

struct PiExtension {
    enum Status { case missing, installed, conflict }

    let directory: URL
    static let global = PiExtension(directory: FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".pi/agent/extensions", isDirectory: true))

    var destination: URL { directory.appendingPathComponent("deskbit.ts") }

    private var source: URL? {
        Bundle.module.url(forResource: "deskbit", withExtension: "ts", subdirectory: "Pi")
    }

    var status: Status {
        let manager = FileManager.default
        if let source, manager.contentsEqual(atPath: source.path, andPath: destination.path) {
            return .installed
        }
        for name in ["deskbit.ts", "deskbit.js", "deskbit"] {
            let path = directory.appendingPathComponent(name).path
            if manager.fileExists(atPath: path) || (try? manager.destinationOfSymbolicLink(atPath: path)) != nil {
                return .conflict
            }
        }
        return .missing
    }

    func install() throws {
        switch status {
        case .installed: return
        case .conflict: throw CocoaError(.fileWriteFileExists)
        case .missing: break
        }
        guard let source else { throw CocoaError(.fileNoSuchFile) }
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        let staged = directory.appendingPathComponent(".deskbit-\(UUID().uuidString).tmp")
        defer { try? manager.removeItem(at: staged) }
        try manager.copyItem(at: source, to: staged)
        try manager.linkItem(at: staged, to: destination)
    }
}
