// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "agent-signal",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "agent-signal", targets: ["agent-signal"])],
    targets: [
        .target(name: "AgentSignalCore"),
        .executableTarget(name: "agent-signal", dependencies: ["AgentSignalCore"]),
        .testTarget(name: "AgentSignalCoreTests", dependencies: ["AgentSignalCore", "agent-signal"]),
    ]
)
