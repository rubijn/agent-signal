import Foundation

/// Shows the notification: through `terminal-notifier` when it is installed and works, else
/// through `osascript`.
struct Notifier {
    struct Failure: Error, CustomStringConvertible { let description: String }

    let environment: [String: String]
    let executable: String
    var timeout: TimeInterval = 3

    static func command(
        for event: Event, terminalNotifier: String?, click: String?
    ) -> (path: String, arguments: [String]) {
        let sound = event.kind == .question ? "Ping" : "Glass"
        if let terminalNotifier {
            // One notification per agent: a new one replaces the previous one.
            let group = "agent-signal \(event.source ?? event.title)"
            return (
                terminalNotifier,
                ["-title", event.title, "-message", event.body, "-sound", sound, "-group", group]
                    + (click.map { ["-execute", $0] } ?? [])
            )
        }
        // No click action here: macOS opens Script Editor. The texts are arguments of the script, never part of its source.
        return ("/usr/bin/osascript", [
            "-e", "on run argv",
            "-e", "display notification (item 1 of argv) with title (item 2 of argv) sound name (item 3 of argv)",
            "-e", "end run",
            "--", event.body, event.title, sound,
        ])
    }

    /// Returns the failure of `terminal-notifier` (often a permission not given) when `osascript`
    /// had to take over, and throws when both fail.
    func deliver(_ event: Event) throws -> Error? {
        var failure: Error?
        if let path = findExecutable("terminal-notifier", environment: environment) {
            let click = Focus.clickCommand(for: event, executable: executable, environment: environment)
            do {
                try send(Self.command(for: event, terminalNotifier: path, click: click))
                return nil
            } catch { failure = error }
        }
        try send(Self.command(for: event, terminalNotifier: nil, click: nil))
        return failure
    }

    private func send(_ command: (path: String, arguments: [String])) throws {
        _ = try runProcess(command.path, command.arguments, timeout: timeout)
    }
}

/// Runs a program that answers in a few lines, and returns its standard output.
func runProcess(_ path: String, _ arguments: [String], timeout: TimeInterval) throws -> String {
    let process = Process()
    let output = Pipe()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    let finished = DispatchSemaphore(value: 0)
    process.terminationHandler = { _ in finished.signal() }
    try process.run()
    guard finished.wait(timeout: .now() + timeout) == .success else {
        process.terminate()
        throw Notifier.Failure(description: "\(path) did not finish in \(Int(timeout)) s")
    }
    guard process.terminationStatus == 0 else {
        throw Notifier.Failure(description: "\(path) exited with \(process.terminationStatus)")
    }
    return String(decoding: output.fileHandleForReading.availableData, as: UTF8.self)
}

func findExecutable(_ name: String, environment: [String: String]) -> String? {
    // Hooks may run with a short PATH: the Homebrew folders are always searched.
    let path = (environment["PATH"] ?? "").split(separator: ":").map(String.init)
    return (path + ["/opt/homebrew/bin", "/usr/local/bin"])
        .filter { $0.hasPrefix("/") }
        .map { "\($0)/\(name)" }
        .first { FileManager.default.isExecutableFile(atPath: $0) }
}
