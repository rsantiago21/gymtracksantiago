#!/usr/bin/env bash
# GymTrack nativo.
#   ./run.sh        compila e instala en el iPhone conectado por USB
#   ./run.sh ipa    crea xtool/GymTrackNative.ipa (para SideStore)
#   GYMTRACK_UDID=<id> GYMTRACK_CONN=usb|network ./run.sh   ese iPhone, por cable o Wi-Fi
set -euo pipefail
cd "$(dirname "$0")"
./scripts/copy-icon.sh
if [ "${1:-}" = "ipa" ]; then
  xtool dev build --ipa
  echo "Listo: $(pwd)/xtool/GymTrackNative.ipa"
elif [ -n "${GYMTRACK_UDID:-}${GYMTRACK_CONN:-}" ] && xtool dev run --help 2>&1 | grep -q -- '--udid'; then
  # Lo usa el instalador de Windows (ios/windows): qué iPhone y si va por cable o Wi-Fi.
  args=()
  [ -n "${GYMTRACK_UDID:-}" ] && args+=(--udid "$GYMTRACK_UDID")
  case "${GYMTRACK_CONN:-}" in
    usb) args+=(--usb) ;;
    network) args+=(--network) ;;
  esac
  xtool dev run "${args[@]}"
else
  xtool dev
fi
