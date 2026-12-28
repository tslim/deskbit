import Darwin
import Foundation

struct SuperegoExtension: ExtensionInstaller {
    let home: URL
    static let global: SuperegoExtension = {
        if let path = ProcessInfo.processInfo.environment["SUPEREGO_HOME"], !path.isEmpty {
            return SuperegoExtension(home: URL(fileURLWithPath: path, isDirectory: true))
        }
        return SuperegoExtension(home: FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".superego", isDirectory: true))
    }()

    private let folder = "user-extensions/deskbit"
    var destination: URL { home.appendingPathComponent("\(folder)/daemon.ts", isDirectory: false) }

    private var source: URL? {
        Bundle.module.url(forResource: "daemon", withExtension: "ts", subdirectory: "Superego")
    }

    var status: ExtensionStatus {
        var info = stat()
        for directory in [home, home.appendingPathComponent("user-extensions", isDirectory: true),
                          home.appendingPathComponent(folder, isDirectory: true)] {
            guard lstat(directory.path, &info) == 0 else { return errno == ENOENT ? .missing : .conflict }
            guard info.st_mode & S_IFMT == S_IFDIR else { return .conflict }
        }
        // Even a UI-only or empty folder owns the extension name. Never follow a linked daemon.
        guard lstat(destination.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              let source, FileManager.default.contentsEqual(atPath: source.path, andPath: destination.path)
        else { return .conflict }
        return .installed
    }

    func install() throws {
        switch status {
        case .installed: return
        case .conflict: throw CocoaError(.fileWriteFileExists)
        case .missing: break
        }
        guard let source else { throw CocoaError(.fileNoSuchFile) }
        let manager = FileManager.default
        try manager.createDirectory(at: home, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let fd = open(home.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(fd) }
        if mkdirat(fd, "user-extensions", 0o700) != 0, errno != EEXIST {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }

        // Stage outside the discovery path, then publish the entire extension without replacing a racing install.
        let staged = home.appendingPathComponent(".deskbit-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(at: staged, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: staged) }
        try manager.copyItem(at: source, to: staged.appendingPathComponent("daemon.ts"))
        guard renameatx_np(fd, staged.lastPathComponent, fd, folder, UInt32(RENAME_EXCL | RENAME_NOFOLLOW_ANY)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }
}
