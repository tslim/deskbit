import Combine
import Foundation

@MainActor
final class Monitor: ObservableObject {
    let link = MiniToo()
    @Published private(set) var dashboard = Dashboard()
    @Published private(set) var refreshing = false
    @Published private(set) var updated: Date?
    @Published private(set) var calendarStatus = "Calendar off"
    private var meetings: [Meeting] = []
    private var timer: Timer?
    private var watcher: AgentWatcher?
    private var lastScan = Date.distantPast

    init() {
        link.onLiveReady = { [weak self] in self?.tick() }
        link.resumeLiveIfNeeded()
        tick()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick(periodic: true) }
        }
    }

    private func tick(periodic: Bool = false) {
        let now = Date()
        if watcher?.active != true {
            watcher = AgentWatcher(agents: .local) { [weak self] in self?.tick() }
            lastScan = .distantPast
        }
        if !periodic || abs(now.timeIntervalSince(lastScan)) >= 60 {
            let agents = Agents.local.read(now: now)
            if agents != dashboard.agents { dashboard.agents = agents }
            lastScan = now
        }
        let next = MeetingSlot(meetings, after: now)
        if dashboard.meeting != next { dashboard.meeting = next }
        link.updateLive(dashboard, at: now)
        if !refreshing && (updated.map { now.timeIntervalSince($0) >= 300 ||
            !Calendar.current.isDate($0, inSameDayAs: now) } ?? true) {
            refresh()
        }
    }

    func saveCalendar(_ calendar: CalendarSettings) {
        calendar.save()
        meetings = []
        dashboard.meeting = nil
        link.updateLive(dashboard, at: Date())
        calendarStatus = calendar.account.isEmpty ? "Calendar off" : "Checking calendar…"
        refresh()
    }

    func refresh() {
        guard !refreshing else { return }
        refreshing = true
        let calendar = CalendarSettings()
        Task {
            async let usage = Sources.usage()
            async let events = Sources.calendar(calendar)
            let (providers, fetched) = await (usage, events)
            if providers != dashboard.providers { dashboard.providers = providers }
            meetings = fetched ?? []
            if calendar.account.isEmpty {
                calendarStatus = calendar.suggestedAccount.isEmpty ? "Calendar off" : "Confirm your Google account in Settings"
            } else {
                calendarStatus = fetched == nil ? "Check Google Calendar access" : "No upcoming meetings"
            }
            updated = Date()
            refreshing = false
            tick()
        }
    }
}
