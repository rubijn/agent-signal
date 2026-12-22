import Foundation
import Testing

@testable import AgentSignalCore

private func temporaryStore() -> Store {
    Store(directory: FileManager.default.temporaryDirectory
        .appendingPathComponent("agent-signal-tests-\(UUID().uuidString)"))
}

private func claudeEvent(_ json: String, _ environment: [String: String] = [:]) throws -> Event? {
    try ClaudeCode.event(from: Data(json.utf8), environment: environment)
}

// MARK: Event log

@Test func identicalSignalsAreLoggedButMerged() throws {
    let store = temporaryStore()
    defer { try? FileManager.default.removeItem(at: store.directory) }
    let now = Date()
    let event = Event(time: now, agent: "demo", kind: .question, project: "/tmp/fictional")
    var other = event
    other.source = "tmux:%2"
    #expect(try store.record(event, now: now))
    #expect(try !store.record(event, now: now.addingTimeInterval(1)))
    #expect(try store.record(other, now: now.addingTimeInterval(1)))
    #expect(try store.record(event, now: now.addingTimeInterval(6)))
    #expect(try String(contentsOf: store.eventsFile, encoding: .utf8).split(separator: "\n").count == 4)
}

@Test func concurrentWritersKeepWholeLinesAndNotifyOnce() async throws {
    let store = temporaryStore()
    defer { try? FileManager.default.removeItem(at: store.directory) }
    let now = Date()
    let event = Event(time: now, agent: "demo", kind: .done, project: "/tmp/fictional")
    let notified = try await withThrowingTaskGroup(of: Bool.self) { group in
        for _ in 0..<40 { group.addTask { try store.record(event, now: now) } }
        return try await group.reduce(0) { $0 + ($1 ? 1 : 0) }
    }
    #expect(notified == 1)
    let lines = try Data(contentsOf: store.eventsFile).split(separator: 0x0a)
    #expect(lines.count == 40)
    for line in lines { #expect(try JSONDecoder().decode(Event.self, from: line) == event) }
}

@Test func watcherFollowsTheLogAcrossARotation() throws {
    var store = temporaryStore()
    store.maxLogBytes = 1
    defer { try? FileManager.default.removeItem(at: store.directory) }
    func record(_ message: String) throws {
        _ = try store.record(Event(agent: "demo", kind: .done, project: "/p", message: message))
    }
    func messages(_ watcher: Watcher) throws -> [String?] {
        try watcher.poll().map { try JSONDecoder().decode(Event.self, from: $0).message }
    }
    let early = Watcher(store: store, fromStart: false)
    try record("one")
    #expect(try messages(early) == ["one"])
    let live = Watcher(store: store, fromStart: false)
    try record("two")
    #expect(try messages(early) == ["two"])
    #expect(try messages(live) == ["two"])
    #expect(try messages(Watcher(store: store, fromStart: true)) == ["one", "two"])
    #expect(try messages(live) == [])
}

@Test func sinceAcceptsTimesAndAges() throws {
    let now = try #require(Timestamp.parse("2026-01-02T10:00:00Z"))
    #expect(Timestamp.parseSince("10m", now: now) == now.addingTimeInterval(-600))
    #expect(Timestamp.parseSince("2026-01-02T10:00:00.000Z") == now)
    #expect(Timestamp.parseSince("soon") == nil)
}

@Test func watchPrintsNoControlCharacter() throws {
    let event = Event(agent: "demo", kind: .question, project: "/p", message: "a\u{1b}[31m\nb")
    let line = try JSONEncoder().encode(event)
    let text = try #require(CLI.render(line, json: false, since: nil))
    #expect(!text.contains("\u{1b}") && !text.contains("\n"))
    #expect(CLI.render(line, json: false, since: Date().addingTimeInterval(60)) == nil)
    #expect(CLI.render(Data("broken".utf8), json: true, since: nil) == nil)
}

// MARK: Notification

@Test func notificationTextIsPassedAsArguments() {
    let event = Event(agent: "claude-code", kind: .question, project: "/tmp/fictional", message: "\" & quit")
    let script = Notifier.command(for: event, terminalNotifier: nil, click: nil)
    #expect(script.path == "/usr/bin/osascript")
    #expect(Array(script.arguments.suffix(4))
        == ["--", "Waiting for you: \" & quit", "Claude Code · fictional", "Ping"])
    let notifier = Notifier.command(for: event, terminalNotifier: "/x/terminal-notifier", click: "go")
    #expect(notifier.path == "/x/terminal-notifier")
    #expect(notifier.arguments.suffix(2) == ["-execute", "go"])
}

// MARK: Claude Code

@Test func claudeCodeHooksBecomeEvents() throws {
    let question = try claudeEvent(
        #"{"hook_event_name":"Notification","notification_type":"permission_prompt","cwd":"/tmp/fictional","session_id":"s1","message":"Claude needs your permission"}"#)
    #expect(question?.kind == .question)
    #expect(question?.message == "Claude needs your permission")
    #expect(question?.source == "session:s1")

    let done = try claudeEvent(
        #"{"hook_event_name":"Stop","cwd":"/tmp/fictional/sub","last_assistant_message":"private"}"#,
        ["CLAUDE_PROJECT_DIR": "/tmp/fictional", "TMUX_PANE": "%1"])
    #expect(done?.kind == .done)
    #expect(done?.message == nil)
    #expect(done?.project == "/tmp/fictional")
    #expect(done?.source == "tmux:%1")
}

@Test func claudeCodeIsNotDoneWhileASubagentRuns() throws {
    func stop(_ type: String, _ status: String) throws -> Event? {
        try claudeEvent(
            #"{"hook_event_name":"Stop","cwd":"/p","background_tasks":[{"id":"1","type":"\#(type)","status":"\#(status)"}]}"#)
    }
    #expect(try stop("subagent", "running") == nil)
    #expect(try stop("subagent", "completed") != nil)
    #expect(try stop("shell", "running") != nil)
    #expect(try claudeEvent(#"{"hook_event_name":"SessionStart"}"#) == nil)
}

// MARK: Settings

private let settings = """
    {
      "zeta": 1.50,
      "hooks": {
        "Stop": [
          {
            "hooks": [
              {
                "type": "command",
                "command": "echo \\"\\u00e9/x\\""
              }
            ]
          }
        ]
      },
      "alpha": []
    }
    """

@Test func installThenUninstallGivesTheSameFile() throws {
    let tree = try JSONTree.parse(settings)
    #expect(tree.text() == settings)
    let installed = try ClaudeCode.installing(into: tree, executable: "/opt/o'dd dir/agent-signal")
    #expect(installed["hooks"]?["Stop"]?.items?.count == 2)
    #expect(try ClaudeCode.installing(into: installed, executable: "/opt/o'dd dir/agent-signal") == installed)
    #expect(try JSONTree.parse(installed.text()) == installed)
    #expect(try ClaudeCode.uninstalling(from: installed).text() == settings)
}

@Test func reinstallReplacesTheOldPath() throws {
    let old = try ClaudeCode.installing(into: .object([]), executable: "/old/agent-signal")
    let new = try ClaudeCode.installing(into: old, executable: "/new/agent-signal")
    #expect(!new.text().contains("/old/"))
    #expect(try ClaudeCode.uninstalling(from: new) == .object([]))
}

@Test func unexpectedSettingsAreRefused() throws {
    #expect(throws: JSONTree.ParseError.self) { try JSONTree.parse("{ // comment\n}") }
    for text in ["[]", #"{"hooks": []}"#, #"{"hooks": {"Stop": {}}}"#] {
        let tree = try JSONTree.parse(text)
        #expect(throws: JSONTree.ParseError.self) {
            try ClaudeCode.installing(into: tree, executable: "/x/agent-signal")
        }
    }
}
