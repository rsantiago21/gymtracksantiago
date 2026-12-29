#!/usr/bin/env bash
# GymTrack para iPhone.
#   ./run.sh        copia la web, compila e instala en el iPhone conectado por USB
#   ./run.sh ipa    copia la web y crea xtool/GymTrack.ipa (para SideStore)
set -euo pipefail
cd "$(dirname "$0")"
./scripts/copy-web.sh
if [ "${1:-}" = "ipa" ]; then
  xtool dev build --ipa
  echo "Listo: $(pwd)/xtool/GymTrack.ipa"
else
  xtool dev
fi
