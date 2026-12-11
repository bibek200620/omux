// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PairingCompatibility",
    platforms: [.macOS(.v14)],
    dependencies: [.package(name: "sessions", path: Context.environment["PAIRING_PACKAGE_PATH"]!)],
    targets: [
        .executableTarget(
            name: "PairingCompatibility",
            dependencies: [.product(name: "OmuxSessions", package: "sessions")],
            path: "Swift"
        ),
    ]
)
