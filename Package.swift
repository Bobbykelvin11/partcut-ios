// swift-tools-version:5.9
// Lets CI (and any Mac or Linux box) run the pure-Swift core unit tests with `swift test`.
// The iOS app itself is built by XcodeGen + xcodebuild (Shared/Core is compiled straight into it).
import PackageDescription

let package = Package(
    name: "PartCutCore",
    platforms: [.macOS(.v13), .iOS(.v16)],
    targets: [
        .target(name: "PartCutCore", path: "Shared/Core"),
        .testTarget(name: "PartCutCoreTests", dependencies: ["PartCutCore"], path: "Tests/PartCutCoreTests"),
    ]
)
