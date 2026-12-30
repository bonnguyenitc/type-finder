// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TypeFinder",
    defaultLocalization: "vi",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(name: "TypeFinder"),
        .testTarget(name: "TypeFinderTests", dependencies: ["TypeFinder"]),
    ]
)
