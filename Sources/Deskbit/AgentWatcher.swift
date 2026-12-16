import Foundation
import Darwin

@MainActor
final class AgentWatcher {
    private let source: DispatchSourceFileSystemObject
    private let changed: @MainActor () -> Void
    private var processes: [pid_t: DispatchSourceProcess] = [:]
    private var pending = false

    var active: Bool { !source.isCancelled }

    init?(agents: Agents, changed: @escaping @MainActor () -> Void) {
        do {
            try FileManager.default.createDirectory(at: agents.directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        } catch { return nil }
        let fd = open(agents.directory.path, O_EVTONLY | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        self.changed = changed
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

    func track(_ agents: [Agent]) {
        let pids = Set(agents.compactMap(\.pid))
        for pid in processes.keys where !pids.contains(pid) {
            processes.removeValue(forKey: pid)?.cancel()
        }
        for pid in pids where processes[pid] == nil {
            let exit = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
            exit.setEventHandler { [weak self] in
                guard let self else { return }
                self.processes.removeValue(forKey: pid)?.cancel()
                self.changed()
            }
            processes[pid] = exit
            exit.activate()
        }
    }

    deinit {
        source.cancel()
        for process in processes.values { process.cancel() }
    }
}
