import Foundation

/// Shows the notification: `terminal-notifier` when installed, else `osascript`.
struct Notifier {
    struct Failure: Error, CustomStringConvertible { let description: String }

    let environment: [String: String]
    var timeout: TimeInterval = 3

    static func command(for event: Event, terminalNotifier: String?) -> (path: String, arguments: [String]) {
        let sound = event.kind == .question ? "Ping" : "Glass"
        if let terminalNotifier {
            return (terminalNotifier, ["-title", event.title, "-message", event.body, "-sound", sound])
        }
        // The texts are arguments of the script, never part of its source.
        return ("/usr/bin/osascript", [
            "-e", "on run argv",
            "-e", "display notification (item 1 of argv) with title (item 2 of argv) sound name (item 3 of argv)",
            "-e", "end run",
            "--", event.body, event.title, sound,
        ])
    }

    func deliver(_ event: Event) throws {
        let command = Self.command(
            for: event, terminalNotifier: findExecutable("terminal-notifier", environment: environment))
        let process = Process()
        process.executableURL = URL(fileURLWithPath: command.path)
        process.arguments = command.arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        try process.run()
        guard finished.wait(timeout: .now() + timeout) == .success else {
            process.terminate()
            throw Failure(description: "\(command.path) did not finish in \(Int(timeout)) s")
        }
        guard process.terminationStatus == 0 else {
            throw Failure(description: "\(command.path) exited with \(process.terminationStatus)")
        }
    }
}

func findExecutable(_ name: String, environment: [String: String]) -> String? {
    // Hooks may run with a short PATH: the Homebrew folders are always searched.
    let path = (environment["PATH"] ?? "").split(separator: ":").map(String.init)
    return (path + ["/opt/homebrew/bin", "/usr/local/bin"])
        .filter { $0.hasPrefix("/") }
        .map { "\($0)/\(name)" }
        .first { FileManager.default.isExecutableFile(atPath: $0) }
}
