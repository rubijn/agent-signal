import AppKit

/// Whether the person is already looking at the place a signal comes from. Any doubt means no:
/// a notification too many is better than an agent left waiting.
struct Presence {
    var frontmostApplication: () -> String? = {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }
    /// Runs a command and returns its output, nil when it fails.
    var output: (_ command: String, _ arguments: [String]) -> String?

    init(environment: [String: String]) {
        output = { command, arguments in
            let override = command == "herdr" ? environment["HERDR_BIN_PATH"] : nil
            guard let path = override ?? findExecutable(command, environment: environment) else { return nil }
            return try? runProcess(path, arguments, timeout: 1)
        }
    }

    init(frontmostApplication: @escaping () -> String?, output: @escaping (String, [String]) -> String?) {
        self.frontmostApplication = frontmostApplication
        self.output = output
    }

    func isWatching(_ event: Event, environment: [String: String]) -> Bool {
        // macOS gives the terminal application's identifier to everything started from it.
        guard let terminal = environment["__CFBundleIdentifier"], !terminal.isEmpty,
            frontmostApplication() == terminal
        else { return false }
        // A multiplexer shows many agents in one window: only the active pane counts.
        let source = (event.source ?? "").split(separator: ":", maxSplits: 1).map(String.init)
        guard source.count == 2 else { return true }
        switch source[0] {
        case "herdr": return herdrPaneHasFocus(source[1])
        case "tmux": return tmuxPaneHasFocus(source[1])
        default: return true
        }
    }

    private func herdrPaneHasFocus(_ pane: String) -> Bool {
        struct Reply: Decodable {
            struct Result: Decodable { var pane: Pane }
            struct Pane: Decodable { var focused: Bool }
            var result: Result
        }
        guard let text = output("herdr", ["pane", "get", pane]) else { return false }
        return (try? JSONDecoder().decode(Reply.self, from: Data(text.utf8)))?.result.pane.focused ?? false
    }

    private func tmuxPaneHasFocus(_ pane: String) -> Bool {
        let format = "#{pane_active} #{window_active} #{?session_attached,1,0}"
        return output("tmux", ["display-message", "-p", "-t", pane, format])?
            .trimmingCharacters(in: .whitespacesAndNewlines) == "1 1 1"
    }
}
