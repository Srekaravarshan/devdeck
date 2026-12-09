// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DevDeck",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "DevDeck",
            path: "Sources/DevDeck"
        )
    ],
    swiftLanguageVersions: [.v5]
)
