import SwiftUI

@main
struct DeskbitApp: App {
    @StateObject private var monitor = Monitor()

    init() {
        let args = CommandLine.arguments
        if args.count == 2 && args[1] == "--install-pi-extension" {
            Self.install(PiExtension.global, name: "Pi", hint: "Run /reload in open Pi sessions.")
        }
        if args.count == 2 && args[1] == "--install-superego-extension" {
            Self.install(SuperegoExtension.global, name: "Superego",
                         hint: "Loads on the next turn, or run superego extension reload.")
        }
        if args.count == 2 && args[1] == "--install-cursor-extension" {
            Self.install(CursorExtension.global, name: "Cursor",
                         hint: "Cursor reloads ~/.cursor/hooks.json automatically.")
        }
        if args.dropFirst().first == "--login-item" {
            do {
                switch args.dropFirst(2).first {
                case "enable": try LoginItem.setEnabled(true)
                case "disable": try LoginItem.setEnabled(false)
                case "status": break
                default:
                    FileHandle.standardError.write(Data("Usage: Deskbit --login-item enable|disable|status\n".utf8))
                    exit(2)
                }
                print(LoginItem.statusText)
                exit(0)
            } catch {
                FileHandle.standardError.write(Data("Login item: \(error.localizedDescription)\n".utf8))
                exit(1)
            }
        }
        if args.count == 3 && args[1] == "--preview" {
            Task { @MainActor in
                async let events = Sources.calendar(CalendarSettings())
                let panel = Dashboard(providers: await Sources.usage(), agents: Agents.local.read(),
                                      meeting: MeetingSlot(await events ?? [], at: Date()),
                                      background: Kinabalu.savedBackground, landscape: .saved())
                let url = URL(fileURLWithPath: args[2])
                guard let png = panel.render(previewTime: Date()).representation(using: .png, properties: [:]),
                      (try? png.write(to: url, options: .withoutOverwriting)) != nil else {
                    FileHandle.standardError.write(Data("Choose a new, writable PNG path.\n".utf8))
                    exit(1)
                }
                print("Rendered \(panel.providers.count) verified providers.")
                exit(0)
            }
            RunLoop.main.run()
        }
        if args.dropFirst().first == "--agent" {
            guard args.count == 4, (try? Agents.local.update(args[2], args[3])) != nil else {
                FileHandle.standardError.write(Data("Usage: Deskbit --agent NAME running|waiting|blocked|failed|clear\n".utf8))
                exit(2)
            }
            exit(0)
        }
    }

    private static func install(_ installer: any ExtensionInstaller, name: String, hint: String) -> Never {
        do {
            try installer.install()
            print("Installed \(installer.destination.path). \(hint)")
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("\(name) extension: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    var body: some Scene {
        MenuBarExtra {
            Panel(monitor: monitor, link: monitor.link)
        } label: {
            let pending = monitor.dashboard.attention
            let icon = monitor.dashboard.menuIcon
            Image(nsImage: icon.image).accessibilityLabel("Deskbit")
            if pending > 0 { Text("\(pending)") }
            else if !monitor.dashboard.agents.isEmpty { Text("\(monitor.dashboard.agents.count)") }
        }
        .menuBarExtraStyle(.window)
    }
}
