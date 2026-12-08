// swift-tools-version: 5.9
// SPDX-License-Identifier: AGPL-3.0-only
import PackageDescription

let package = Package(
    name: "NikaidoKit",
    platforms: [.iOS(.v17)],
    products: [.library(name: "NikaidoKit", targets: ["NikaidoKit"])],
    targets: [
        .target(name: "NikaidoKit", path: "Sources/NikaidoKit")
    ]
)
