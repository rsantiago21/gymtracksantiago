// swift-tools-version: 6.0
// GymTrack para iPhone, hecho con xtool (https://github.com/xtool-org/xtool).
// Se compila con:  ./run.sh   (ver LEEME-iPhone.md)

import PackageDescription

let package = Package(
    name: "GymTrack",
    platforms: [
        .iOS(.v17),
    ],
    products: [
        // xtool convierte esta librería en la app (.app / .ipa).
        .library(
            name: "GymTrack",
            targets: ["GymTrack"]
        ),
    ],
    targets: [
        .target(
            name: "GymTrack",
            path: "Sources/GymTrack"
        ),
    ],
    // Modo Swift 5: menos avisos de concurrencia estricta con UIKit/WebKit.
    swiftLanguageModes: [.v5]
)
