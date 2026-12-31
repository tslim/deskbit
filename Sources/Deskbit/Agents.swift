import Foundation
import Darwin

enum Phase: String, Codable, CaseIterable {
    case running, waiting, blocked, failed
}

struct Agent: Codable, Identifiable, Equatable {
    let id: String
    let phase: Phase
    let timestamp: Date
    var pid: pid_t?
}

struct Agents {
    let directory: URL

    static let local = Agents(directory: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Deskbit/Agents", isDirectory: true))

    enum Fault: Error { case invalidEvent }

    private func file(_ id: String) throws -> URL {
        guard id.range(of: #"^[A-Za-z0-9][A-Za-z0-9._-]{0,79}\z"#, options: .regularExpression) != nil else {
            throw Fault.invalidEvent
        }
        return directory.appendingPathComponent(id + ".json")
    }

    func update(_ id: String, _ state: String, now: Date = Date()) throws {
        let url = try file(id)
        if state == "clear" || state == "ready" {
            try remove(url)
            return
        }
        guard let phase = Phase(rawValue: state) else { throw Fault.invalidEvent }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let data = try JSONEncoder().encode(Agent(id: id, phase: phase, timestamp: now))
        try data.write(to: url, options: .atomic)
    }

    func dismiss(_ failure: Agent) throws {
        guard failure.phase == .failed else { return }
        _ = try record(at: file(failure.id), dismissing: failure)
    }

    private func remove(_ url: URL, matching info: stat? = nil) throws {
        if let info {
            // Writers replace reports atomically. Check the path still names the open file.
            var current = stat()
            guard lstat(url.path, &current) == 0,
                  current.st_dev == info.st_dev, current.st_ino == info.st_ino else { return }
        }
        if unlink(url.path) != 0, errno != ENOENT {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    private enum Owner { case alive, gone, unknown }

    private func owner(_ pid: pid_t, at timestamp: Date) -> Owner {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout.size(ofValue: info))
        let count = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size)
        guard count == size else { return count <= 0 && errno == ESRCH ? .gone : .unknown }
        guard info.pbi_uid == getuid(), info.pbi_status != SZOMB else { return .gone }
        // A process born after the report cannot be the one that wrote it.
        let start = Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1_000_000
        return start <= timestamp.timeIntervalSince1970 + 0.001 ? .alive : .gone
    }

    private func record(at url: URL, now: Date = Date(), dismissing failure: Agent? = nil) throws -> Agent? {
        let descriptor = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
              info.st_size > 0, info.st_size <= 4096 else { return nil }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
        guard let data = try? handle.read(upToCount: Int(info.st_size)),
              var agent = try? JSONDecoder().decode(Agent.self, from: data),
              (try? file(agent.id).lastPathComponent) == url.lastPathComponent else { return nil }
        if let failure {
            if agent == failure { try remove(url, matching: info) }
            return nil
        }
        let age = now.timeIntervalSince(agent.timestamp)
        guard age > -60 else { return nil }
        if let pid = agent.pid {
            guard pid > 1, agent.id.hasPrefix("pi-") || agent.id.hasPrefix("superego-") else { return nil }
            switch owner(pid, at: agent.timestamp) {
            case .alive:
                return agent
            case .gone:
                try remove(url, matching: info)
                return nil
            case .unknown:
                agent.pid = nil
            }
        }
        // Cursor hooks are short-lived processes with no heartbeat or PID, so a
        // running record whose turn ended without a stop hook would otherwise
        // linger for a day. Expire those quickly; failures stay dismissible.
        let lifetime: TimeInterval = agent.id.hasPrefix("cursor-") && agent.phase == .running ? 300 : 86400
        return age < lifetime ? agent : nil
    }

    func read(now: Date = Date()) -> [Agent] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { url -> Agent? in
            guard url.pathExtension == "json" else { return nil }
            return try? record(at: url, now: now)
        }.sorted { $0.timestamp > $1.timestamp }
    }
}
