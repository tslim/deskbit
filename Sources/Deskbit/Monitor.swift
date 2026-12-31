import Combine
import Foundation

struct RefreshSchedule {
    enum Scope { case usage, all }

    private var lastUsage: Date?
    private var lastCalendar: Date?

    func next(at now: Date) -> Scope? {
        guard let lastCalendar, now >= lastCalendar,
              Calendar.current.isDate(lastCalendar, inSameDayAs: now),
              now.timeIntervalSince(lastCalendar) < 300 else { return .all }
        guard let lastUsage, now >= lastUsage, now.timeIntervalSince(lastUsage) < 60 else { return .usage }
        return nil
    }

    mutating func started(_ scope: Scope, at now: Date) {
        lastUsage = now
        if scope == .all { lastCalendar = now }
    }
}

@MainActor
final class Monitor: ObservableObject {
    let link = MiniToo()
    private let widget = WidgetPublisher()
    @Published private(set) var dashboard = Dashboard(background: Kinabalu.savedBackground, landscape: .saved())
    var liveDashboard: Dashboard {
        clockOnly ? Dashboard(background: background, landscape: landscape) : dashboard
    }

    var landscape: Landscape {
        get { dashboard.landscape }
        set {
            dashboard.landscape = newValue
            newValue.save()
            updateDisplays(at: Date())
        }
    }

    var background: Kinabalu? {
        get { dashboard.background }
        set {
            dashboard.background = newValue
            Kinabalu.savedBackground = newValue
            updateDisplays(at: Date())
        }
    }

    @Published var clockOnly = UserDefaults.standard.bool(forKey: "clockOnly") {
        didSet {
            UserDefaults.standard.set(clockOnly, forKey: "clockOnly")
            updateDisplays(at: Date())
        }
    }
    @Published var animated = UserDefaults.standard.object(forKey: "animateDashboard") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(animated, forKey: "animateDashboard")
            link.updateLive(liveDashboard, at: Date(), animated: animated, clockOnly: clockOnly)
        }
    }
    @Published private var refreshTask: Task<Void, Never>?
    var refreshing: Bool { refreshTask != nil }
    @Published private(set) var updated: Date?
    @Published private(set) var calendarIssue: String?
    private var meetings: [Meeting] = []
    private var timer: Timer?
    private var watcher: AgentWatcher?
    private var lastScan = Date.distantPast
    private var schedule = RefreshSchedule()
    private var providerSeen: [String: Date] = [:]

    init() {
        link.onLiveReady = { [weak self] in self?.tick() }
        SystemPower.shared.observe(self)
        link.resumeLiveIfNeeded()
        tick()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick(periodic: true) }
        }
    }

    func wake() {
        guard link.sleeping else { return }
        refreshTask?.cancel()
        refreshTask = nil
        schedule = RefreshSchedule()
        meetings = []
        dashboard.meeting = nil
        dashboard.providers = []
        providerSeen = [:]
        updated = nil
        link.wake()
        tick()
    }

    private func tick(periodic: Bool = false) {
        guard !link.sleeping else { return }
        let now = Date()
        if watcher?.active != true {
            watcher = AgentWatcher(agents: .local) { [weak self] in self?.tick() }
            lastScan = .distantPast
        }
        if !periodic || abs(now.timeIntervalSince(lastScan)) >= 60 {
            let agents = Agents.local.read(now: now)
            watcher?.track(agents)
            if agents != dashboard.agents { dashboard.agents = agents }
            lastScan = now
        }
        let next = MeetingSlot(meetings, at: now)
        if dashboard.meeting != next { dashboard.meeting = next }
        updateDisplays(at: now)
        if let scope = schedule.next(at: now) { refresh(scope) }
    }

    private func updateDisplays(at now: Date) {
        let view = liveDashboard
        link.updateLive(view, at: now, animated: animated, clockOnly: clockOnly)
        let content = WidgetSnapshot.Content(dashboard: view, at: now)
        Task { await widget.publish(content, at: now) }
    }

    func saveCalendar(_ calendar: CalendarSettings) {
        calendar.save()
        meetings = []
        dashboard.meeting = nil
        updateDisplays(at: Date())
        calendarIssue = nil
        refresh()
    }

    func refresh(_ scope: RefreshSchedule.Scope = .all) {
        guard !refreshing, !link.sleeping else { return }
        schedule.started(scope, at: Date())
        refreshTask = Task {
            async let usage = Sources.usage()
            if scope == .all {
                let calendar = CalendarSettings()
                let fetched = await Sources.calendar(calendar)
                guard !Task.isCancelled else { return }
                meetings = fetched ?? []
                if calendar.account.isEmpty {
                    calendarIssue = calendar.suggestedAccount.isEmpty ? nil : "Confirm your Google account in Settings"
                } else {
                    calendarIssue = fetched == nil ? "Check Google Calendar access" : nil
                }
            }
            let fetched = await usage
            guard !Task.isCancelled else { return }
            let merged = Readings.merging(previous: dashboard.providers, next: fetched,
                                          seen: providerSeen, now: Date())
            providerSeen = merged.seen
            if merged.providers != dashboard.providers { dashboard.providers = merged.providers }
            updated = Date()
            refreshTask = nil
            tick()
        }
    }
}
