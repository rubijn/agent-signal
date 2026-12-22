import Foundation

public enum CLI {
    static let usage = """
        usage:
          agent-signal emit --agent <name> --kind question|done [--project <dir>]
                            [--message <text>] [--source <terminal id>]
          agent-signal watch [--since <time>] [--json]    <time>: ISO 8601, or 30s, 10m, 2h, 1d
          agent-signal install [--agent claude-code]      shows the diff, then asks
          agent-signal uninstall [--agent claude-code]    shows the diff, then asks
          agent-signal hook claude-code                   called by the hooks, input on stdin
          agent-signal focus --app <bundle id> [--source <terminal id>]
                                                          called by a click on a notification

        """

    struct UsageError: Error { let message: String }

    public static func run(
        _ arguments: [String], environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> Int32 {
        do {
            let rest = Array(arguments.dropFirst())
            switch arguments.first {
            case "emit": try emit(rest, environment)
            case "watch": try watch(rest, environment)
            case "install": return try configure(rest, environment, install: true)
            case "uninstall": return try configure(rest, environment, install: false)
            case "hook": hook(rest, environment)
            case "focus": try focus(rest, environment)
            case "help", "--help", "-h": print(usage, terminator: "")
            default: throw UsageError(message: "unknown command")
            }
            return 0
        } catch let error as UsageError {
            printError("agent-signal: \(error.message)\n\(usage)")
            return 64
        } catch {
            printError("agent-signal: \(error)\n")
            return 1
        }
    }

    // MARK: Signals

    private static func emit(_ arguments: [String], _ environment: [String: String]) throws {
        let options = try parse(arguments, values: ["agent", "kind", "project", "message", "source"])
        guard let agent = options["agent"], !agent.isEmpty else { throw UsageError(message: "--agent is required") }
        guard let kind = options["kind"].flatMap(Kind.init) else {
            throw UsageError(message: "--kind must be question or done")
        }
        let project = URL(fileURLWithPath: options["project"] ?? FileManager.default.currentDirectoryPath)
        signal(
            Event(
                agent: agent, kind: kind, project: project.standardizedFileURL.path,
                message: options["message"], source: options["source"] ?? terminalSource(environment)),
            environment)
    }

    /// Never fails and never prints: an agent is on the other side.
    private static func hook(_ arguments: [String], _ environment: [String: String]) {
        let store = Store(environment: environment)
        guard arguments == [ClaudeCode.agent] else {
            return store.logFailure("hook: unknown agent \(arguments.joined(separator: " "))")
        }
        do {
            let input = try FileHandle.standardInput.readToEnd() ?? Data()
            if let event = try ClaudeCode.event(from: input, environment: environment) {
                signal(event, environment)
            }
        } catch {
            store.logFailure("hook claude-code: unreadable input")
        }
    }

    private static func signal(_ event: Event, _ environment: [String: String]) {
        let store = Store(environment: environment)
        var isNew = true
        do { isNew = try store.record(event) } catch { store.logFailure("event log: \(error)") }
        guard isNew, !Presence(environment: environment).isWatching(event, environment: environment)
        else { return }
        do {
            let notifier = Notifier(environment: environment, executable: executablePath(environment))
            if let failure = try notifier.deliver(event) {
                store.logFailure("notification: \(failure); shown through osascript")
            }
        } catch {
            store.logFailure("notification: \(error)")
        }
    }

    private static func focus(_ arguments: [String], _ environment: [String: String]) throws {
        let options = try parse(arguments, values: ["app", "source"])
        guard let application = options["app"] else { throw UsageError(message: "--app is required") }
        do {
            try Focus.run(application: application, source: options["source"], environment: environment)
        } catch {
            // A click has no terminal to print to.
            Store(environment: environment).logFailure("focus: \(error)")
            throw error
        }
    }

    // MARK: Watch

    private static func watch(_ arguments: [String], _ environment: [String: String]) throws {
        let options = try parse(arguments, values: ["since"], flags: ["json"])
        var since: Date?
        if let text = options["since"] {
            guard let date = Timestamp.parseSince(text) else { throw UsageError(message: "--since: unknown time") }
            since = date
        }
        let watcher = Watcher(store: Store(environment: environment), fromStart: since != nil)
        while true {
            for line in watcher.poll() {
                if let text = render(line, json: options["json"] != nil, since: since) { print(text) }
            }
            fflush(stdout)
            Thread.sleep(forTimeInterval: 0.25)
        }
    }

    static func render(_ line: Data, json: Bool, since: Date?) -> String? {
        guard let event = try? JSONDecoder().decode(Event.self, from: line),
            let time = Timestamp.parse(event.time)
        else { return nil }
        if let since, time < since { return nil }
        if json { return String(decoding: line, as: UTF8.self) }
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.dateFormat = "HH:mm:ss"
        // One event, one line; control characters never reach the terminal.
        let text = "\(clock.string(from: time))  \(event.title)  \(event.body)"
        return String(String.UnicodeScalarView(text.unicodeScalars.map {
            $0.properties.generalCategory == .control ? " " : $0
        }))
    }

    // MARK: Install

    private static func configure(
        _ arguments: [String], _ environment: [String: String], install: Bool
    ) throws -> Int32 {
        let options = try parse(arguments, values: ["agent"])
        guard options["agent"] ?? ClaudeCode.agent == ClaudeCode.agent else {
            throw UsageError(message: "only claude-code is supported for now")
        }
        let file = ClaudeCode.settingsFile(environment)
        let old = FileManager.default.fileExists(atPath: file.path) ? try Data(contentsOf: file) : nil
        let oldText = old.map { String(decoding: $0, as: UTF8.self) } ?? ""
        let settings: JSONTree
        let changed: JSONTree
        do {
            settings = old == nil ? .object([]) : try JSONTree.parse(oldText)
            changed = install
                ? try ClaudeCode.installing(into: settings, executable: executablePath(environment))
                : try ClaudeCode.uninstalling(from: settings)
        } catch let error as JSONTree.ParseError {
            throw Notifier.Failure(description: "\(file.path): \(error)")
        }
        guard changed != settings else {
            print(install ? "Already installed in \(file.path)." : "Nothing to remove from \(file.path).")
            return 0
        }
        let newText = changed.text() + (old == nil || oldText.hasSuffix("\n") ? "\n" : "")
        print(try diff(oldText, newText, name: file.path))
        print("Write this to \(file.path)? [y/N] ", terminator: "")
        fflush(stdout)
        guard ["y", "yes"].contains(readLine()?.lowercased() ?? "") else {
            print("Nothing changed.")
            return 1
        }
        let current = FileManager.default.fileExists(atPath: file.path) ? try Data(contentsOf: file) : nil
        guard current == old else {
            throw Notifier.Failure(description: "\(file.path) changed in the meantime, nothing written")
        }
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let mode = try? FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions]
        try Data(newText.utf8).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: mode ?? 0o600], ofItemAtPath: file.path)
        print(install ? "Installed." : "Removed.")
        return 0
    }

    private static func diff(_ old: String, _ new: String, name: String) throws -> String {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("agent-signal-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = ["old", "new"].map { directory.appendingPathComponent($0) }
        try Data(old.utf8).write(to: files[0])
        try Data(new.utf8).write(to: files[1])
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/diff")
        process.arguments = ["-u", "-L", name, "-L", "\(name) (new)"] + files.map(\.path)
        process.standardOutput = output
        try process.run()
        let data = try output.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        guard process.terminationStatus == 1 else { throw Notifier.Failure(description: "cannot show the diff") }
        return String(decoding: data, as: UTF8.self)
    }

    /// The path the person used, links kept: a Homebrew link survives upgrades, its target does not.
    private static func executablePath(_ environment: [String: String]) -> String {
        let name = CommandLine.arguments[0]
        if name.contains("/") { return URL(fileURLWithPath: name).standardizedFileURL.path }
        return findExecutable(name, environment: environment) ?? Bundle.main.executablePath ?? name
    }

    // MARK: Options

    static func parse(
        _ arguments: [String], values: Set<String>, flags: Set<String> = []
    ) throws -> [String: String] {
        var options: [String: String] = [:]
        var rest = arguments[...]
        while let argument = rest.popFirst() {
            let name = String(argument.dropFirst(2))
            guard argument.hasPrefix("--") else { throw UsageError(message: "unexpected argument \(argument)") }
            if flags.contains(name) {
                options[name] = ""
            } else if values.contains(name) {
                guard let value = rest.popFirst() else { throw UsageError(message: "\(argument) needs a value") }
                options[name] = value
            } else {
                throw UsageError(message: "unknown option \(argument)")
            }
        }
        return options
    }

    private static func printError(_ text: String) {
        FileHandle.standardError.write(Data(text.utf8))
    }
}
