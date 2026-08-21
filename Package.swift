// swift-tools-version:5.7
import PackageDescription

let package = Package(
    name: "Camp",
    platforms: [.iOS(.v15), .macOS(.v12), .tvOS(.v15), .watchOS(.v8)],
    products: [
        .library(name: "Camp", targets: ["Camp"]),
    ],
    targets: [
        .target(name: "Camp", path: "Sources/Camp"),
    ]
)
