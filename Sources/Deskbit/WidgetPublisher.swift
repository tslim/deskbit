import Foundation
import OSLog
import WidgetKit

extension WidgetSnapshot.Content {
    init(dashboard: Dashboard, at now: Date) {
        let counts = dashboard.agentCounts
        self.init(providers: Array(dashboard.activeProviders(at: now).prefix(2)),
                  working: counts[.running, default: 0],
                  waiting: counts[.waiting, default: 0],
                  failed: counts[.failed, default: 0], background: dashboard.background)
        if let next = dashboard.meeting, next.start > now {
            meeting = .init(title: String(next.label.prefix(64)), start: next.start)
        }
    }
}

extension WidgetSnapshot {
    func needsUpdate(_ next: Content, at time: Date) -> Bool {
        content != next || time < date || (!next.isEmpty && time.timeIntervalSince(date) >= 600)
    }

    func write(to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(self).write(to: file, options: .atomic)
    }
}

actor WidgetPublisher {
    private var last: WidgetSnapshot?
    private var reload: Task<Void, Never>?

    func publish(_ content: WidgetSnapshot.Content, at now: Date) {
        guard last?.needsUpdate(content, at: now) != false, let file = WidgetSnapshot.file else { return }
        let snapshot = WidgetSnapshot(date: now, content: content)
        do {
            try snapshot.write(to: file)
            last = snapshot
        } catch {
            Logger(subsystem: "com.tslim.deskbit", category: "Widget").error("Cannot save widget snapshot.")
            return
        }
        reload?.cancel()
        reload = Task {
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.kind)
        }
    }
}
