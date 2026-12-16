import Foundation

final class LiveDashboard {
    private static let displayKey = "liveMiniTooID"
    private(set) var target: UUID?

    static func resume(from defaults: UserDefaults) -> LiveDashboard? {
        guard let raw = defaults.string(forKey: displayKey), let id = UUID(uuidString: raw) else { return nil }
        let session = LiveDashboard()
        session.target = id
        return session
    }

    func remember(_ display: UUID, in defaults: UserDefaults) -> Bool {
        guard accepts(display) else { return false }
        target = display
        defaults.set(display.uuidString, forKey: Self.displayKey)
        return true
    }

    static func forget(in defaults: UserDefaults) {
        defaults.removeObject(forKey: displayKey)
    }

    private struct FrameKey: Equatable {
        let minute: Int
        let agents: [Phase: Int]
        let providers: [Provider]
        let meeting: MeetingSlot?
    }

    private var lastFrame: FrameKey?
    private var lastImage: Data?
    private var retryAt: Date?

    func accepts(_ device: UUID) -> Bool {
        target == nil || target == device
    }

    func disconnected(at now: Date) {
        lastFrame = nil
        lastImage = nil
        retryAt = now.addingTimeInterval(15)
    }

    func canRetry(at now: Date) -> Bool {
        guard let retryAt else { return false }
        return now >= retryAt
    }

    @MainActor
    func frame(_ dashboard: Dashboard, at now: Date) -> Data? {
        let localSeconds = Int(now.timeIntervalSince1970) + TimeZone.current.secondsFromGMT(for: now)
        let key = FrameKey(minute: localSeconds / 60, agents: dashboard.agentCounts,
                           providers: dashboard.providers, meeting: dashboard.meeting)
        guard key != lastFrame, let jpeg = dashboard.jpeg(clock: now) else { return nil }
        lastFrame = key
        guard jpeg != lastImage else { return nil }
        lastImage = jpeg
        return jpeg
    }
}
