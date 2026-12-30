// swift-tools-version: 6.0
// GymTrack nativo para iPhone (todo en SwiftUI, sin la web adentro).
// Se compila con xtool:  ./run.sh   (ver README.md)

import PackageDescription

let package = Package(
    name: "GymTrackNative",
    platforms: [
        .iOS(.v17),
    ],
    products: [
        .library(
            name: "GymTrackNative",
            targets: ["GymTrackNative"]
        ),
    ],
    targets: [
        .target(
            name: "GymTrackNative",
            path: "Sources/GymTrackNative"
        ),
    ],
    swiftLanguageModes: [.v5]
)
