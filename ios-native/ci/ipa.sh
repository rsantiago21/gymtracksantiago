#!/usr/bin/env bash
# Revisa que el .ipa de xtool traiga todo lo que la app necesita.
set -uo pipefail
d=$(mktemp -d); unzip -q "$1" -d "$d"; app=$(ls -d "$d"/Payload/*.app); fail=0
find "$app" -maxdepth 3 -not -path '*/ejercicios/*' | sed "s#$app##"
for f in Metadata.appintents/extract.actionsdata ejercicios voz/mujer-1.bin voz/hombre-1.bin PlugIns Assets.car; do [ -e "$app/$f" ] || { echo "FALTA $f"; fail=1; }; done
echo "Dibujos de ejercicios: $(find "$app/ejercicios" -type f | wc -l)"
ext=$(ls -d "$app"/PlugIns/*.appex | head -1); [ -e "$ext/Metadata.appintents" ] || { echo "FALTA Metadata.appintents en la extensión"; fail=1; }
# La carpeta que comparten la app y los widgets: las dos tienen que pedir el mismo grupo.
for b in "$app" "$ext"; do codesign -d --entitlements - --xml "$b" 2>/dev/null | grep -q 'group.com.rsantiago21.gymtrack.nativo' && echo "Grupo de los widgets: $(basename "$b")" || { echo "FALTA el grupo de los widgets en $(basename "$b")"; fail=1; }; done
for k in CFBundleIdentifier CFBundleDisplayName CFBundleIcons UIBackgroundModes NSSupportsLiveActivities UILaunchScreen; do echo "$k: $(plutil -extract $k json -o - "$app/Info.plist" 2>/dev/null || plutil -extract $k raw -o - "$app/Info.plist")"; done
exit $fail
