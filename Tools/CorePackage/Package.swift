// swift-tools-version:5.9
//
// HuddleCore as a Swift package. This is what the Linux build box compiles and tests
// (`bash Tools/test.sh`); it also works on a Mac. The app itself is built from
// `Agent Huddle.xcodeproj`, which compiles the very same Core files into the app target.
// It lives HERE, not at the repo root, on purpose (xcode-project-from-linux skill, §4b): a root
// Package.swift makes Xcode (opened on the folder) and VS Code pick a windowless CLI instead of
// the app. Sources/ and Tests/ are symlinks to the real folders.
//
import PackageDescription

let package = Package(
    name: "AgentHuddleCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "HuddleCore", targets: ["HuddleCore"]),
    ],
    targets: [
        .target(name: "HuddleCore", path: "Sources/HuddleCore"),
        .testTarget(name: "HuddleCoreTests", dependencies: ["HuddleCore"], path: "Tests/HuddleCoreTests"),
    ]
)
