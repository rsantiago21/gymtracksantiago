#!/usr/bin/env bash
# Pruebas de GymTrackCore en Linux (el paquete entero no compila ahí: usa SwiftUI).
set -euo pipefail
cd "$(dirname "$0")/.."
d=$(mktemp -d); cp -R Sources Tests "$d/"; cd "$d"
cat > Package.swift <<'P'
// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "Core", targets: [
    .target(name: "GymTrackCore", path: "Sources/GymTrackCore"),
    .testTarget(name: "GymTrackCoreTests", dependencies: ["GymTrackCore"], path: "Tests/GymTrackCoreTests", resources: [.copy("Datos")]),
], swiftLanguageModes: [.v5])
P
swift test
