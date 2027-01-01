/// React to an application launch, never to a focus change or to Eightball quitting.
struct LaunchRule {
    static let client = "com.openai.codex"
    static let orb = "local.eightball.codex"
    private var seen = Set<Int32>()

    static func shouldQuit(after bundle: String?, paired: Bool, anotherClientOpen: Bool) -> Bool {
        bundle == client && paired && !anotherClientOpen
    }

    mutating func started(_ bundle: String?, pid: Int32) -> Bool {
        guard bundle == Self.client, pid > 0 else { return false }
        return seen.insert(pid).inserted
    }

    mutating func stopped(_ bundle: String?, pid: Int32) {
        if bundle == Self.client { seen.remove(pid) }
    }
}
