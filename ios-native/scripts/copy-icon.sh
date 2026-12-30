#!/usr/bin/env bash
# Copia de la web el ícono y los dibujos de los ejercicios.
set -euo pipefail
cd "$(dirname "$0")/.."      # carpeta ios-native/
cp ../assets/icons/icon-maskable-512.png ./AppIcon.png
# Dibujos de los ejercicios (los mismos de la web).
rm -rf ./ejercicios && cp -R ../assets/ejercicios ./ejercicios
