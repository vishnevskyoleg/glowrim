// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Warmwire",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "Warmwire",
            path: "Sources/Warmwire",
            exclude: ["Resources"]
        )
    ]
)
