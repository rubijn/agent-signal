import Foundation
import Testing

@testable import AgentSignalCore

private func watching(
    source: String?, front: String? = "com.example.term", terminal: String? = "com.example.term",
    reply: String? = nil
) -> Bool {
    let presence = Presence(frontmostApplication: { front }, output: { _, _ in reply })
    let event = Event(agent: "demo", kind: .question, project: "/p", source: source)
    return presence.isWatching(event, environment: terminal.map { ["__CFBundleIdentifier": $0] } ?? [:])
}

@Test func quietOnlyWhenTheTerminalIsFrontmost() {
    #expect(watching(source: "session:s1"))
    #expect(watching(source: nil))
    #expect(!watching(source: "session:s1", front: "com.example.browser"))
    #expect(!watching(source: "session:s1", front: nil))
    #expect(!watching(source: "session:s1", front: nil, terminal: nil))
}

@Test func quietOnlyWhenTheMultiplexerPaneIsActive() {
    func herdr(_ focused: String) -> String {
        #"{"id":"x","result":{"pane":{"pane_id":"w1:p2","focused":\#(focused)},"type":"pane_info"}}"#
    }
    #expect(watching(source: "herdr:w1:p2", reply: herdr("true")))
    #expect(!watching(source: "herdr:w1:p2", reply: herdr("false")))
    #expect(!watching(source: "herdr:w1:p2", reply: "changed format"))
    #expect(!watching(source: "herdr:w1:p2", reply: nil))
    #expect(watching(source: "tmux:%1", reply: "1 1 1\n"))
    #expect(!watching(source: "tmux:%1", reply: "1 0 1\n"))
    #expect(!watching(source: "tmux:%1", reply: nil))
}
