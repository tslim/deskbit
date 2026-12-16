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
    @Published private(set) var dashboard = Dashboard()
    var liveDashboard: Dashboard { clockOnly ? Dashboard() : dashboard }

    @Published var clockOnly = UserDefaults.standard.bool(forKey: "clockOnly") {
        didSet {
            UserDefaults.standard.set(clockOnly, forKey: "clockOnly")
            link.updateLive(liveDashboard, at: Date(), animated: animated)
        }
    }
    @Published var animated = UserDefaults.standard.object(forKey: "animateDashboard") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(animated, forKey: "animateDashboard")
            link.updateLive(liveDashboard, at: Date(), animated: animated)
        }
    }
    @Published private var refreshTask: Task<Void, Never>?
    var refreshing: Bool { refreshTask != nil }
    @Published private(set) var updated: Date?
    @Published private(set) var calendarStatus = "Calendar off"
    private var meetings: [Meeting] = []
    private var timer: Timer?
    private var watcher: AgentWatcher?
    private var lastScan = Date.distantPast
    private var schedule = RefreshSchedule()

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
        let next = MeetingSlot(meetings, after: now)
        if dashboard.meeting != next { dashboard.meeting = next }
        link.updateLive(liveDashboard, at: now, animated: animated)
        if let scope = schedule.next(at: now) { refresh(scope) }
    }

    func saveCalendar(_ calendar: CalendarSettings) {
        calendar.save()
        meetings = []
        dashboard.meeting = nil
        link.updateLive(liveDashboard, at: Date(), animated: animated)
        calendarStatus = calendar.account.isEmpty ? "Calendar off" : "Checking calendar…"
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
                    calendarStatus = calendar.suggestedAccount.isEmpty ? "Calendar off" : "Confirm your Google account in Settings"
                } else {
                    calendarStatus = fetched == nil ? "Check Google Calendar access" : "No upcoming meetings"
                }
            }
            let providers = await usage
            guard !Task.isCancelled else { return }
            if providers != dashboard.providers { dashboard.providers = providers }
            updated = Date()
            refreshTask = nil
            tick()
        }
    }
}
