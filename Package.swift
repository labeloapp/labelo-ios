// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Labelo-iOS",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v17),
    ],
    dependencies: [
        .package(url: "https://github.com/pointfreeco/swift-composable-architecture.git", from: "1.27.1"),
        .package(url: "https://github.com/googleads/swift-package-manager-google-mobile-ads.git", from: "13.13.0"),
        .package(url: "https://github.com/googleads/swift-package-manager-google-user-messaging-platform.git", from: "3.1.0"),
    ]
)
