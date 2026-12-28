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
        let clockOnly: Bool
        let minute: Int
        let scene: Scenery
        var agents: [Phase: Int]
        let providers: [Provider]
        let meeting: MeetingSlot?
        let meetingTime: String?
    }

    private var lastFrame: FrameKey?
    private var lastImage: Frame?
    private var retryAt: Date?
    private var agentWindow: (until: ContinuousClock.Instant, reverted: Bool)?
    private var restUntil: ContinuousClock.Instant?
    private(set) var recheckAt: ContinuousClock.Instant?

    func accepts(_ device: UUID) -> Bool {
        target == nil || target == device
    }

    func disconnected(at now: Date) {
        lastFrame = nil
        lastImage = nil
        agentWindow = nil
        restUntil = nil
        recheckAt = nil
        retryAt = now.addingTimeInterval(15)
    }

    func canRetry(at now: Date) -> Bool {
        guard let retryAt else { return false }
        return now >= retryAt
    }

    func acknowledged(at instant: ContinuousClock.Instant = .now) {
        restUntil = instant + .seconds(1)
    }

    func observeAgents(_ counts: [Phase: Int], at instant: ContinuousClock.Instant = .now) {
        guard let lastFrame else { return }
        // A brief return to the displayed counts cancels the recheck, not the window.
        if counts == lastFrame.agents {
            agentWindow?.reverted = true
        } else if let window = agentWindow, !window.reverted || instant < window.until {
            agentWindow?.reverted = false
        } else {
            agentWindow = (instant + .milliseconds(750), false)
        }
    }

    @MainActor
    func frame(_ dashboard: Dashboard, at now: Date, animated: Bool = false, clockOnly: Bool = false,
               instant: ContinuousClock.Instant = .now) -> Frame? {
        let localSeconds = Int(now.timeIntervalSince1970) + TimeZone.current.secondsFromGMT(for: now)
        let key = FrameKey(animated: animated, clockOnly: clockOnly, minute: localSeconds / 60,
                           scene: dashboard.scene(at: now), agents: dashboard.agentCounts,
                           providers: dashboard.activeProviders(at: now), meeting: dashboard.meeting,
                           meetingTime: dashboard.meeting?.timeLabel(at: now))
        recheckAt = nil
        observeAgents(key.agents, at: instant)
        if var previous = lastFrame {
            guard key != previous else { return nil }
            // Clock, scene and other changes can carry the latest counts without waiting for the burst.
            previous.agents = key.agents
            let coalesceUntil = previous == key ? agentWindow?.until : nil
            let ready = max(restUntil ?? instant, coalesceUntil ?? instant)
            if ready > instant {
                recheckAt = ready
                return nil
            }
        }
        guard let primary = dashboard.lossless(clock: now) else { return nil }
        let alternate = animated ? dashboard.lossless(clock: now, alternate: true) : nil
        guard !animated || alternate != nil else { return nil }
        let frame = Frame(primary: primary, alternate: alternate)
        lastFrame = key
        agentWindow = nil
        guard frame != lastImage else { return nil }
        lastImage = frame
        return frame
    }
}
