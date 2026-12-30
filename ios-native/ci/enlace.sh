#!/usr/bin/env bash
# ¿La extensión de la pantalla bloqueada queda con código adentro al armarla en
# Linux? Ahí xtool junta el código en un archivo .a y entra por _NSExtensionMain:
# si nadie nombra a main, el enlazador deja la extensión vacía y el iPhone no
# muestra nada (xtool, issue 313). Se enlaza una extensión de mentira igual que
# xtool, con las opciones que tiene GymTrackWidgets en Package.swift.
set -euo pipefail
cd "$(dirname "$0")/.."
flags=$(sed -n '/name: "GymTrackWidgets", dependencies/,/]),/p' Package.swift | grep unsafeFlags | grep -o '"[^"]*"' | tr -d '"' | grep -v '^-Xlinker$' | tr '\n' ' ' || true)
echo "Opciones de GymTrackWidgets: ${flags:-ninguna}"
bin=$(dirname "$(readlink -f "$(command -v clang)")")
d=$(mktemp -d); cd "$d"
echo 'int hola(void){return 7;} int main(void){return hola();}' > w.c; : > stub.c
for f in w stub; do clang -target arm64-apple-ios17.0 -c $f.c -o $f.o; done
"$bin/llvm-ar" --format=darwin rcs w.a w.o
tbd() { printf -- "--- !tapi-tbd\ntbd-version: 4\ntargets: [ arm64-ios ]\ninstall-name: '%s'\nexports:\n  - targets: [ arm64-ios ]\n    symbols: [ %s ]\n...\n" "$2" "$3" > "$1"; }
tbd f.tbd /System/Library/Frameworks/Foundation.framework/Foundation _NSExtensionMain
tbd s.tbd /usr/lib/libSystem.B.dylib dyld_stub_binder
# El de Ubuntu: el que trae Swift no enlaza para iPhone (xtool trae el suyo, también lld).
# shellcheck disable=SC2086
ld64.lld-18 -arch arm64 -platform_version ios 17.0 27.1 -dead_strip -e _NSExtensionMain $flags stub.o w.a f.tbd s.tbd -o ext
"$bin/llvm-nm" ext
if "$bin/llvm-nm" ext | grep -q ' T _main$'; then echo "Bien: la extensión trae su código"; else echo "MAL: la extensión queda vacía"; exit 1; fi
