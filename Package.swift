// swift-tools-version:6.0

import PackageDescription

let package = Package(
  name: "Omnibox",
  platforms: [
    .macOS(.v15),
    .iOS(.v17),
  ],
  products: [
    .library(
      name: "Omnibox",
      targets: ["Omnibox"]
    )
  ],
  dependencies: [
    .package(
      url: "https://github.com/pointfreeco/swift-composable-architecture",
      from: "1.23.1"
    ),
    .package(url: "https://github.com/mathieutozer/swift-design-system.git", from: "0.1.0"),
  ],
  targets: [
    .target(
      name: "Omnibox",
      dependencies: [
        .product(name: "ComposableArchitecture", package: "swift-composable-architecture"),
        .product(name: "DesignSystem", package: "swift-design-system"),
      ]
    ),
    .testTarget(
      name: "OmniboxTests",
      dependencies: ["Omnibox"]
    ),
  ]
)
