@main
enum Checks {
    static func main() async throws {
        try AutoLaunchCheck.run()
        ShakeMotionCheck.run()
        ShakeCheck.run()
        var launches = LaunchRule()
        precondition(!launches.started("com.openai.chat", pid: 5))
        precondition(!launches.started(LaunchRule.orb, pid: 6))
        precondition(!launches.started(nil, pid: 7))
        precondition(launches.started("com.openai.codex", pid: 8))
        // A second notification for the same launch must not undo a manual quit.
        precondition(!launches.started("com.openai.codex", pid: 8))
        launches.stopped(LaunchRule.orb, pid: 6)
        precondition(!launches.started("com.openai.codex", pid: 8))
        launches.stopped("com.openai.codex", pid: 8)
        precondition(launches.started("com.openai.codex", pid: 8))
        precondition(launches.started("com.openai.codex", pid: 9))
        print("Codex startup, repeated notifications, manual quit and restart verified.")
        try await LinkCheck.run()
        try MotionCheck.run()
        try WorkCaptionCheck.run()
        try StatusLightCheck.run()
        try WishCheck.run()
        try ClassicCheck.run()
        try MetalCheck.run()
    }
}
