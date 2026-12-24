// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CalendarNotifier",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "NotifierCore"),
        .executableTarget(name: "CalendarNotifier", dependencies: ["NotifierCore"]),
        .testTarget(name: "NotifierCoreTests", dependencies: ["NotifierCore"]),
    ]
)
