import AppKit

/// A per-user login item. No timer, task reader, or graphics while waiting.
@main
@MainActor
final class Launcher: NSObject, NSApplicationDelegate {
    private var rule = LaunchRule()
    private var opening = false

    static func main() {
        let app = NSApplication.shared
        let launcher = Launcher()
        app.setActivationPolicy(.prohibited)
        app.delegate = launcher
        withExtendedLifetime(launcher) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(started), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(stopped), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        // Codex may have been restored first at login.
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: LaunchRule.client) {
            consider(app)
        }
    }

    @objc private func started(_ event: Notification) {
        if let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
            consider(app)
        }
    }

    @objc private func stopped(_ event: Notification) {
        if let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
            rule.stopped(app.bundleIdentifier, pid: app.processIdentifier)
        }
    }

    private func consider(_ client: NSRunningApplication) {
        guard rule.started(client.bundleIdentifier, pid: client.processIdentifier) else { return }
        Task {
            // Let a registration command or a previous instance finish exiting.
            try await Task.sleep(for: .milliseconds(750))
            guard !client.isTerminated, !opening,
                  NSRunningApplication.runningApplications(withBundleIdentifier: LaunchRule.orb)
                    .allSatisfy({ $0.isTerminated }) else { return }
            // Open only our own enclosing app, even when a second copy exists.
            var url = Bundle.main.bundleURL
            for _ in 0..<4 { url.deleteLastPathComponent() }
            guard Bundle(url: url)?.bundleIdentifier == LaunchRule.orb else { return }
            opening = true
            defer { opening = false }
            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            config.createsNewApplicationInstance = false
            do {
                _ = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
            } catch {
                NSLog("Eightball Launcher could not open Eightball: %@", error.localizedDescription)
            }
        }
    }
}
