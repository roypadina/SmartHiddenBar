// swift-tools-version:6.0
// QA test package (padina-qa): the app is built by ../build.sh with swiftc; this package compiles only the app's pure
// source files (symlinked into Sources/SHBCore) so XCTest scenario tests can import them. Run through ../Scripts/qa.sh.
import PackageDescription

let package = Package(
    name: "SHBQA",
    platforms: [.macOS("27.0")],
    targets: [
        .target(name: "SHBCore", path: "Sources/SHBCore", swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "SHBQATests", dependencies: ["SHBCore"], path: "Tests/SHBQATests", swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
