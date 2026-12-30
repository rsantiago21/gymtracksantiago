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
xcrun simctl install "$udid" "$app" || exit 1
xcrun simctl privacy "$udid" grant location "$id"
xcrun simctl location "$udid" set 9.8645,-83.9204
fail=0
for s in "$@"; do
  xcrun simctl terminate "$udid" "$id" 2>/dev/null
  SIMCTL_CHILD_GYMTRACK_DEMO=1 SIMCTL_CHILD_GYMTRACK_PANTALLA="$s" \
    xcrun simctl launch --stdout="$PWD/$out/$s.log" --stderr="$PWD/$out/$s.err" "$udid" "$id" || { fail=1; continue; }
  # Las que hacen un video necesitan más tiempo.
  case "$s" in *-video) sleep 200;; rutas*) sleep 14;; *) sleep "${ESPERA:-6}";; esac
  vivas=$(xcrun simctl spawn "$udid" launchctl list)
  if [[ "$vivas" != *"$id"* ]]; then echo "SE CERRÓ en $s"; tail -20 "$out/$s.err"; fail=1; fi
  xcrun simctl io "$udid" screenshot --type=jpeg "$out/$s.jpg" >/dev/null 2>&1
  sips -Z 1100 "$out/$s.jpg" >/dev/null
done
cp "$(xcrun simctl get_app_container "$udid" "$id" data)"/Documents/*.jpg "$out/" 2>/dev/null
find ~/Library/Logs/DiagnosticReports -name '*GymTrack*' -newer "$app" -exec cp {} "$out/" \; 2>/dev/null
exit $fail
