#!/usr/bin/env bash
# Prepara lo que va suelto dentro de la app: el ícono y los dibujos de los
# ejercicios y las voces (los mismos de la web).
set -euo pipefail
cd "$(dirname "$0")/.."      # carpeta ios-native/
cp Icono.png AppIcon.png
rm -rf ./ejercicios && cp -R ../assets/ejercicios ./ejercicios
rm -rf ./voz && cp -R ../assets/voz ./voz
