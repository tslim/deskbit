import SwiftUI
import ServiceManagement

struct Panel: View {
    @ObservedObject var monitor: Monitor
    @ObservedObject var link: MiniToo
    @AppStorage("nativeClockID") private var clock = "848"
    @StateObject private var panel = PanelState()

    private final class PanelState: ObservableObject {
        @Published var account = ""
        @Published var calendarID = ""
        @Published var settings = false
        @Published var loginStatus = SMAppService.mainApp.status
        @Published var loginError = ""
        @Published var piStatus = PiExtension.global.status
        @Published var piError = ""
        @Published var confirmedClock: Int?
        @Published var failure = ""
    }

    private var clockID: Int? {
        guard let n = Int(clock), (1...Int(Int32.max)).contains(n) else { return nil }
        return n
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Deskbit").font(.headline)
                Spacer()
                if monitor.refreshing { ProgressView().controlSize(.small) }
                else if let updated = monitor.updated { Text("Updated \(updated, style: .time)").foregroundStyle(.secondary) }
                Button { monitor.refresh() } label: { Image(systemName: "arrow.clockwise") }
                    .disabled(monitor.refreshing).help("Refresh data")
            }
            if panel.settings {
                configuration
            } else {
                let dashboard = monitor.dashboard
                let preview = monitor.liveDashboard
                let interval = monitor.animated ? 0.5 : 60.0
                TimelineView(.periodic(from: Date(timeIntervalSinceReferenceDate: 0), by: interval)) { context in
                    let alternate = monitor.animated && context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1) >= 0.5
                    let bitmap = preview.render(previewTime: context.date, alternate: alternate)
                    Image(nsImage: NSImage(cgImage: bitmap.cgImage!, size: NSSize(width: 160, height: 128)))
                        .interpolation(.none).resizable().frame(width: 320, height: 256)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .help("Live dashboard uses your Mac’s date and time.")
                if dashboard.providers.isEmpty {
                    Text(monitor.refreshing ? "Checking CodexBar…" : "No verified weekly usage")
                } else {
                    Text("Weekly limit used · Today’s API estimate in USD").font(.caption).foregroundStyle(.secondary)
                    ForEach(dashboard.providers, id: \.id) { provider in
                        HStack {
                            Text(provider.id.capitalized).bold()
                            Text("\(provider.percent)%")
                            Spacer()
                            if let reset = provider.reset { Text("Resets \(reset.formatted(.dateTime.weekday().hour().minute()))") }
                        }
                    }
                }
                if let event = dashboard.meeting {
                    ForEach(event.titles.indices, id: \.self) { index in
                        Label(event.titles[index], systemImage: "calendar")
                            .lineLimit(1).help(event.titles[index])
                    }
                    Text("\(event.start.formatted(date: .abbreviated, time: .omitted)) · \(event.startTime)")
                } else {
                    Text(monitor.calendarStatus).foregroundStyle(.secondary)
                }
                if !dashboard.agents.isEmpty {
                    ScrollView {
                        ForEach(dashboard.agents) { agent in
                            HStack {
                                Text(agent.id).lineLimit(1)
                                Spacer()
                                Text(agent.phase.rawValue.capitalized)
                                if agent.phase == .failed {
                                    Button("Dismiss") {
                                        do { try Agents.local.update(agent.id, "clear") }
                                        catch { panel.failure = "Cannot dismiss session." }
                                    }
                                }
                            }
                        }
                    }.frame(height: CGFloat(min(3, dashboard.agents.count) * 28))
                }
                Divider()
                Toggle("Live dashboard", isOn: Binding(
                    get: { link.isLive },
                    set: { enabled in
                        if enabled { link.start(.live) } else { link.stopLive() }
                    }
                )).toggleStyle(.switch).disabled(link.busy && !link.isLive)
                Text(link.status).font(.callout).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Send snapshot") { sendDashboard() }
                    Button("Find MiniToo") { link.start(.find) }
                        .help("Check the display connection without changing the clock.")
                }.disabled(link.busy || link.isLive)
                Text("Live reconnects to this MiniToo when Deskbit opens. Turn it off to stop automatic updates.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if !panel.failure.isEmpty { Text(panel.failure).foregroundStyle(.red) }
            Divider()
            HStack {
                Button(panel.settings ? "Back" : "Settings…") {
                    if !panel.settings {
                        let calendar = CalendarSettings()
                        panel.account = calendar.suggestedAccount
                        panel.calendarID = calendar.id
                    }
                    panel.settings.toggle()
                }.disabled(link.busy && !link.isLive)
                Spacer()
                Button("Quit Deskbit") { NSApp.terminate(nil) }.disabled(link.busy && !link.isLive)
            }
        }.padding(14).frame(width: 348)
    }

    private func sendDashboard(returnTo clock: Int? = nil) {
        guard let image = monitor.dashboard.lossless() else {
            panel.failure = "Could not create the dashboard image."
            return
        }
        panel.failure = ""
        link.start(.dashboard(image, returnTo: clock))
    }

    private var piHint: String {
        switch panel.piStatus {
        case .missing: return "Share agent status from all local Pi projects with Deskbit."
        case .installed: return "Run /reload in existing Pi sessions to load the extension."
        case .conflict: return "Deskbit will not overwrite an existing extension in ~/.pi/agent/extensions."
        }
    }

    private var configuration: some View {
        let calendar = CalendarSettings(account: panel.account, id: panel.calendarID)
        let invalid = !calendar.account.isEmpty && calendar.arguments == nil
        return VStack(alignment: .leading, spacing: 12) {
            Toggle("Launch at Login", isOn: Binding(
                get: { panel.loginStatus == .enabled },
                set: { enabled in
                    panel.loginError = ""
                    do { try LoginItem.setEnabled(enabled) }
                    catch { panel.loginError = error.localizedDescription }
                    panel.loginStatus = SMAppService.mainApp.status
                }
            ))
            .onAppear {
                panel.loginStatus = SMAppService.mainApp.status
                panel.piStatus = PiExtension.global.status
                panel.piError = ""
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                panel.loginStatus = SMAppService.mainApp.status
                panel.piStatus = PiExtension.global.status
            }
            if panel.loginStatus == .requiresApproval {
                Button("Allow Deskbit in Login Items…") { SMAppService.openSystemSettingsLoginItems() }
            }
            if !panel.loginError.isEmpty {
                Text(panel.loginError).font(.caption).foregroundStyle(.red)
            }
            Divider()
            HStack {
                Text("Pi extension").bold()
                Spacer()
                switch panel.piStatus {
                case .missing:
                    Button("Install Pi extension") {
                        panel.piError = ""
                        do { try PiExtension.global.install() }
                        catch { panel.piError = error.localizedDescription }
                        panel.piStatus = PiExtension.global.status
                    }
                case .installed:
                    Label("Installed", systemImage: "checkmark.circle")
                case .conflict:
                    Text("Existing file").foregroundStyle(.secondary)
                }
            }
            Text(piHint).font(.caption).fixedSize(horizontal: false, vertical: true)
            if !panel.piError.isEmpty {
                Text(panel.piError).font(.caption).foregroundStyle(.red)
            }
            Divider()
            Picker("Live view", selection: $monitor.clockOnly) {
                Text("Dashboard").tag(false)
                Text("Clock and date").tag(true)
            }.pickerStyle(.segmented)
            Toggle("Animate dashboard", isOn: $monitor.animated)
                .help("Animate the live view and the landscape during sleep.")
            Text("When your Mac sleeps, Deskbit tries to show the landscape without the time or data.")
                .font(.caption).fixedSize(horizontal: false, vertical: true)
            DisclosureGroup("Native clock and timed preview") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Set clock changes the face. Only use a known clock ID. Preview requests that face after 10 seconds.")
                        .font(.caption).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        TextField("Clock ID", text: $clock)
                            .onChange(of: clock) { panel.confirmedClock = nil }
                        Button("Set clock") {
                            if let id = clockID {
                                panel.confirmedClock = nil
                                link.start(.clock(id))
                            }
                        }.disabled(clockID == nil)
                    }
                    Toggle("This is the clock I want", isOn: Binding(
                        get: { panel.confirmedClock != nil && panel.confirmedClock == clockID },
                        set: { panel.confirmedClock = $0 ? clockID : nil }
                    )).disabled(clockID == nil || link.testedClock != clockID)
                    Button("Preview for 10 seconds") {
                        if let id = clockID { sendDashboard(returnTo: id) }
                    }.disabled(panel.confirmedClock == nil || panel.confirmedClock != clockID)
                    Text(link.status).font(.caption).fixedSize(horizontal: false, vertical: true)
                }
            }.disabled(link.busy || link.isLive)
            Divider()
            Text("Google Calendar").bold()
            Text("Google account").font(.caption)
            TextField("Email registered with gog", text: $panel.account)
            Text("Calendar ID").font(.caption)
            TextField("primary", text: $panel.calendarID)
            Text("Use primary for this account or enter a shared calendar ID. Clear the account to turn off Calendar.")
                .font(.caption).fixedSize(horizontal: false, vertical: true)
            if invalid {
                Text("Enter one email and one calendar ID.").font(.caption).foregroundStyle(.red)
            }
            Button("Save calendar") {
                monitor.saveCalendar(calendar)
                panel.settings = false
            }.disabled(monitor.refreshing || invalid)
        }
    }
}
