import Darwin
import Foundation

struct CursorExtension: ExtensionInstaller {
    let home: URL
    static let global = CursorExtension(home: FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".cursor", isDirectory: true))

    static let hookEvents = ["beforeSubmitPrompt", "preToolUse", "subagentStart", "subagentStop", "stop", "sessionEnd"]
    static let hookCommand = "./hooks/deskbit.py"

    var hooksDirectory: URL { home.appendingPathComponent("hooks", isDirectory: true) }
    var destination: URL { hooksDirectory.appendingPathComponent("deskbit.py", isDirectory: false) }
    var hooksConfig: URL { home.appendingPathComponent("hooks.json", isDirectory: false) }

    private var source: URL? {
        Bundle.module.url(forResource: "deskbit", withExtension: "py", subdirectory: "Cursor")
    }

    var status: ExtensionStatus {
        let manager = FileManager.default
        let scriptStatus = scriptState(manager: manager)
        if scriptStatus == .conflict { return .conflict }

        let configStatus = configState(manager: manager)
        if configStatus == .conflict { return .conflict }

        if scriptStatus == .installed && configStatus == .installed {
            return .installed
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
        try manager.createDirectory(at: hooksDirectory, withIntermediateDirectories: true)

        if !manager.fileExists(atPath: destination.path) {
            let staged = hooksDirectory.appendingPathComponent(".deskbit-\(UUID().uuidString).tmp")
            defer { try? manager.removeItem(at: staged) }
            try manager.copyItem(at: source, to: staged)
            try manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: staged.path)
            try manager.linkItem(at: staged, to: destination)
        } else if !manager.isExecutableFile(atPath: destination.path) {
            try manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: destination.path)
        }

        try mergeHooksConfig(manager: manager)
    }

    private func scriptState(manager: FileManager) -> ExtensionStatus {
        var info = stat()
        guard lstat(destination.path, &info) == 0 else {
            return errno == ENOENT ? .missing : .conflict
        }
        guard info.st_mode & S_IFMT == S_IFREG,
              let source,
              manager.contentsEqual(atPath: source.path, andPath: destination.path)
        else { return .conflict }
        return manager.isExecutableFile(atPath: destination.path) ? .installed : .missing
    }

    private func configState(manager: FileManager) -> ExtensionStatus {
        var info = stat()
        guard lstat(hooksConfig.path, &info) == 0 else {
            return errno == ENOENT ? .missing : .conflict
        }
        guard info.st_mode & S_IFMT == S_IFREG,
              let data = try? Data(contentsOf: hooksConfig),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return .conflict }

        guard let hooks = root["hooks"] as? [String: Any] else {
            return root["hooks"] == nil ? .missing : .conflict
        }
        for event in Self.hookEvents {
            guard let entries = hooks[event] as? [[String: Any]] else {
                return hooks[event] == nil ? .missing : .conflict
            }
            if !entries.contains(where: { ($0["command"] as? String) == Self.hookCommand }) {
                return .missing
            }
        }
        return .installed
    }

    private func mergeHooksConfig(manager: FileManager) throws {
        var root: [String: Any]
        if manager.fileExists(atPath: hooksConfig.path) {
            let data = try Data(contentsOf: hooksConfig)
            guard let parsed = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw CocoaError(.fileWriteFileExists)
            }
            root = parsed
        } else {
            root = ["version": 1]
        }

        if root["version"] == nil {
            root["version"] = 1
        }
        var hooks = (root["hooks"] as? [String: Any]) ?? [:]
        for event in Self.hookEvents {
            var entries = (hooks[event] as? [[String: Any]]) ?? []
            if !entries.contains(where: { ($0["command"] as? String) == Self.hookCommand }) {
                entries.append(["command": Self.hookCommand])
            }
            hooks[event] = entries
        }
        root["hooks"] = hooks

        let encoded = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        var output = encoded
        output.append(0x0A)
        try output.write(to: hooksConfig, options: .atomic)
    }
}
