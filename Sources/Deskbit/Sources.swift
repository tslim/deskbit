import Foundation

struct CalendarSettings {
    let account: String
    let id: String
    let suggestedAccount: String

    init(account: String, id: String) {
        self.account = account.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        self.id = trimmed.isEmpty ? "primary" : trimmed
        suggestedAccount = self.account
    }

    init(defaults: UserDefaults = .standard) {
        let saved = defaults.string(forKey: "calendarAccount")
        let calendar = defaults.string(forKey: "calendarID") ?? "primary"
        // The old field identified a calendar, not necessarily its authorized reader.
        if saved == nil, Self.isEmail(calendar), !calendar.hasSuffix(".calendar.google.com") {
            account = ""
            id = "primary"
            suggestedAccount = calendar
        } else {
            account = saved ?? ""
            id = calendar.isEmpty ? "primary" : calendar
            suggestedAccount = account
        }
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(account, forKey: "calendarAccount")
        defaults.set(id, forKey: "calendarID")
    }

    private static func isEmail(_ value: String) -> Bool {
        !value.hasPrefix("-") && value.range(of: #"^[^\s,@]+@[^\s,@]+\.[^\s,@]+\z"#,
                                              options: .regularExpression) != nil
    }

    var arguments: [String]? {
        guard Self.isEmail(account), !id.hasPrefix("-"), !id.contains(",") else { return nil }
        return ["calendar", "events", id, "--account=\(account)", "--from", "now", "--days", "7",
                "--max", "100", "--readonly", "--no-input", "--json", "--event-types", "default"]
    }
}

enum Sources {
    private static func output(_ tool: String, _ args: [String], env: [String: String] = [:]) -> Data {
        let process = Process()
        let paths = ["/opt/homebrew/bin", "/usr/local/bin"] + (ProcessInfo.processInfo.environment["PATH"] ?? "").components(separatedBy: ":")
        guard let path = paths.filter({ $0.hasPrefix("/") }).map({ $0 + "/" + tool })
            .first(where: FileManager.default.isExecutableFile(atPath:)) else { return Data() }
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        var environment = ProcessInfo.processInfo.environment
        if tool == "gog" {
            environment.removeValue(forKey: "GOG_CLIENT")
            environment.removeValue(forKey: "GOG_ACCESS_TOKEN")
        }
        process.environment = environment.merging(env) { _, new in new }
        // CodexBar may report a valid provider and a failure in the same response.
        return CommandOutput.read(process, allowPartial: tool == "codexbar")
    }

    static func usage() async -> [Provider] {
        await Task.detached(priority: .utility) {
            let common = ["--provider", "both", "--json", "--no-color"]
            let quotas = output("codexbar", ["usage", "--source", "oauth", "--no-credits"] + common)
            let costs = output("codexbar", ["cost", "--days", "1"] + common)
            return Readings.providers(usage: quotas, costs: costs, now: Date())
        }.value
    }

    static func calendar(_ settings: CalendarSettings) async -> [Meeting]? {
        guard let args = settings.arguments else { return nil }
        return await Task.detached(priority: .utility) {
            let data = output("gog", args, env: ["GOG_ACCOUNT": settings.account])
            return Readings.meetings(data, now: Date())
        }.value
    }
}
