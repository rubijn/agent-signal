import Foundation

public enum Kind: String, Codable, Sendable {
    case question, done
}

/// One line of `events.jsonl`. This is the public interface of the tool: add optional fields,
/// never rename or remove one.
public struct Event: Codable, Equatable, Sendable {
    public var time: String
    public var agent: String
    public var kind: Kind
    public var project: String
    public var message: String?
    public var source: String?

    public init(
        time: Date = Date(), agent: String, kind: Kind, project: String,
        message: String? = nil, source: String? = nil
    ) {
        self.time = Timestamp.string(time)
        self.agent = agent
        self.kind = kind
        self.project = project
        self.message = message
        self.source = source
    }

    /// Two signals with the same key within the merge window are one notification.
    var mergeKey: String {
        [agent, kind.rawValue, project, message ?? "", source ?? ""].joined(separator: "\u{1f}")
    }

    var agentLabel: String { agent == "claude-code" ? "Claude Code" : agent }
    var projectName: String { URL(fileURLWithPath: project).lastPathComponent }

    public var title: String { "\(agentLabel) · \(projectName)" }

    /// Always starts with a word of ours: `terminal-notifier` misreads a leading `[` or `-`.
    public var body: String {
        let label = kind == .question ? "Waiting for you" : "Finished"
        guard let message, !message.isEmpty else { return label }
        return "\(label): \(message)"
    }
}

public enum Timestamp {
    private static func formatter(fraction: Bool) -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = fraction
            ? [.withInternetDateTime, .withFractionalSeconds] : [.withInternetDateTime]
        return formatter
    }

    public static func string(_ date: Date) -> String { formatter(fraction: true).string(from: date) }

    public static func parse(_ text: String) -> Date? {
        formatter(fraction: true).date(from: text) ?? formatter(fraction: false).date(from: text)
    }

    /// `--since`: an ISO 8601 time, or an age such as `30s`, `10m`, `2h`, `1d`.
    public static func parseSince(_ text: String, now: Date = Date()) -> Date? {
        if let date = parse(text) { return date }
        let units: [Character: Double] = ["s": 1, "m": 60, "h": 3600, "d": 86400]
        guard let last = text.last, let unit = units[last],
            let count = Int(text.dropLast()), count >= 0
        else { return nil }
        return now.addingTimeInterval(-Double(count) * unit)
    }
}
