import ServiceManagement

enum LoginItem {
    static func setEnabled(_ enabled: Bool) throws {
        let service = SMAppService.mainApp
        if enabled {
            if service.status != .enabled && service.status != .requiresApproval {
                try service.register()
            }
        } else if service.status == .enabled || service.status == .requiresApproval {
            try service.unregister()
        }
    }

    static var statusText: String {
        switch SMAppService.mainApp.status {
        case .enabled: return "Enabled"
        case .requiresApproval: return "Requires approval in System Settings > General > Login Items"
        case .notRegistered: return "Not registered"
        case .notFound: return "App not found"
        @unknown default: return "Unknown"
        }
    }
}
