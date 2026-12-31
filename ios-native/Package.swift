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
        .target(name: "GymTrackShared", dependencies: ["GymTrackCore"], path: "Sources/GymTrackShared"),
        .target(name: "GymTrackNative", dependencies: ["GymTrackCore", "GymTrackShared"], path: "Sources/GymTrackNative"),
        .target(name: "GymTrackWidgets", dependencies: ["GymTrackCore", "GymTrackShared"], path: "Sources/GymTrackWidgets",
                // En Linux (la PC), xtool junta el código en un archivo del que el enlazador solo saca lo
                // que alguien nombra, y a la extensión se entra por _NSExtensionMain: sin esto quedaba VACÍA
                // y no salía nada en la pantalla bloqueada (xtool, issue 313). Lo revisa ci/enlace.sh.
                linkerSettings: [.unsafeFlags(["-Xlinker", "-u", "-Xlinker", "_main"])]),
    ],
    swiftLanguageModes: [.v5]
)
