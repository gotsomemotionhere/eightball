import Foundation
import ServiceManagement

@MainActor
private final class TestLoginItem: LoginItemService {
    var status: SMAppService.Status = .notRegistered
    var registrations = 0
    var removals = 0
    var requiresApproval = false

    func register() throws {
        registrations += 1
        status = requiresApproval ? .requiresApproval : .enabled
    }

    func unregister() throws {
        removals += 1
        status = .notRegistered
    }
}

@MainActor
enum AutoLaunchCheck {
    static func run() throws {
        // Isolated preference domain. No registration with macOS during tests.
        let suite = "eightball.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        precondition(MenuLanguage.saved(in: defaults) == .english)
        for language in [MenuLanguage.russian, .english] {
            language.save(in: defaults)
            let display = MenuLanguage.saved(in: defaults)
            precondition(display == language)
            precondition(display("Language") == (language == .english ? "Language" : "Язык"))
            precondition(display("Quit Eightball") == (language == .english ? "Quit Eightball" : "Закрыть шар"))
            for state in OrbState.allCases {
                precondition((display(state.title) == state.title) == (language == .english))
            }
        }
        print("Verified English and Russian menus, persisted choice and 17 status titles.")
        let item = TestLoginItem()
        let app = AutoLaunch(service: item, defaults: defaults)
        app.configureIfRequested([])
        precondition(item.registrations == 0)
        app.applyFirstLaunchDefault()
        precondition(app.enabled && item.registrations == 1)
        try app.setEnabled(false)
        let next = AutoLaunch(service: item, defaults: defaults)
        next.applyFirstLaunchDefault()
        precondition(!next.enabled && item.registrations == 1 && item.removals == 1)
        try next.setEnabled(true)
        precondition(next.enabled && item.registrations == 2)
        item.status = .notRegistered // User removed it in System Settings.
        next.applyFirstLaunchDefault()
        precondition(!next.enabled && item.registrations == 2)

        defaults.removePersistentDomain(forName: suite)
        try app.setEnabled(false) // CLI opt-out before the first app launch.
        app.applyFirstLaunchDefault()
        precondition(!app.enabled && item.registrations == 2)

        for existing in [SMAppService.Status.enabled, .requiresApproval] {
            defaults.removePersistentDomain(forName: suite)
            item.status = existing
            app.applyFirstLaunchDefault()
            precondition(item.status == existing && item.registrations == 2)
        }
        defaults.removePersistentDomain(forName: suite)
        item.status = .notFound
        app.applyFirstLaunchDefault()
        precondition(app.enabled && item.registrations == 3)

        defaults.removePersistentDomain(forName: suite)
        item.status = .notRegistered
        item.requiresApproval = true
        app.applyFirstLaunchDefault()
        app.applyFirstLaunchDefault()
        precondition(app.needsApproval && !app.enabled && item.registrations == 4)
        print("First launch, existing login items, saved opt-outs and macOS approval verified.")
    }
}
