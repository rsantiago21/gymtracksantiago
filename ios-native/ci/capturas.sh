#!/usr/bin/env bash
# Abre la app en un iPhone simulado con datos de mentira y saca una foto de
# cada pantalla. Uso: capturas.sh <GymTrackSim.app> <carpeta> [pantalla...]
set -uo pipefail
app="$1"; out="$2"; shift 2
mkdir -p "$out"
id=com.rsantiago21.gymtrack.nativo
udid=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
d=json.load(sys.stdin)["devices"]
c=[(k,x["name"],x["udid"]) for k,v in d.items() if "iOS" in k for x in v if x["name"] in ("iPhone 17","iPhone 16","iPhone 15")]
c.sort(); print(c[-1][2]); print(c[-1],file=sys.stderr)')
xcrun simctl boot "$udid"; xcrun simctl bootstatus "$udid" -b >/dev/null
xcrun simctl status_bar "$udid" override --time 9:41 --batteryState charged --batteryLevel 100
find "$app" -name "*.appintents" -o -name Assets.car | sed "s#$app##"
xcrun simctl install "$udid" "$app" || exit 1
xcrun simctl privacy "$udid" grant location "$id"
xcrun simctl location "$udid" set 9.8645,-83.9204
# Las Mac Intel de GitHub van mucho más lentas.
lento=1; [ "$(uname -m)" = x86_64 ] && lento=3
fail=0
# "inicio@light" abre con ese tema; "inicio@light+" además con letra grande.
for s in "$@"; do
  base="${s%%@*}"; tema=""; [[ "$s" == *@* ]] && tema="${s#*@}"
  letra=large; [[ "$tema" == *+ ]] && letra=accessibility-large; tema="${tema%+}"
  xcrun simctl ui "$udid" content_size "$letra"
  xcrun simctl terminate "$udid" "$id" 2>/dev/null
  env SIMCTL_CHILD_GYMTRACK_DEMO=1 SIMCTL_CHILD_GYMTRACK_PANTALLA="$base" ${tema:+SIMCTL_CHILD_GYMTRACK_TEMA=$tema} \
    xcrun simctl launch --stdout="$PWD/$out/$s.log" --stderr="$PWD/$out/$s.err" "$udid" "$id" || { fail=1; continue; }
  # Las que hacen un video necesitan más tiempo.
  case "$s" in *-video) sleep 200;; widgets*) sleep 30;; rutas*) sleep $((14*lento));; *) sleep $((${ESPERA:-6}*lento));; esac
  vivas=$(xcrun simctl spawn "$udid" launchctl list)
  if [[ "$vivas" != *"$id"* ]]; then echo "SE CERRÓ en $s"; tail -20 "$out/$s.err"; fail=1; fi
  xcrun simctl io "$udid" screenshot --type=jpeg "$out/$s.jpg" >/dev/null 2>&1
  sips -Z 1100 "$out/$s.jpg" >/dev/null
done
xcrun simctl ui "$udid" content_size large
cp "$(xcrun simctl get_app_container "$udid" "$id" data)"/Documents/*.jpg "$out/" 2>/dev/null
find ~/Library/Logs/DiagnosticReports -name '*GymTrack*' -newer "$app" -exec cp {} "$out/" \; 2>/dev/null
exit $fail
