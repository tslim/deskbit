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

    struct Frame: Equatable {
        let primary: Data
        let alternate: Data?
    }

    private struct FrameKey: Equatable {
        let animated: Bool
        let minute: Int
        let background: Kinabalu?
        let agents: [Phase: Int]
        let providers: [Provider]
        let meeting: MeetingSlot?
        let meetingTime: String?
    }

    private var lastFrame: FrameKey?
    private var lastImage: Frame?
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
    func frame(_ dashboard: Dashboard, at now: Date, animated: Bool = false) -> Frame? {
        let localSeconds = Int(now.timeIntervalSince1970) + TimeZone.current.secondsFromGMT(for: now)
        let key = FrameKey(animated: animated, minute: localSeconds / 60,
                           background: dashboard.background, agents: dashboard.agentCounts,
                           providers: dashboard.activeProviders(at: now), meeting: dashboard.meeting,
                           meetingTime: dashboard.meeting?.timeLabel(at: now))
        guard key != lastFrame, let primary = dashboard.lossless(clock: now) else { return nil }
        let alternate = animated ? dashboard.lossless(clock: now, alternate: true) : nil
        guard !animated || alternate != nil else { return nil }
        let frame = Frame(primary: primary, alternate: alternate)
        lastFrame = key
        guard frame != lastImage else { return nil }
        lastImage = frame
        return frame
    }
}
