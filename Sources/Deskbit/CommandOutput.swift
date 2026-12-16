import Foundation
import Darwin

enum CommandOutput {
    static func read(_ process: Process, allowPartial: Bool = false, timeout: TimeInterval = 20) -> Data {
        let pipe = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.standardOutput = pipe
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        let deadline = DispatchTime.now() + timeout
        do { try process.run() } catch { return Data() }
        defer {
            try? pipe.fileHandleForReading.close()
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }

        // A child process can keep stdout open after the command exits.
        var input = pollfd(fd: pipe.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
        var buffer = [UInt8](repeating: 0, count: 32 * 1024)
        var data = Data()
        while true {
            let now = DispatchTime.now()
            guard now < deadline else { return Data() }
            let remaining = (deadline.uptimeNanoseconds - now.uptimeNanoseconds) / 1_000_000
            let ready = poll(&input, 1, Int32(clamping: remaining))
            if ready < 0 && errno == EINTR { continue }
            guard ready > 0 else { return Data() }
            let count = Darwin.read(input.fd, &buffer, buffer.count)
            if count < 0 && errno == EINTR { continue }
            guard count >= 0, data.count + count <= 8 * 1024 * 1024 else { return Data() }
            if count == 0 { break }
            data.append(contentsOf: buffer.prefix(count))
        }
        guard exited.wait(timeout: deadline) == .success, process.terminationReason == .exit,
              process.terminationStatus == 0 || allowPartial else { return Data() }
        return data
    }
}
