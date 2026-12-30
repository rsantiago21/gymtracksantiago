#!/usr/bin/env bash
# Arma Arranque/Assets.car (fondo negro y logo mientras abre la app) desde
# ci/Arranque.xcassets. Solo una Mac puede: xtool copia el que está guardado.
# Con "--mostrar" lo deja en el registro para guardarlo en el repo.
set -euo pipefail
out=$(mktemp -d)
xcrun actool ci/Arranque.xcassets --compile "$out" --platform iphoneos --minimum-deployment-target 17.0 --target-device iphone >/dev/null
names() { xcrun assetutil --info "$1" | python3 -c 'import json,sys; print(sorted({x["Name"] for x in json.load(sys.stdin) if "Name" in x}))'; }
echo "nuevo: $(names "$out/Assets.car")"
[ -f Arranque/Assets.car ] && echo "guardado: $(names Arranque/Assets.car)"
if [ "${1:-}" = --mostrar ] || [ ! -f Arranque/Assets.car ]; then echo "ASSETS-INICIO"; base64 -i "$out/Assets.car" | fold -w 200; echo "ASSETS-FIN"; exit 0; fi
[ "$(names "$out/Assets.car")" = "$(names Arranque/Assets.car)" ]
