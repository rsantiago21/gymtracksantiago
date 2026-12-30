#!/usr/bin/env bash
# GymTrack para iPhone.
#   ./run.sh        copia la web, compila e instala en el iPhone conectado por USB
#   ./run.sh ipa    copia la web y crea xtool/GymTrack.ipa (para SideStore)
#   GYMTRACK_UDID=<id> ./run.sh   instala en ese iPhone, si xtool acepta --udid
set -euo pipefail
cd "$(dirname "$0")"
./scripts/copy-web.sh
if [ "${1:-}" = "ipa" ]; then
  xtool dev build --ipa
  echo "Listo: $(pwd)/xtool/GymTrack.ipa"
elif [ -n "${GYMTRACK_UDID:-}" ] && xtool dev --help 2>&1 | grep -q -- '--udid'; then
  # GYMTRACK_UDID: el iPhone que elegiste en el instalador de Windows (ios/windows).
  xtool dev --udid "$GYMTRACK_UDID"
else
  xtool dev
fi
