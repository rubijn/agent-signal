import Foundation

/// The Claude Code adapter: which hooks it needs, and what each hook input means.
enum ClaudeCode {
    static let agent = "claude-code"

    /// `permission_prompt` also covers the questions of `AskUserQuestion`; Claude Code sends it
    /// after about six seconds without an answer. `Stop` already says the turn is finished, so
    /// `idle_prompt` (a minute later) is left out.
    static let hooks: [(event: String, matcher: String?)] = [
        ("Notification", "permission_prompt|elicitation_dialog|elicitation_url_dialog|agent_needs_input"),
        ("Stop", nil),
    ]

    struct Input: Decodable {
        struct Task: Decodable {
            var type: String?
            var status: String?
        }
        var hook_event_name: String
        var cwd: String?
        var session_id: String?
        var message: String?
        var background_tasks: [Task]?
    }

    /// Nil when the input is not a signal for the person.
    static func event(from data: Data, environment: [String: String]) throws -> Event? {
        let input = try JSONDecoder().decode(Input.self, from: data)
        let kind: Kind
        var message: String?
        switch input.hook_event_name {
        case "Notification":
            kind = .question
            message = input.message
        case "Stop":
            // Claude goes on by itself when such a task ends. A shell does not count: it may be
            // a server that never ends.
            let resumes = (input.background_tasks ?? []).contains {
                $0.status == "running" && ["subagent", "workflow"].contains($0.type)
            }
            if resumes { return nil }
            kind = .done
        default:
            return nil
        }
        return Event(
            agent: agent, kind: kind,
            project: environment["CLAUDE_PROJECT_DIR"] ?? input.cwd
                ?? FileManager.default.currentDirectoryPath,
            message: message,
            source: terminalSource(environment) ?? input.session_id.map { "session:\($0)" })
    }

    // MARK: Settings

    static func settingsFile(_ environment: [String: String]) -> URL {
        let directory = environment["CLAUDE_CONFIG_DIR"].flatMap { $0.hasPrefix("/") ? URL(fileURLWithPath: $0) : nil }
            ?? homeDirectory(environment).appendingPathComponent(".claude")
        // A link (dotfiles) stays a link: its target is edited.
        return directory.appendingPathComponent("settings.json").resolvingSymlinksInPath()
    }

    static func command(executable: String) -> String {
        "'" + executable.replacingOccurrences(of: "'", with: "'\\''") + "' hook claude-code"
    }

    /// JSON has no comments to put markers in: our hooks are recognised by their command.
    private static func isOurs(_ handler: JSONTree) -> Bool {
        handler["command"]?.stringValue?.hasSuffix("agent-signal' hook claude-code") ?? false
    }

    private static func group(matcher: String?, command: String) -> JSONTree {
        var handler = JSONTree.object([])
        handler["type"] = .string("command")
        handler["command"] = .string(command)
        handler["async"] = .scalar("true")
        var group = JSONTree.object([])
        if let matcher { group["matcher"] = .string(matcher) }
        group["hooks"] = .array([handler])
        return group
    }

    static func installing(into settings: JSONTree, executable: String) throws -> JSONTree {
        let command = command(executable: executable)
        var result = try uninstalling(from: settings)
        var all = result["hooks"] ?? .object([])
        for hook in hooks {
            let groups = all[hook.event]?.items ?? []
            all[hook.event] = .array(groups + [group(matcher: hook.matcher, command: command)])
        }
        result["hooks"] = all
        return result
    }

    static func uninstalling(from settings: JSONTree) throws -> JSONTree {
        let unexpected = JSONTree.ParseError(description: "unexpected structure, nothing changed")
        guard case .object = settings else { throw unexpected }
        guard var all = settings["hooks"] else { return settings }
        guard case .object = all else { throw unexpected }
        var result = settings
        var removed = false
        for hook in hooks {
            guard let value = all[hook.event] else { continue }
            guard let groups = value.items else { throw unexpected }
            let kept = groups.compactMap { group -> JSONTree? in
                guard let handlers = group["hooks"]?.items, handlers.contains(where: isOurs) else { return group }
                removed = true
                let others = handlers.filter { !isOurs($0) }
                if others.isEmpty { return nil }
                var copy = group
                copy["hooks"] = .array(others)
                return copy
            }
            if kept != groups { all[hook.event] = kept.isEmpty ? nil : .array(kept) }
        }
        if removed { result["hooks"] = all == .object([]) ? nil : all }
        return result
    }
}

/// The terminal, tab or pane the signal comes from, when the terminal says it.
func terminalSource(_ environment: [String: String]) -> String? {
    let known = [
        ("HERDR_PANE_ID", "herdr"), ("TMUX_PANE", "tmux"), ("WEZTERM_PANE", "wezterm"),
        ("KITTY_WINDOW_ID", "kitty"), ("TERM_SESSION_ID", "terminal"),
    ]
    for (variable, name) in known {
        if let value = environment[variable], !value.isEmpty { return "\(name):\(value)" }
    }
    return nil
}
