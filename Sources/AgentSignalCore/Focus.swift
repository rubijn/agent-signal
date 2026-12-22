import Foundation

/// Brings the person back to the agent when they click on its notification.
enum Focus {
    /// What the multiplexers need to find their server. The click runs outside the terminal, so
    /// these go in the command.
    private static let kept = ["HERDR_BIN_PATH", "HERDR_SOCKET_PATH", "TMUX"]

    /// The shell command of the notification, nil when the terminal application is unknown.
    static func clickCommand(
        for event: Event, executable: String, environment: [String: String]
    ) -> String? {
        guard let application = environment["__CFBundleIdentifier"], !application.isEmpty else { return nil }
        var words = ["/usr/bin/env"]
        words += kept.compactMap { name in environment[name].map { "\(name)=\($0)" } }
        words += [executable, "focus", "--app", application]
        if let source = event.source { words += ["--source", source] }
        return words.map(shellQuote).joined(separator: " ")
    }

    /// The commands that show the terminal, then the pane.
    static func commands(application: String, source: String?) -> [[String]] {
        var commands = [["open", "-b", application]]
        let parts = (source ?? "").split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return commands }
        switch parts[0] {
        case "herdr":
            commands.append(["herdr", "agent", "focus", parts[1]])
        case "tmux":
            commands.append(["tmux", "select-window", "-t", parts[1]])
            commands.append(["tmux", "select-pane", "-t", parts[1]])
        default: break
        }
        return commands
    }

    static func run(application: String, source: String?, environment: [String: String]) throws {
        for command in commands(application: application, source: source) {
            guard let path = findCommand(command[0], environment: environment) else {
                throw Notifier.Failure(description: "\(command[0]) not found")
            }
            _ = try runProcess(path, Array(command.dropFirst()), timeout: 3)
        }
    }
}

func shellQuote(_ text: String) -> String {
    "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

/// Like `findExecutable`, with the path herdr gives for itself.
func findCommand(_ name: String, environment: [String: String]) -> String? {
    if name == "herdr", let path = environment["HERDR_BIN_PATH"], !path.isEmpty { return path }
    return findExecutable(name, environment: environment)
}
