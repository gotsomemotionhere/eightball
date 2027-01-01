import Foundation
import SQLite3

/// Synthetic stores only. No user settings, message content, or calls to CodexLink.start().
struct Sandbox {
    let home: URL
    static let app = "sqlite/codex.db"
    static let state = "state_5.sqlite"
    static let history = "thread_history_1.sqlite"

    init() throws {
        home = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: home.appendingPathComponent("sqlite"),
                                                withIntermediateDirectories: true)
    }

    func write(_ store: String, _ sql: String) throws {
        var handle: OpaquePointer?
        defer { sqlite3_close(handle) }
        guard sqlite3_open(home.appendingPathComponent(store).path, &handle) == SQLITE_OK,
              sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else {
            throw CheckError(message: "Fixture error in \(store) — \(String(cString: sqlite3_errmsg(handle)))")
        }
    }

    func install() throws {
        try write(Self.app, "CREATE TABLE active_chat_turns(thread_id TEXT PRIMARY KEY);")
        try write(Self.state, """
            CREATE TABLE threads(id TEXT PRIMARY KEY, archived INTEGER, originator TEXT, thread_source TEXT);
            INSERT INTO threads VALUES ('a',0,'Codex Desktop','user'), ('b',0,'Codex Desktop','user'),
                ('auto',0,'Codex Desktop','guardian_review'), ('child',0,'Codex Desktop','subagent'),
                ('old',1,'Codex Desktop','user'), ('cli',0,'Codex CLI','user');
            """)
        try write(Self.history, """
            CREATE TABLE thread_turns(thread_id TEXT, turn_id TEXT, rollout_ordinal INTEGER,
                status TEXT, started_at INTEGER, completed_at INTEGER);
            CREATE TABLE thread_items(thread_id TEXT, turn_id TEXT, rollout_ordinal INTEGER,
                item_type TEXT, started_at_ms INTEGER, created_at_ms INTEGER, completed_at_ms INTEGER);
            """)
    }
}

private struct CheckError: Error, CustomStringConvertible {
    let message: String
    var description: String { message }
}

enum LinkCheck {
    static func run() async throws {
        let fixture = try Sandbox()
        defer { try? FileManager.default.removeItem(at: fixture.home) }
        let all = DesktopReader(home: fixture.home)
        let pinA = DesktopReader(home: fixture.home)
        let pinB = DesktopReader(home: fixture.home)
        var checks = 0
        func check(_ reader: DesktopReader, _ now: Double, _ state: OrbState,
                   _ id: String?, _ count: Int, pin: String? = nil, line: Int = #line) async throws {
            let t = Date(timeIntervalSince1970: 1_700_000_000 + now)
            let reading = await reader.read(pinned: pin, now: t)
            guard reading.state == state, reading.threadID == id, reading.activeCount == count,
                  !reading.detail.isEmpty else {
                throw CheckError(message: "Line \(line) expected \(state), \(id ?? "-"), \(count). Got \(reading)")
            }
            checks += 1
        }

        try await check(all, 0, .offline, nil, 0)
        try fixture.install()
        try await check(all, 1, .idle, nil, 0)
        try fixture.write(Sandbox.app, "INSERT INTO active_chat_turns VALUES ('auto'),('child'),('cli'),('old');")
        try fixture.write(Sandbox.history, """
            INSERT INTO thread_turns VALUES ('auto','z0',1,'inProgress',1700000002,NULL),
                ('child','z1',1,'inProgress',1700000002,NULL), ('cli','z2',1,'inProgress',1700000002,NULL),
                ('old','z3',1,'inProgress',1700000002,NULL), ('a','a1',1,'inProgress',1700000001,NULL);
            """)
        // A dangling inProgress row alone and non-user threads cannot start a spin.
        try await check(all, 2, .idle, nil, 0)
        try await check(pinA, 2, .offline, nil, 0, pin: "auto")
        try await check(pinA, 2, .offline, nil, 0, pin: "a' OR 1=1 --")
        try fixture.write(Sandbox.app, "INSERT INTO active_chat_turns VALUES ('a');")
        try await check(all, 3, .working, "a", 1)
        try await check(pinB, 3, .idle, "b", 0, pin: "b")
        try fixture.write(Sandbox.history, """
            INSERT INTO thread_items VALUES ('a','a1',2,'commandExecution',1700000003000,1700000003000,NULL);
            """)
        try await check(all, 4, .command, "a", 1)
        // Silence, unfinished commands and unrelated approvals must not imply waiting.
        try await check(all, 130, .cooking, "a", 1)
        try fixture.write(Sandbox.history, """
            INSERT INTO thread_items VALUES ('a','a1',3,'webSearch',NULL,1700000130000,1700000130150);
            """)
        try await check(all, 131, .searching, "a", 1)
        try await check(all, 135, .searching, "a", 1)
        try fixture.write(Sandbox.history, """
            INSERT INTO thread_items VALUES ('a','a1',4,'fileChange',1700000135000,1700000135000,1700000135500);
            """)
        try await check(all, 135.6, .coding, "a", 1)
        try fixture.write(Sandbox.history, """
            INSERT INTO thread_items VALUES ('a','a1',5,'commandExecution',1700000136000,1700000136000,NULL);
            """)
        try await check(all, 137, .command, "a", 1)
        try fixture.write(Sandbox.app, "INSERT INTO active_chat_turns VALUES ('b');")
        try fixture.write(Sandbox.history, """
            INSERT INTO thread_turns VALUES ('b','b1',2,'inProgress',1700000138,NULL);
            """)
        try await check(all, 138, .working, "b", 2)
        try await check(pinA, 138, .command, "a", 1, pin: "a")
        try await check(pinB, 138, .working, "b", 1, pin: "b")
        try fixture.write(Sandbox.app, "DELETE FROM active_chat_turns WHERE thread_id='b';")
        try await check(all, 138.6, .working, "b", 2)
        try fixture.write(Sandbox.history, """
            UPDATE thread_turns SET status='completed',completed_at=1700000140 WHERE turn_id='b1';
            """)
        try await check(all, 141, .completed, "b", 1)
        let notice = await all.read(pinned: nil, now: Date(timeIntervalSince1970: 1_700_000_141))
        precondition(notice.startedAt == 1_700_000_138)
        try await check(pinA, 143, .command, "a", 1, pin: "a")
        try await check(all, 152, .command, "a", 1)
        let background = await all.read(pinned: nil, now: Date(timeIntervalSince1970: 1_700_000_152))
        precondition(background.startedAt == 1_700_000_001)
        try await check(pinB, 152, .idle, "b", 0, pin: "b")

        // Desktop and history may commit in opposite orders.
        try fixture.write(Sandbox.app, "DELETE FROM active_chat_turns WHERE thread_id='a';")
        try await check(all, 152.5, .command, "a", 1)
        try fixture.write(Sandbox.history, """
            UPDATE thread_turns SET status='interrupted',completed_at=1700000153 WHERE turn_id='a1';
            """)
        try await check(all, 154, .interrupted, "a", 0)
        try await check(all, 165, .idle, nil, 0)
        // A short failed turn can begin and end between consecutive samples.
        try fixture.write(Sandbox.history, """
            INSERT INTO thread_turns VALUES ('a','a2',6,'failed',1700000166,1700000166),
                ('auto','z4',2,'completed',1700000167,1700000167);
            """)
        try await check(all, 167, .failed, "a", 0)
        try await check(all, 178, .idle, nil, 0)

        // Simulate a store replacement mid-read, including two transient misses.
        let db = fixture.home.appendingPathComponent(Sandbox.app)
        let backup = fixture.home.appendingPathComponent("old.db")
        try FileManager.default.moveItem(at: db, to: backup)
        try await check(all, 179, .idle, nil, 0)
        try await check(all, 180, .idle, nil, 0)
        try await check(all, 181, .offline, nil, 0)
        try fixture.write(Sandbox.app, """
            CREATE TABLE active_chat_turns(thread_id TEXT PRIMARY KEY);
            INSERT INTO active_chat_turns VALUES('a');
            """)
        try fixture.write(Sandbox.history, """
            INSERT INTO thread_turns VALUES ('a','a3',7,'inProgress',1700000182,NULL);
            """)
        try await check(all, 182, .working, "a", 1)
        try fixture.write(Sandbox.state, "UPDATE threads SET archived = 1 WHERE id='a';")
        try await check(pinA, 183, .offline, nil, 0, pin: "a")
        try await check(all, 184, .idle, nil, 0)

        // An active turn crosses the 90 s boundary only once. Do not let an
        // old turn's pending command or an unrelated thread influence it.
        try fixture.write(Sandbox.state, "UPDATE threads SET archived = 0 WHERE id='a';")
        try await check(all, 271.9, .working, "a", 1)
        try await check(all, 272, .cooking, "a", 1)
        let mappings: [(String, OrbState)] = [
            ("webSearch", .searching), ("imageGeneration", .painting),
            ("imageView", .viewing), ("subAgentActivity", .team),
            ("collabAgentToolCall", .team), ("contextCompaction", .packing),
            ("sleep", .snooze), ("commandExecution", .command),
            ("mcpToolCall", .tool), ("fileChange", .coding)
        ]
        for (i, pair) in mappings.enumerated() {
            let (type, state) = pair
            let time = 280 + i * 8
            let stamp = (1_700_000_000 + time) * 1000
            try fixture.write(Sandbox.history, """
                INSERT INTO thread_items VALUES ('a','a3',\(8+i),'\(type)',NULL,\(stamp),\(stamp+100));
                """)
            try await check(all, Double(time)+0.2, state, "a", 1)
            try await check(all, Double(time)+5.9, state, "a", 1)
            try await check(all, Double(time)+6.2, .cooking, "a", 1)
        }
        // An MCP call immediately after an edit should not cause a flash.
        // A newer, distinct action must win, even over a recent file edit.
        try fixture.write(Sandbox.history, """
            INSERT INTO thread_items VALUES ('a','a3',18,'mcpToolCall',NULL,1700000353000,1700000353100);
            """)
        try await check(all, 354, .coding, "a", 1)
        try await check(pinA, 358.4, .coding, "a", 1, pin: "a")
        try await check(pinA, 359.2, .cooking, "a", 1, pin: "a")
        try fixture.write(Sandbox.history, """
            INSERT INTO thread_items VALUES ('a','a3',19,'imageGeneration',NULL,1700000354100,NULL),
                ('a','a3',20,'reasoning',NULL,1700000354200,NULL);
            """)
        try await check(all, 355, .painting, "a", 1)
        try await check(all, 451, .painting, "a", 1)
        try fixture.write(Sandbox.history, """
            INSERT INTO thread_items VALUES ('a','a3',21,'sleep',NULL,1700000452000,NULL);
            """)
        try await check(all, 453, .snooze, "a", 1)
        try fixture.write(Sandbox.history, """
            UPDATE thread_turns SET status='completed',completed_at=1700000454 WHERE turn_id='a3';
            """)
        try await check(all, 454, .completed, "a", 0)
        // Two short completed turns in the same thread can span a single poll.
        let firstDone = await all.read(pinned: nil, now: Date(timeIntervalSince1970: 1_700_000_454))
        try fixture.write(Sandbox.history, """
            INSERT INTO thread_turns VALUES ('a','a4',8,'completed',1700000455,1700000456);
            """)
        let secondDone = await all.read(pinned: nil, now: Date(timeIntervalSince1970: 1_700_000_456))
        precondition(firstDone.completionID == "a3" && secondDone.completionID == "a4")
        precondition(firstDone != secondDone)
        try await check(all, 467, .idle, nil, 0)
        // Keep a WAL writer open so committed changes can live entirely outside
        // the main history file. The reader must see them on the next poll.
        var writer: OpaquePointer?
        defer { sqlite3_close(writer) }
        let path = fixture.home.appendingPathComponent(Sandbox.history).path
        guard sqlite3_open(path, &writer) == SQLITE_OK else { throw CheckError(message: "WAL open failed") }
        func execute(_ sql: String) throws {
            guard sqlite3_exec(writer, sql, nil, nil, nil) == SQLITE_OK else {
                throw CheckError(message: "WAL fixture error")
            }
        }
        try execute("PRAGMA journal_mode=WAL; CREATE INDEX turns ON thread_turns(thread_id,rollout_ordinal)")
        try await check(all, 467, .idle, nil, 0)
        try await check(all, 467, .idle, "b", 0, pin: "b")
        try await check(all, 467, .idle, nil, 0)
        // Neither an uncommitted write nor a switch to a different pin may leak a result.
        try execute("BEGIN; INSERT INTO thread_turns VALUES('b','b2',9,'completed',1700000467,1700000467)")
        try await check(all, 467, .idle, nil, 0)
        try execute("COMMIT")
        try await check(all, 467, .completed, "b", 0)
        try await check(all, 467, .idle, "a", 0, pin: "a")
        try await check(all, 467, .completed, "b", 0)
        try await check(all, 478, .idle, nil, 0)
        print("Passed \(checks) isolated Codex status checks.")
    }
}
