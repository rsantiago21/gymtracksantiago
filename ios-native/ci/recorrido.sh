#!/usr/bin/env bash
# Corre las pruebas que usan la app (Recorrido.swift). Uso: recorrido.sh <carpeta> [prueba...]
set -uo pipefail
out="$1"; shift
mkdir -p "$out"; rm -rf /tmp/gymtrack-recorrido
udid=$(xcrun simctl list devices booted -j | python3 -c 'import json,sys; print([x["udid"] for v in json.load(sys.stdin)["devices"].values() for x in v][0])')
id=com.rsantiago21.gymtrack.nativo
xcrun simctl privacy "$udid" grant location "$id"
xcrun simctl spawn "$udid" defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true
# Alguien caminando a 2 m/s por San José, ida y vuelta.
p="9.9340,-84.0780 9.9352,-84.0772 9.9366,-84.0775 9.9378,-84.0760 9.9390,-84.0748 9.9402,-84.0752"
xcrun simctl location "$udid" start --speed=2 --interval=1 $p $(echo $p | tr ' ' '\n' | tail -r | tr '\n' ' ')
only=(); for t in "$@"; do only+=("-only-testing:GymTrackUI/Recorrido/$t"); done
args=(-project sim/Sim.xcodeproj -scheme GymTrackSim -destination "id=$udid" -derivedDataPath build-sim ARCHS="$(uname -m)" CODE_SIGN_IDENTITY=-)
xcodebuild build-for-testing "${args[@]}" > recorrido-armar.log 2>&1 || { grep -E "error:" recorrido-armar.log | sort -u | head -40; tail -5 recorrido-armar.log; exit 1; }
if [ -n "${PAQUETE:-}" ]; then
  # La app tal como la arma xtool (como en la PC), no la de Xcode.
  sim=build-sim/Build/Products/Debug-iphonesimulator/GymTrackSim.app
  rm -rf "${sim:?}"; cp -R "$PAQUETE" "$sim"; echo "Probando el paquete de xtool"
fi
again=(); [ -z "${REPETIR:-}" ] || again=(-retry-tests-on-failure -test-iterations 2)
xcodebuild test-without-building "${args[@]}" -parallel-testing-enabled NO ${again[@]+"${again[@]}"} ${only[@]+"${only[@]}"} > recorrido.log 2>&1
st=$?
grep -E "Recorrido.swift:[0-9]+: error|Test Case .*(passed|failed)|error:" recorrido.log | sort -u | head -80
cp /tmp/gymtrack-recorrido/* "$out/" 2>/dev/null
# Con la pantalla bloqueada: qué hizo iOS con los botones.
if [[ " $* " == *Bloqueo* ]]; then
  xcrun simctl spawn "$udid" log show --last 12m --style compact --info --debug --predicate 'eventMessage CONTAINS "RouteIntent" OR eventMessage CONTAINS "SetIntent" OR eventMessage CONTAINS "RestIntent" OR (process == "linkd" AND eventMessage CONTAINS "gymtrack")' 2>/dev/null | cut -c1-600 | tail -400 > "$out/botones.txt"
fi
for f in "$out"/test*.jpg; do sips -Z 1100 "$f" >/dev/null; done
find ~/Library/Logs/DiagnosticReports -name '*GymTrack*' -mmin -60 -exec cp {} "$out/" \; 2>/dev/null
[ $st = 0 ] || tail -5 recorrido.log
exit $st
