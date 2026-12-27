// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "CalendarNotifier",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "NotifierCore"),
        .executableTarget(name: "CalendarNotifier", dependencies: ["NotifierCore"]),
        .testTarget(name: "NotifierCoreTests", dependencies: ["NotifierCore"]),
        .testTarget(name: "CalendarNotifierTests", dependencies: ["CalendarNotifier"]),
    ]
)
