#!/usr/bin/env bash
# Copia el ícono de la web para la app nativa.
set -euo pipefail
cd "$(dirname "$0")/.."      # carpeta ios-native/
cp ../assets/icons/icon-maskable-512.png ./AppIcon.png
