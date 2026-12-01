// swift-tools-version: 5.9

import PackageDescription

let package = Package(
  name: "twin3d",
  platforms: [
    .iOS("13.0"),
    .macOS("10.15"),
  ],
  products: [
    .library(name: "twin3d", targets: ["twin3d"])
  ],
  dependencies: [],
  targets: [
    .target(name: "twin3d", dependencies: [])
  ]
)
