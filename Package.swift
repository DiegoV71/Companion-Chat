// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "CompanionChat",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "CompanionChat", targets: ["CompanionChat"]),
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.0"),
        .package(url: "https://github.com/airbnb/lottie-spm.git", exact: "4.5.2"),
    ],
    targets: [
        .executableTarget(
            name: "CompanionChat",
            dependencies: [
                .product(name: "Sparkle", package: "Sparkle"),
                .product(name: "Lottie", package: "lottie-spm")
            ],
            path: "src/CompanionChat",
            resources: [.copy("PageScripts")],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
    ]
)
