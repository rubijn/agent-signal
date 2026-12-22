import Foundation

/// Follows `events.jsonl` across rotations. Each `poll` returns the complete lines added since
/// the previous one.
final class Watcher {
    private let store: Store
    private var handle: FileHandle?
    private var inode: UInt64 = 0
    private var pending = Data()
    private var backlog: [Data] = []

    /// With `fromStart`, the first poll also returns what the log and its rotated file hold.
    init(store: Store, fromStart: Bool) {
        self.store = store
        if fromStart, let old = try? Data(contentsOf: store.rotatedFile) {
            pending = old
            backlog = takeLines()
        }
        openCurrent()
        if !fromStart { _ = try? handle?.seekToEnd() }
    }

    func poll() -> [Data] {
        var lines = backlog
        backlog = []
        // Look at the path first: after a rotation, the old file gets no more lines.
        let replaced = currentInode() != inode
        lines += drain()
        if replaced {
            openCurrent()
            lines += drain()
        }
        return lines
    }

    private func currentInode() -> UInt64 {
        var info = stat()
        return stat(store.eventsFile.path, &info) == 0 ? info.st_ino : 0
    }

    private func openCurrent() {
        pending = Data()
        handle = try? FileHandle(forReadingFrom: store.eventsFile)
        var info = stat()
        inode = 0
        if let handle, fstat(handle.fileDescriptor, &info) == 0 { inode = info.st_ino }
    }

    private func drain() -> [Data] {
        if let data = try? handle?.readToEnd() { pending.append(data) }
        return takeLines()
    }

    private func takeLines() -> [Data] {
        guard let end = pending.lastIndex(of: 0x0a) else { return [] }
        let lines = pending[..<end].split(separator: 0x0a).map { Data($0) }
        pending = Data(pending[pending.index(after: end)...])
        return lines
    }
}
