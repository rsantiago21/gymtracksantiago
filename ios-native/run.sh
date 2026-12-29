#!/usr/bin/env bash
# GymTrack nativo.
#   ./run.sh        compila e instala en el iPhone conectado por USB
#   ./run.sh ipa    crea xtool/GymTrackNative.ipa (para SideStore)
set -euo pipefail
cd "$(dirname "$0")"
./scripts/copy-icon.sh
if [ "${1:-}" = "ipa" ]; then
  xtool dev build --ipa
  echo "Listo: $(pwd)/xtool/GymTrackNative.ipa"
else
  xtool dev
fi
