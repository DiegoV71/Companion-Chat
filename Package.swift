// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "CompanionChat",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "CompanionChat", targets: ["CompanionChat"]),
    ],
    targets: [
        .executableTarget(name: "CompanionChat", path: "src/CompanionChat"),
    ]
)
