import Foundation
import Darwin

enum Phase: String, Codable, CaseIterable {
    case running, waiting, failed
}

struct Agent: Codable, Identifiable, Equatable {
    let id: String
    let phase: Phase
    let timestamp: Date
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
            if unlink(url.path) != 0, errno != ENOENT {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            return
        }
        guard let phase = Phase(rawValue: state) else { throw Fault.invalidEvent }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let data = try JSONEncoder().encode(Agent(id: id, phase: phase, timestamp: now))
        try data.write(to: url, options: .atomic)
    }

    private func record(at url: URL) -> Agent? {
        let descriptor = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
              info.st_size > 0, info.st_size <= 4096 else { return nil }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
        guard let data = try? handle.read(upToCount: Int(info.st_size)) else { return nil }
        return try? JSONDecoder().decode(Agent.self, from: data)
    }

    func read(now: Date = Date()) -> [Agent] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { url -> Agent? in
            guard url.pathExtension == "json", let agent = record(at: url),
                  (try? file(agent.id).lastPathComponent) == url.lastPathComponent,
                  (-60..<86400).contains(now.timeIntervalSince(agent.timestamp)) else { return nil }
            return agent
        }.sorted { $0.timestamp > $1.timestamp }
    }
}
