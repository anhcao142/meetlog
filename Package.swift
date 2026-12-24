// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Meetlog",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "MeetlogCore"),
        .target(name: "MeetlogAudio", dependencies: ["MeetlogCore"]),
        .target(name: "MeetlogSpeech", dependencies: ["MeetlogCore"]),
        .executableTarget(name: "Meetlog", dependencies: ["MeetlogCore", "MeetlogAudio", "MeetlogSpeech"]),
        .testTarget(name: "MeetlogCoreTests", dependencies: ["MeetlogCore"]),
        .testTarget(name: "MeetlogAudioTests", dependencies: ["MeetlogAudio"]),
        .testTarget(name: "MeetlogSpeechTests", dependencies: ["MeetlogSpeech"]),
    ]
)
