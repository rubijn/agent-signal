import Foundation

/// The state directory: the event log, the merge state and the failure log.
public struct Store: Sendable {
    public let directory: URL
    var maxLogBytes = 5_000_000
    var mergeWindow: TimeInterval = 5

    public init(directory: URL) { self.directory = directory }

    public init(environment: [String: String]) {
        let state: URL
        if let xdg = environment["XDG_STATE_HOME"], xdg.hasPrefix("/") {
            state = URL(fileURLWithPath: xdg)
        } else {
            state = homeDirectory(environment).appendingPathComponent(".local/state")
        }
        self.init(directory: state.appendingPathComponent("agent-signal"))
    }

    public var eventsFile: URL { directory.appendingPathComponent("events.jsonl") }
    var rotatedFile: URL { directory.appendingPathComponent("events.jsonl.1") }
    var errorsFile: URL { directory.appendingPathComponent("errors.log") }
    private var deliveredFile: URL { directory.appendingPathComponent("delivered.json") }

    /// Appends the event. Returns false when an identical signal was delivered within the merge
    /// window, so that the caller stays quiet; the event is logged either way.
    public func record(_ event: Event, now: Date = Date()) throws -> Bool {
        try withLock {
            try append(event)
            let limit = now.addingTimeInterval(-mergeWindow).timeIntervalSince1970
            let stored = (try? Data(contentsOf: deliveredFile))
                .flatMap { try? JSONDecoder().decode([String: Double].self, from: $0) } ?? [:]
            var delivered = stored.filter { $0.value > limit && $0.value <= now.timeIntervalSince1970 }
            if delivered[event.mergeKey] != nil { return false }
            delivered[event.mergeKey] = now.timeIntervalSince1970
            try JSONEncoder().encode(delivered).write(to: deliveredFile, options: .atomic)
            return true
        }
    }

    public func logFailure(_ text: String) {
        try? withLock {
            try rotate(errorsFile, to: directory.appendingPathComponent("errors.log.1"))
            try appendLine(Data("\(Timestamp.string(Date())) \(text)".utf8), to: errorsFile)
        }
    }

    private func append(_ event: Event) throws {
        try rotate(eventsFile, to: rotatedFile)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try appendLine(encoder.encode(event), to: eventsFile)
    }

    private func rotate(_ file: URL, to old: URL) throws {
        let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size]) as? Int ?? 0
        guard size >= maxLogBytes else { return }
        guard rename(file.path, old.path) == 0 else { throw POSIXError.last }
    }

    private func appendLine(_ line: Data, to file: URL) throws {
        let fd = open(file.path, O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw POSIXError.last }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        try handle.write(contentsOf: line + Data("\n".utf8))
    }

    private func withLock<T>(_ body: () throws -> T) throws -> T {
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let fd = open(directory.appendingPathComponent("lock").path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw POSIXError.last }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { throw POSIXError.last }
        return try body()
    }
}

extension POSIXError {
    static var last: POSIXError { POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
}

func homeDirectory(_ environment: [String: String]) -> URL {
    if let home = environment["HOME"], home.hasPrefix("/") { return URL(fileURLWithPath: home) }
    return FileManager.default.homeDirectoryForCurrentUser
}
