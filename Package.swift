// swift-tools-version: 6.0
//
// TokChat for iOS: a TikTok messages client with the For You feed switched off. See docs/ARCHITECTURE.md.
//
// Targets:
//   TokChatCore  Foundation-only URL routing (feed / video / short link / messages / external) and player URLs
//   TokChat      the iOS app (SwiftUI + WebKit)
//
// Every file in Sources/TokChat is wrapped in `#if os(iOS)`, so plain `swift build` / `swift test` work on Linux
// and only TokChatCore is compiled and tested there.

import PackageDescription

let package = Package(
    name: "TokChat",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        // xtool: exactly one library product = the app.
        .library(name: "TokChat", targets: ["TokChat"]),
    ],
    targets: [
        .target(name: "TokChatCore"),
        .target(name: "TokChat", dependencies: ["TokChatCore"]),
        .testTarget(name: "TokChatCoreTests", dependencies: ["TokChatCore"]),
    ]
)
