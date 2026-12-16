import Foundation
import Darwin

@MainActor
final class AgentWatcher {
    private let source: DispatchSourceFileSystemObject
    private var pending = false

    var active: Bool { !source.isCancelled }

    init?(agents: Agents, changed: @escaping @MainActor () -> Void) {
        do {
            try FileManager.default.createDirectory(at: agents.directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        } catch { return nil }
        let fd = open(agents.directory.path, O_EVTONLY | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .revoke], queue: .main)
        source.setCancelHandler { close(fd) }
        source.setEventHandler { [weak self] in
            guard let self else { return }
            if !self.source.data.isDisjoint(with: [.delete, .rename, .revoke]) {
                self.source.cancel()
                changed()
                return
            }
            guard !self.pending else { return }
            self.pending = true
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(150)) { [weak self] in
                guard let self, self.active else { return }
                self.pending = false
                changed()
            }
        }
        source.activate()
    }

    deinit { source.cancel() }
}
