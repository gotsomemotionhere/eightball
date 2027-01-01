import AppKit
import Foundation
import SQLite3

extension OrbState {
    fileprivate static func activity(for item: String) -> Self? {
        switch item {
        case "webSearch": .searching
        case "imageGeneration": .painting
        case "imageView": .viewing
        case "subAgentActivity", "collabAgentToolCall": .team
        case "contextCompaction": .packing
        case "sleep": .snooze
        case "commandExecution": .command
        case "mcpToolCall": .tool
        case "fileChange": .coding
        default: nil
        }
    }
}

/// The only signal the renderer receives. IDs stay in memory unless the user pins one.
struct LinkReading: Equatable, Sendable {
    let state: OrbState
    let threadID: String?
    let activeCount: Int
    let detail: String
    var completionID: String?
    var startedAt: Int64?

    static func offline(_ detail: String) -> Self {
        Self(state: .offline, threadID: nil, activeCount: 0, detail: detail)
    }
}

private enum MonitorError: Error { case unavailable, busy, incompatible }

/// One connection per store, owned exclusively by the worker actor. Never hold a
/// transaction or an active statement between samples, even while the UI is paused.
private final class Store {
    private let handle: OpaquePointer
    private let path: String
    private let inode: ino_t
    // Keys are the fixed SQL templates below. No user data is part of a key.
    private var statements = [String: OpaquePointer]()

    init(_ url: URL) throws {
        path = url.path
        guard let id = Self.fileID(path) else { throw MonitorError.unavailable }
        inode = id
        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(path, &db, flags, nil) == SQLITE_OK, let db,
              sqlite3_db_readonly(db, "main") == 1 else {
            sqlite3_close_v2(db)
            throw MonitorError.unavailable
        }
        handle = db
        sqlite3_busy_timeout(db, 35)
    }

    deinit {
        for statement in statements.values { sqlite3_finalize(statement) }
        sqlite3_close_v2(handle)
    }

    static func fileID(_ path: String) -> ino_t? {
        var info = stat()
        return stat(path, &info) == 0 ? info.st_ino : nil
    }
    var stillCurrent: Bool { Self.fileID(path) == inode }

    // Compare only on this connection. Other writers invalidate it even in WAL mode.
    func revision() throws -> Int64 {
        let stmt = try prepared("PRAGMA data_version")
        defer { sqlite3_reset(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { throw MonitorError.unavailable }
        return sqlite3_column_int64(stmt, 0)
    }

    private func prepared(_ sql: String) throws -> OpaquePointer {
        if let cached = statements[sql] { return cached }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw MonitorError.incompatible
        }
        guard sqlite3_stmt_readonly(stmt) == 1 else {
            sqlite3_finalize(stmt)
            throw MonitorError.incompatible
        }
        statements[sql] = stmt
        return stmt
    }

    func rows<T>(_ sql: String, _ values: [String] = [],
                 decode: (OpaquePointer) -> T) throws -> [T] {
        let stmt = try prepared(sql)
        defer {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
        }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (n, value) in values.enumerated() {
            guard sqlite3_bind_text(stmt, Int32(n + 1), value, -1, transient) == SQLITE_OK else {
                throw MonitorError.incompatible
            }
        }
        var results = [T]()
        while true {
            switch sqlite3_step(stmt) {
            case SQLITE_ROW: results.append(decode(stmt))
            case SQLITE_DONE: return results
            case SQLITE_BUSY, SQLITE_LOCKED: throw MonitorError.busy
            default: throw MonitorError.incompatible
            }
        }
    }
}

private func string(_ row: OpaquePointer, _ column: Int32) -> String {
    guard let bytes = sqlite3_column_text(row, column) else { return "" }
    return String(cString: bytes)
}

private struct Turn {
    let thread, id, status: String
    let active: Bool
    let began, end: Int64
    var terminal: OrbState? {
        switch status {
        case "completed": return .completed
        case "interrupted", "cancelled": return .interrupted
        case "failed": return .failed
        default: return nil
        }
    }
}

/// These local indexes are version-specific. Refuse unknown layouts instead of
/// parsing transcripts or calling any Codex API on the user's behalf.
private final class DesktopIndex {
    private let app, state, history: Store
    var current: Bool { app.stillCurrent && state.stillCurrent && history.stillCurrent }

    init(home: URL) throws {
        app = try Store(home.appendingPathComponent("sqlite/codex.db"))
        state = try Store(home.appendingPathComponent("state_5.sqlite"))
        history = try Store(home.appendingPathComponent("thread_history_1.sqlite"))
    }

    // Cache only facts. The actor still applies all deadlines on every poll.
    // Sample revisions before reading so a racing commit causes a refresh.
    private typealias Revision = (app: Int64, history: Int64, pin: String?)
    private var cache: (key: Revision, since: Int64, users: Int64?, active: Set<String>,
                        verified: Set<String>, turns: [Turn])?
    private var actions: (thread: String, id: String, events: [(OrbState?, Int64, Int64)])?

    func candidates(pin: String?, previous: String?, since: Int64) throws -> [Turn]? {
        let key: Revision = try (app.revision(), history.revision(), pin)
        if let cache, key == cache.key, since >= cache.since,
           try cache.users == nil || state.revision() == cache.users { return cache.turns }
        // History updates alone need neither a new active set nor another user lookup.
        let active = if let cache, key.app == cache.key.app {
            cache.active
        } else {
            Set(try app.rows("SELECT DISTINCT thread_id FROM active_chat_turns LIMIT 128") { string($0, 0) })
        }
        var ids = pin.map { Set([$0]) } ?? active
        if pin == nil {
            if let previous { ids.insert(previous) }
            // Catch short turns that began and ended between samples.
            ids.formUnion(try history.rows("""
                SELECT thread_id FROM (
                  SELECT thread_id, completed_at FROM thread_turns ORDER BY rowid DESC LIMIT 32
                ) WHERE completed_at >= CAST(? AS INTEGER)
                """, [String(since)]) { string($0, 0) })
        }
        let users = try ids.isEmpty ? nil : state.revision()
        var verified = cache?.users == users ? (cache?.verified.intersection(ids) ?? []) : []
        for thread in ids where !verified.contains(thread) {
            let user = try state.rows("""
                SELECT 1 FROM threads WHERE id = ? AND archived = 0
                  AND originator = 'Codex Desktop' AND thread_source = 'user'
                """, [thread]) { _ in true }
            if !user.isEmpty { verified.insert(thread) }
        }
        if let pin, !verified.contains(pin) { return nil }
        let result = try verified.flatMap { thread in
            try history.rows("""
                SELECT turn_id, status, started_at, completed_at FROM thread_turns
                WHERE thread_id = ? ORDER BY rollout_ordinal DESC LIMIT 1
                """, [thread]) { row in
                Turn(thread: thread, id: string(row, 0), status: string(row, 1), active: active.contains(thread),
                     began: sqlite3_column_int64(row, 2), end: sqlite3_column_int64(row, 3))
            }
        }
        cache = (key, since, users, active, verified, result)
        actions = nil
        return result
    }

    // Only the type label and timestamps. Never select item_json, messages,
    // error bodies, command lines, tool parameters, titles or project paths.
    func activity(_ turn: Turn, nowMS: Int64) throws -> OrbState {
        if actions?.thread != turn.thread || actions?.id != turn.id {
            let events = try history.rows("""
                SELECT item_type, COALESCE(started_at_ms, created_at_ms), completed_at_ms
                FROM thread_items WHERE thread_id = ? AND turn_id = ?
                ORDER BY rollout_ordinal DESC LIMIT 12
                """, [turn.thread, turn.id]) { row in
                (OrbState.activity(for: string(row, 0)), sqlite3_column_int64(row, 1), sqlite3_column_int64(row, 2))
            }
            actions = (turn.thread, turn.id, events)
        }
        // Short actions retain a readable tail. A missing completion stamp is
        // useful only briefly, since aborted operations can leave one behind.
        var newest: (state: OrbState, stamp: Int64, ongoing: Bool)?
        var specific: (state: OrbState, stamp: Int64)?
        for case let (state?, began, end) in actions?.events ?? [] {
            let ongoing = end <= 0
            let stamp = ongoing ? began : end
            guard stamp > 0, nowMS - stamp >= -1500 else { continue }
            if nowMS - stamp <= (ongoing ? 120_000 : 6000), stamp > (newest?.stamp ?? 0) {
                newest = (state, stamp, ongoing)
            }
            if !ongoing, state != .command, state != .tool, stamp > (specific?.stamp ?? 0) {
                specific = (state, stamp)
            }
        }
        guard let newest else {
            // This is elapsed time only. Never infer sleep or a request for user
            // approval from silence, duration, or a command without an end stamp.
            return turn.began > 0 && nowMS / 1000 - turn.began >= 90 ? .cooking : .working
        }
        // A generic follow-up extends a specific action's tail. A new action wins.
        if !newest.ongoing, let specific, (0..<1800).contains(newest.stamp - specific.stamp) {
            return specific.state
        }
        return newest.state
    }
}

actor DesktopReader {
    private let home: URL
    private var index: DesktopIndex?
    private var previous: LinkReading?
    private var misses = 0
    private var lastLive: (turn: Turn, seenMS: Int64)?
    private static let linger: Int64 = 11

    init(home: URL) { self.home = home }

    func read(pinned: String?, now: Date = Date()) -> LinkReading {
        do {
            if index?.current != true { index = try DesktopIndex(home: home) }
            guard let index else { throw MonitorError.unavailable }
            let reading = try snapshot(index, pinned: pinned, nowMS: Int64(now.timeIntervalSince1970*1000))
            misses = 0
            previous = reading
            return reading
        } catch {
            index = nil
            misses += 1
            if misses < 3, let previous { return previous }
            return .offline("Codex status unavailable")
        }
    }

    private func snapshot(_ db: DesktopIndex, pinned: String?, nowMS: Int64) throws -> LinkReading {
        let now = nowMS / 1000
        guard let candidates = try db.candidates(pin: pinned, previous: previous?.threadID, since: now - Self.linger)
        else { return .offline("Pinned chat unavailable") }
        // Newest user task wins, then active over terminal, then the previous choice.
        func rank(_ t: Turn) -> (Int64, Int, Int, String) {
            (t.began, t.terminal == nil ? 1 : 0, t.thread == previous?.threadID ? 1 : 0, t.id)
        }
        var awaitingCommit = false, count = 0
        var selected: Turn?
        for turn in candidates {
            if turn.active, turn.status == "inProgress", turn.end == 0 {
                count += 1
            } else if turn.terminal == nil || turn.end <= 0 || !(0..<Self.linger).contains(now - turn.end) {
                if !turn.active, turn.id == lastLive?.turn.id, turn.status == "inProgress" { awaitingCommit = true }
                continue
            }
            if let selected, rank(selected) >= rank(turn) { continue }
            selected = turn
        }
        // Bridge the gap between commits without delaying a newer request.
        if awaitingCommit, let previous, let lastLive,
           (0..<1500).contains(nowMS - lastLive.seenMS),
           (selected?.began ?? 0) <= lastLive.turn.began { return previous }
        guard let turn = selected else {
            lastLive = nil
            return LinkReading(state: .idle, threadID: pinned, activeCount: 0,
                               detail: pinned == nil ? "No active tasks" : "Chat idle")
        }
        let signal: OrbState
        if let outcome = turn.terminal {
            signal = outcome
            lastLive = nil
        } else {
            signal = try db.activity(turn, nowMS: nowMS)
            lastLive = (turn, nowMS)
        }
        return LinkReading(state: signal, threadID: turn.thread, activeCount: count, detail: signal.title,
                           completionID: signal == .completed ? turn.id : nil, startedAt: turn.began)
    }
}

@MainActor
final class CodexLink {
    private var worker: Task<Void, Never>?

    func start(pinned: String?, receive: @escaping @MainActor (LinkReading) -> Void) {
        stop()
        let configured = ProcessInfo.processInfo.environment["CODEX_HOME"]
        let home = configured.flatMap { $0.hasPrefix("/") ? URL(fileURLWithPath: $0) : nil }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
        worker = Task {
            var reader: DesktopReader?
            var last: LinkReading?
            while !Task.isCancelled {
                let running = ["com.openai.codex", "com.openai.chat"].contains {
                    !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty
                }
                let reading: LinkReading
                if running {
                    let live = reader ?? DesktopReader(home: home)
                    reader = live
                    reading = await live.read(pinned: pinned)
                } else {
                    reader = nil
                    reading = .offline("Open Codex on this Mac")
                }
                guard !Task.isCancelled else { return }
                if last != reading { receive(reading); last = reading }
                let ms = reading.state == .offline ? 2500 : (reading.activeCount > 0 ? 650 : 1250)
                try? await Task.sleep(for: .milliseconds(ms))
            }
        }
    }

    func stop() {
        worker?.cancel()
        worker = nil
    }
}
