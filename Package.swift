// swift-tools-version: 5.9
import PackageDescription

let package = Package(name: "WisperNoteCore", platforms: [.macOS(.v14)], targets: [
    .target(name: "WisperNoteCore", path: "Core"),
    .testTarget(name: "WisperNoteCoreTests", dependencies: ["WisperNoteCore"], path: "Tests/Core")
])
