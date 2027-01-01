import AppKit
import ServiceManagement

@MainActor
protocol LoginItemService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItemService {}

@MainActor
struct AutoLaunch {
    static let shared = AutoLaunch(
        service: SMAppService.loginItem(identifier: "local.eightball.codex.launcher"),
        defaults: .standard
    )
    let service: any LoginItemService
    let defaults: UserDefaults
    private static let configured = "launchWithCodexConfigured"

    var enabled: Bool { service.status == .enabled }
    var needsApproval: Bool { service.status == .requiresApproval }

    // One default per user, not per build. macOS owns the actual on/off state.
    func applyFirstLaunchDefault() {
        guard !defaults.bool(forKey: Self.configured) else { return }
        do {
            try setEnabled(true)
        } catch {
            // The orb still works if macOS denies registration. Leave retries to the user.
            NSLog("Eightball Launcher: %@", error.localizedDescription)
        }
    }

    func setEnabled(_ value: Bool) throws {
        // This also covers a command-line opt-out before the first GUI launch.
        defaults.set(true, forKey: Self.configured)
        if value {
            // A freshly copied login item can report .notFound before its first registration.
            switch service.status {
            case .notRegistered, .notFound: try service.register()
            default: break
            }
        } else if enabled || needsApproval {
            try service.unregister()
        }
    }

    func toggle() {
        do {
            try setEnabled(!enabled)
            if needsApproval { SMAppService.openSystemSettingsLoginItems() }
        } catch {
            if needsApproval {
                SMAppService.openSystemSettingsLoginItems()
            } else {
                NSAlert(error: error).runModal()
            }
        }
    }

    // A local installer can request this setting explicitly without opening the orb.
    func configureIfRequested(_ args: [String]) {
        guard args.first == "--launch-with-codex" else { return }
        guard args.count == 2, ["enable", "disable", "status"].contains(args[1]) else {
            print("Usage: Eightball --launch-with-codex enable|disable|status")
            exit(2)
        }
        let action = args[1]
        do {
            if action != "status" { try setEnabled(action == "enable") }
        } catch {
            if !needsApproval {
                print("Eightball Launcher: \(error.localizedDescription)")
                exit(1)
            }
        }
        switch service.status {
        case .enabled: print("Launch with Codex is enabled.")
        case .notRegistered, .notFound: print("Launch with Codex is off.")
        case .requiresApproval:
            print("Allow Eightball Launcher in System Settings → General → Login Items.")
            exit(3)
        default:
            print("Eightball Launcher is unavailable.")
            exit(1)
        }
        exit(action == "status" || enabled == (action == "enable") ? 0 : 1)
    }
}
