// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Encoche",
    platforms: [.macOS("14.2")],
    targets: [.executableTarget(name: "Encoche"), .testTarget(name: "EncocheTests", dependencies: ["Encoche"])]
)
