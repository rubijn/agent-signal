import Foundation

/// JSON that keeps the order of keys and the exact text of scalars, so that editing a person's
/// settings file changes only what we add or remove. `JSONSerialization` reorders keys.
indirect enum JSONTree: Equatable {
    struct Member: Equatable {
        var key: String  // raw, with its quotes
        var value: JSONTree
    }
    struct ParseError: Error, CustomStringConvertible { let description: String }

    case scalar(String)  // raw text
    case array([JSONTree])
    case object([Member])

    static func string(_ text: String) -> JSONTree { .scalar(quote(text)) }

    var stringValue: String? {
        guard case .scalar(let raw) = self, raw.hasPrefix("\"") else { return nil }
        return Self.unquote(raw)
    }

    var items: [JSONTree]? {
        if case .array(let items) = self { return items }
        return nil
    }

    subscript(key: String) -> JSONTree? {
        get {
            guard case .object(let members) = self else { return nil }
            return members.first { Self.unquote($0.key) == key }?.value
        }
        set {
            guard case .object(var members) = self else { return }
            let index = members.firstIndex { Self.unquote($0.key) == key }
            switch (index, newValue) {
            case (let index?, let value?): members[index].value = value
            case (let index?, nil): members.remove(at: index)
            case (nil, let value?): members.append(Member(key: Self.quote(key), value: value))
            case (nil, nil): break
            }
            self = .object(members)
        }
    }

    private static func quote(_ text: String) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return String(decoding: try! encoder.encode(text), as: UTF8.self)
    }

    private static func unquote(_ raw: String) -> String? {
        try? JSONDecoder().decode(String.self, from: Data(raw.utf8))
    }

    // MARK: Text

    func text(indent: String = "") -> String {
        let inner = indent + "  "
        switch self {
        case .scalar(let raw): return raw
        case .array(let items):
            if items.isEmpty { return "[]" }
            let body = items.map { inner + $0.text(indent: inner) }.joined(separator: ",\n")
            return "[\n\(body)\n\(indent)]"
        case .object(let members):
            if members.isEmpty { return "{}" }
            let body = members.map { "\(inner)\($0.key): \($0.value.text(indent: inner))" }
                .joined(separator: ",\n")
            return "{\n\(body)\n\(indent)}"
        }
    }

    static func parse(_ text: String) throws -> JSONTree {
        // The system parser refuses anything invalid; the reader below can then stay simple.
        do {
            _ = try JSONSerialization.jsonObject(with: Data(text.utf8), options: .fragmentsAllowed)
        } catch { throw ParseError(description: "not valid JSON") }
        var reader = Reader(bytes: Array(text.utf8))
        return try reader.value()
    }

    private struct Reader {
        let bytes: [UInt8]
        var index = 0

        var current: UInt8? { index < bytes.count ? bytes[index] : nil }

        mutating func skipSpace() {
            while let byte = current, [0x20, 0x09, 0x0a, 0x0d].contains(byte) { index += 1 }
        }

        /// Skips spaces and `byte` when it is next.
        mutating func take(_ byte: Character) -> Bool {
            skipSpace()
            guard current == byte.asciiValue else { return false }
            index += 1
            return true
        }

        mutating func value() throws -> JSONTree {
            if take("{") {
                var members: [Member] = []
                while !take("}") {
                    skipSpace()
                    let key = try string()
                    guard take(":") else { throw unexpected }
                    members.append(Member(key: key, value: try value()))
                    _ = take(",")
                }
                return .object(members)
            }
            if take("[") {
                var items: [JSONTree] = []
                while !take("]") {
                    items.append(try value())
                    _ = take(",")
                }
                return .array(items)
            }
            if current == UInt8(ascii: "\"") { return .scalar(try string()) }
            let start = index
            while let byte = current, !Array(" \t\r\n,]}".utf8).contains(byte) { index += 1 }
            guard index > start else { throw unexpected }
            return .scalar(String(decoding: bytes[start..<index], as: UTF8.self))
        }

        mutating func string() throws -> String {
            guard current == UInt8(ascii: "\"") else { throw unexpected }
            let start = index
            index += 1
            while let byte = current, byte != UInt8(ascii: "\"") {
                index += byte == UInt8(ascii: "\\") ? 2 : 1
            }
            guard current != nil else { throw unexpected }
            index += 1
            return String(decoding: bytes[start..<index], as: UTF8.self)
        }

        var unexpected: ParseError { ParseError(description: "unexpected JSON at byte \(index)") }
    }
}
