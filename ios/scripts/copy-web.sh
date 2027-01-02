#!/usr/bin/env bash
# Copia la app web (la carpeta de arriba) dentro de ios/Web, para que vaya
# adentro de la app de iPhone y abra sin esperar a internet.
# Se corre solo desde ./run.sh; también se puede correr a mano.
set -euo pipefail

cd "$(dirname "$0")/.."          # carpeta ios/
REPO=".."

if [ ! -f "$REPO/index.html" ]; then
  echo "No encuentro index.html en la carpeta de arriba. ¿Estás dentro de gymtracksantiago/ios?" >&2
  exit 1
fi

rm -rf ./Web
mkdir -p ./Web

# Archivos de la app web (lo mismo que publica Vercel, sin lo del servidor).
for f in index.html reset-password.html style.css app.js config.js supabase-client.js manifest.webmanifest sw.js; do
  cp "$REPO/$f" ./Web/
done
cp -R "$REPO/js" ./Web/js
cp -R "$REPO/assets" ./Web/assets
# Las imágenes de arranque son solo para la versión de Safari.
rm -rf ./Web/assets/splash
# Las voces grabadas: en esta app habla la voz del teléfono.
rm -rf ./Web/assets/voz

# Ícono de la app
cp "$REPO/assets/icons/icon-maskable-512.png" ./AppIcon.png

# Para saber qué versión de la web va dentro
(git -C "$REPO" rev-parse --short HEAD 2>/dev/null || echo "sin-git") > ./Web/native-build.txt

echo "Web copiada en ios/Web ($(du -sh ./Web | cut -f1))."
