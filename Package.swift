// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "WeChatPriorityNotifier",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(
            name: "WeChatPriorityNotifierApp",
            targets: ["WeChatPriorityNotifierApp"]
        ),
        .executable(
            name: "wechat-priority-notifier-selftest",
            targets: ["WeChatPriorityNotifierCoreSelfTests"]
        ),
        .library(
            name: "WeChatPriorityNotifierCore",
            targets: ["WeChatPriorityNotifierCore"]
        )
    ],
    targets: [
        .target(
            name: "WeChatPriorityNotifierCore",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "WeChatPriorityNotifierApp",
            dependencies: ["WeChatPriorityNotifierCore"],
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "WeChatPriorityNotifierCoreSelfTests",
            dependencies: ["WeChatPriorityNotifierCore"],
            path: "Tests/WeChatPriorityNotifierCoreSelfTests",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        )
    ]
)
