// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Kubo",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Kubo",
            path: "Sources/Kubo"
        ),
        .testTarget(
            name: "KuboTests",
            dependencies: ["Kubo"],
            path: "Tests/KuboTests"
        ),
    ]
)
