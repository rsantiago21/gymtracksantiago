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
        // La app.
        .library(name: "GymTrackNative", targets: ["GymTrackNative"]),
        // Lo que se ve en la pantalla bloqueada y en la Dynamic Island.
        .library(name: "GymTrackWidgets", targets: ["GymTrackWidgets"]),
    ],
    targets: [
        // Datos y cuentas, sin pantallas: se prueba en cualquier computadora con swift test.
        .target(name: "GymTrackCore", path: "Sources/GymTrackCore"),
        .testTarget(name: "GymTrackCoreTests", dependencies: ["GymTrackCore"], path: "Tests/GymTrackCoreTests", resources: [.copy("Datos")]),
        .target(name: "GymTrackShared", path: "Sources/GymTrackShared"),
        .target(name: "GymTrackNative", dependencies: ["GymTrackCore", "GymTrackShared"], path: "Sources/GymTrackNative"),
        .target(name: "GymTrackWidgets", dependencies: ["GymTrackShared"], path: "Sources/GymTrackWidgets"),
    ],
    swiftLanguageModes: [.v5]
)
