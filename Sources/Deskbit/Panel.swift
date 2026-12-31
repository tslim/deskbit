import SwiftUI
import ServiceManagement

struct Panel: View {
    @ObservedObject var monitor: Monitor
    @ObservedObject var link: MiniToo
    @StateObject private var panel = PanelState()

    private enum SettingsTab: String, CaseIterable {
        case general = "General"
        case display = "Display"
        case calendar = "Calendar"
    }

    private final class PanelState: ObservableObject {
        @Published var tab = SettingsTab.general
        @Published var account = ""
        @Published var calendarID = ""
        @Published var settings = false
        @Published var loginStatus = SMAppService.mainApp.status
        @Published var loginError = ""
        @Published var failure = ""
        @Published var battery: MiniTooBattery?
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header.frame(height: 22)
            if panel.settings {
                Picker("Settings", selection: $panel.tab) {
                    ForEach(SettingsTab.allCases, id: \.self) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: .infinity)
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        switch panel.tab {
                        case .general: generalSettings
                        case .display: displaySettings
                        case .calendar: calendarSettings
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(3)
                }
                .id(panel.tab)
                .scrollBounceBehavior(.basedOnSize)
            } else {
                dashboard
            }
        }
        .frame(width: 320, height: 322, alignment: .topLeading)
        .padding(14)
    }

    private var header: some View {
        HStack {
            Text(panel.settings ? "Settings" : "Deskbit").font(.headline)
            Spacer()
            if !panel.settings {
                if let battery = panel.battery { batteryIndicator(battery) }
                if monitor.refreshing { ProgressView().controlSize(.small) }
                Button("Refresh data", systemImage: "arrow.clockwise") { monitor.refresh() }
                    .disabled(monitor.refreshing)
                    .help(monitor.updated.map { Text("Refresh data · Last checked \($0, style: .time)") } ?? Text("Refresh data"))
                    .task(id: monitor.updated) {
                        let reading = await MiniTooBattery.read()
                        if !Task.isCancelled { panel.battery = reading }
                    }
                    .onDisappear { panel.battery = nil }
            }
            Button(panel.settings ? "Back" : "Settings", systemImage: panel.settings ? "chevron.left" : "gearshape") {
                if !panel.settings {
                    let calendar = CalendarSettings()
                    panel.account = calendar.suggestedAccount
                    panel.calendarID = calendar.id
                }
                panel.settings.toggle()
            }
            .disabled(link.busy && !link.isLive)
            .help(panel.settings ? "Back to dashboard" : "Settings")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
    }

    private func batteryIndicator(_ battery: MiniTooBattery) -> some View {
        let percent = battery.percent
        let color: Color = percent < 20 ? .red : (percent <= 50 ? .orange : .green)
        let level = ((percent + 12) / 25) * 25
        let symbol = battery.charging ? "battery.100percent.bolt" : "battery.\(level)percent"
        let label = "MiniToo battery: \(percent)%" + (battery.charging ? " · Charging" : "")
        return HStack(spacing: 4) {
            Image(systemName: symbol).foregroundStyle(color)
            Text("\(percent)%").monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .help(label)
    }

    private var dashboard: some View {
        let preview = monitor.liveDashboard
        let interval = monitor.animated ? 0.5 : 60.0
        let failures = monitor.dashboard.agents.filter { $0.phase == .failed }
        return ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                TimelineView(.periodic(from: Date(timeIntervalSinceReferenceDate: 0), by: interval)) { context in
                    let alternate = monitor.animated && context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1) >= 0.5
                    let bitmap = preview.render(previewTime: context.date, alternate: alternate)
                    Image(nsImage: NSImage(cgImage: bitmap.cgImage!, size: NSSize(width: 160, height: 128)))
                        .interpolation(.none).resizable().frame(width: 320, height: 256)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .help("Each bar shows weekly usage. The countdown shows the time until that limit resets.")
                if let issue = monitor.calendarIssue {
                    statusRow(DisplayStatus(.warning, issue))
                }
                ForEach(failures) { agent in
                    HStack {
                        statusRow(DisplayStatus(.error, agent.id)).lineLimit(1)
                        Spacer()
                        Button("Dismiss") {
                            do {
                                try Agents.local.dismiss(agent)
                                panel.failure = ""
                            } catch { panel.failure = "Cannot dismiss session." }
                        }
                    }
                }
                if !panel.failure.isEmpty { statusRow(DisplayStatus(.error, panel.failure)) }
                HStack {
                    statusRow(link.status)
                    if !link.isLive {
                        Spacer()
                        Button("Find MiniToo") { link.start(.find) }
                            .disabled(link.busy)
                            .help("Check the display connection without changing the screen.")
                    }
                }.frame(minHeight: 30)
            }
        }.scrollBounceBehavior(.basedOnSize)
    }

    private func statusRow(_ status: DisplayStatus) -> some View {
        let icon: (name: String, color: Color) = switch status.kind {
        case .idle: ("pause.circle", .secondary)
        case .connecting: ("antenna.radiowaves.left.and.right", .accentColor)
        case .sending: ("arrow.up.circle.fill", .accentColor)
        case .success, .delivered: ("checkmark.circle.fill", .green)
        case .warning: ("exclamationmark.triangle.fill", .orange)
        case .error: ("xmark.circle.fill", .red)
        }
        return HStack(spacing: 6) {
            Image(systemName: icon.name)
                .foregroundStyle(icon.color)
                .frame(width: 16)
                .accessibilityHidden(true)
            Text(status.message).fixedSize(horizontal: false, vertical: true)
            if case .delivered(let seconds) = status.kind {
                Spacer()
                Label(String(format: "%.1f s", seconds), systemImage: "stopwatch")
                    .foregroundStyle(.secondary)
                    .help("Time until the MiniToo acknowledged the update.")
                    .accessibilityLabel(String(format: "Transfer time: %.1f seconds", seconds))
            }
        }
        .font(link.isLive ? .callout : .caption)
        .monospacedDigit()
    }

    private var generalSettings: some View {
        VStack(alignment: .leading, spacing: 12) {
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle(isOn: Binding(
                        get: { panel.loginStatus == .enabled },
                        set: { enabled in
                            panel.loginError = ""
                            do { try LoginItem.setEnabled(enabled) }
                            catch { panel.loginError = error.localizedDescription }
                            panel.loginStatus = SMAppService.mainApp.status
                        }
                    )) {
                        Label("Launch at Login", systemImage: "power")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .toggleStyle(.switch)
                    if panel.loginStatus == .requiresApproval {
                        Button("Allow Deskbit in Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                    }
                    if !panel.loginError.isEmpty { Text(panel.loginError).foregroundStyle(.red) }
                }
                .padding(5)
            }
            ExtensionSettings(title: "Pi extension", icon: Image(systemName: "terminal"), installer: PiExtension.global) { status in
                switch status {
                case .missing: return "Share agent status from all local Pi projects with Deskbit."
                case .installed: return "Run /reload in existing Pi sessions to load the extension."
                case .conflict: return "Deskbit will not overwrite an existing extension in ~/.pi/agent/extensions."
                }
            }
            ExtensionSettings(title: "Superego extension", icon: Self.superegoIcon,
                              installer: SuperegoExtension.global, conflictLabel: "Conflict") { status in
                switch status {
                case .missing: return "Share agent status from local Superego threads."
                case .installed: return "Loads on the next turn, or run superego extension reload."
                case .conflict: return "Deskbit won’t overwrite user-extensions/deskbit."
                }
            }
            ExtensionSettings(title: "Cursor extension", icon: Self.cursorIcon,
                              installer: CursorExtension.global, conflictLabel: "Conflict") { status in
                switch status {
                case .missing: return "Share agent status from local Cursor sessions via hooks."
                case .installed: return "Cursor reloads ~/.cursor/hooks.json automatically."
                case .conflict: return "Deskbit won’t overwrite an existing ~/.cursor/hooks/deskbit.py or invalid hooks.json."
                }
            }
            Divider()
            Button("Quit Deskbit") { NSApp.terminate(nil) }.disabled(link.busy && !link.isLive)
        }
        .onAppear {
            panel.loginStatus = SMAppService.mainApp.status
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            panel.loginStatus = SMAppService.mainApp.status
        }
    }

    private static let superegoIcon: Image = {
        let workspace = NSWorkspace.shared
        guard let app = workspace.urlForApplication(withBundleIdentifier: "com.githubnext.superego") else {
            return Image(systemName: "bubble.left.and.bubble.right")
        }
        return Image(nsImage: workspace.icon(forFile: app.path)).renderingMode(.original).resizable()
    }()

    private static let cursorIcon: Image = {
        let workspace = NSWorkspace.shared
        guard let app = workspace.urlForApplication(withBundleIdentifier: "com.todesktop.230313mzl4w4u92") else {
            return Image(systemName: "cursorarrow.rays")
        }
        return Image(nsImage: workspace.icon(forFile: app.path)).renderingMode(.original).resizable()
    }()

    private struct ExtensionSettings: View {
        let title: String
        let icon: Image
        let installer: any ExtensionInstaller
        var conflictLabel = "Existing file"
        let hint: (ExtensionStatus) -> String
        @StateObject private var state = InstallState()

        private final class InstallState: ObservableObject {
            @Published var status = ExtensionStatus.missing
            @Published var error = ""
        }

        var body: some View {
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label { Text(title) } icon: { icon.frame(width: 18, height: 18) }
                        Spacer()
                        switch state.status {
                        case .missing:
                            Button("Install") {
                                state.error = ""
                                do { try installer.install() }
                                catch { state.error = error.localizedDescription }
                                state.status = installer.status
                            }
                            .accessibilityLabel("Install \(title)")
                        case .installed:
                            Label("Installed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        case .conflict:
                            Text(conflictLabel).foregroundStyle(.secondary)
                        }
                    }
                    Text(hint(state.status)).font(.caption).foregroundStyle(.secondary)
                    if !state.error.isEmpty { Text(state.error).foregroundStyle(.red) }
                }.padding(5)
            }
            .onAppear { state.status = installer.status }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                state.status = installer.status
            }
        }
    }

    @ViewBuilder private var displaySettings: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 6) {
                Toggle(isOn: Binding(
                    get: { link.isLive },
                    set: { enabled in
                        if enabled { link.start(.live) } else { link.stopLive() }
                    }
                )) {
                    Label("Live updates", systemImage: "antenna.radiowaves.left.and.right")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.switch)
                .disabled(link.busy && !link.isLive)
                .help("Deskbit reconnects when it opens. Turn off live updates to forget this display.")
                Text(link.isLive ? link.status.message : "Connect to your MiniToo and keep it up to date.")
                    .font(.caption).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(5)
        }
        GroupBox {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Display mode")
                    Spacer()
                    Picker("Display mode", selection: $monitor.clockOnly) {
                        Text("Dashboard").tag(false)
                        Text("Clock and date").tag(true)
                    }.labelsHidden().fixedSize()
                }
                .help("Dashboard adds usage, agent activity and meetings to the clock and date.")
                HStack {
                    Text("Landscape")
                    Spacer()
                    Picker("Landscape", selection: $monitor.landscape) {
                        Text("Kundasang").tag(Landscape.kundasang)
                        Text("Tanjung Aru").tag(Landscape.tanjungAru)
                    }.labelsHidden().fixedSize()
                }
                HStack {
                    Text("Time of day")
                    Spacer()
                    Picker("Time of day", selection: $monitor.background) {
                        Text("Automatic").tag(nil as Kinabalu?)
                        Text("Sunrise").tag(Kinabalu.sunrise as Kinabalu?)
                        Text("Day").tag(Kinabalu.day as Kinabalu?)
                        Text("Sunset").tag(Kinabalu.sunset as Kinabalu?)
                        Text("Night").tag(Kinabalu.night as Kinabalu?)
                    }.labelsHidden().fixedSize()
                }
                .help("Automatic follows the sun in Kota Kinabalu. Choose a scene to keep it on the MiniToo and widgets.")
                Divider()
                Toggle(isOn: $monitor.animated) {
                    Text("Animate dashboard").frame(maxWidth: .infinity, alignment: .leading)
                }.toggleStyle(.switch)
            }.padding(5)
        }
        Label("On sleep, Deskbit tries to show only the landscape.", systemImage: "moon")
            .font(.caption).foregroundStyle(.secondary)
    }

    private var calendarSettings: some View {
        let calendar = CalendarSettings(account: panel.account, id: panel.calendarID)
        let invalid = !calendar.account.isEmpty && calendar.arguments == nil
        return VStack(alignment: .leading, spacing: 12) {
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Google Calendar", systemImage: "calendar").font(.headline)
                    Text("Google account").font(.caption)
                    TextField("Email registered with gog", text: $panel.account)
                    Text("Calendar ID").font(.caption)
                    TextField("primary", text: $panel.calendarID)
                    Text("Use primary or a shared calendar ID. Clear the account to turn off Calendar.")
                        .font(.caption).foregroundStyle(.secondary)
                }.padding(5)
            }
            if invalid {
                Text("Enter one email and one calendar ID.").font(.caption).foregroundStyle(.red)
            }
            Button("Save calendar") {
                monitor.saveCalendar(calendar)
                panel.settings = false
            }
            .buttonStyle(.borderedProminent)
            .disabled(monitor.refreshing || invalid)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}
