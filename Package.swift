// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Trove",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Trove", targets: ["Trove"])
    ],
    dependencies: [
        // Sparkle: in-app auto-updates. Works on the free (ad-hoc, un-notarized) path via its own
        // EdDSA update signatures — independent of Apple notarization. See RELEASE.md.
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
        // PermissionFlow: opens the right System Settings privacy pane with a floating, draggable
        // app card beside it — the Accessibility guide. Resources ship in its own bundle (see
        // scripts/package-app.sh).
        .package(url: "https://github.com/jaywcjlove/PermissionFlow", from: "2.11.4")
    ],
    targets: [
        .executableTarget(
            name: "Trove",
            dependencies: [
                .product(name: "Sparkle", package: "Sparkle"),
                .product(name: "PermissionFlow", package: "PermissionFlow")
            ],
            // Interface copy, one .lproj per language. SwiftPM builds it into Trove_Trove.bundle;
            // code reads it through `Bundle.module` (scripts/package-app.sh copies the bundle in).
            resources: [.process("Localization")]
        ),
        .testTarget(
            name: "TroveTests",
            dependencies: ["Trove"]
        )
    ]
)
