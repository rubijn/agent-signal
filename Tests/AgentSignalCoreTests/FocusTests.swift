import Foundation
import Testing

@testable import AgentSignalCore

@Test func clickCommandSurvivesTheShell() throws {
    let event = Event(agent: "demo", kind: .done, project: "/p", source: "tmux:%1'; echo no")
    let environment = ["__CFBundleIdentifier": "com.example.term", "TMUX": "/tmp/a b,1,0", "OTHER": "x"]
    let command = try #require(
        Focus.clickCommand(for: event, executable: "/bin/echo", environment: environment))
    #expect(!command.contains("OTHER"))
    #expect(try runProcess("/bin/sh", ["-c", command], timeout: 3)
        == "focus --app com.example.term --source tmux:%1'; echo no\n")
    #expect(Focus.clickCommand(for: event, executable: "/bin/echo", environment: [:]) == nil)
}

@Test func focusShowsTheTerminalThenThePane() {
    #expect(Focus.commands(application: "a.b", source: nil) == [["open", "-b", "a.b"]])
    #expect(Focus.commands(application: "a.b", source: "session:s1").count == 1)
    #expect(Focus.commands(application: "a.b", source: "herdr:w1:p2").last == ["herdr", "agent", "focus", "w1:p2"])
    #expect(Focus.commands(application: "a.b", source: "tmux:%1").last == ["tmux", "select-pane", "-t", "%1"])
}
