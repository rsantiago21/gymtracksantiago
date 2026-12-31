#!/bin/bash
# ¿Por qué simctl deja la app en el logo? Base (main) contra widgets, y formas de abrir.
mkdir -p out; id=com.rsantiago21.gymtrack.nativo
udid=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
d=json.load(sys.stdin)["devices"]
c=[(k,x["name"],x["udid"]) for k,v in d.items() if "iOS" in k for x in v if x["name"] in ("iPhone 17","iPhone 16","iPhone 15")]
c.sort(); print(c[-1][2]); print(c[-1],file=sys.stderr)')
export SIMCTL_CHILD_GYMTRACK_DEMO=1 SIMCTL_CHILD_GYMTRACK_PANTALLA=inicio
foto(){ xcrun simctl io $udid screenshot --type=jpeg out/$1.jpg >/dev/null 2>&1; echo "$(date +%T) $1 $(stat -f %z out/$1.jpg)" | tee -a out/tamanos.txt; }
encender(){ xcrun simctl shutdown $udid 2>/dev/null; sleep 3; xcrun simctl boot $udid; xcrun simctl bootstatus $udid -b >/dev/null; }
encender
# Recién prendido y abrir ya, dos veces cada una.
for vez in 1 2; do for v in base widgets; do
  app=ios-native/build-sim/Build/Products/Debug-iphonesimulator/GymTrackSim.app; [ $v = base ] && app=base/$app
  xcrun simctl uninstall $udid $id; xcrun simctl install $udid "$app"; xcrun simctl privacy $udid grant location $id
  encender; n=$v-$vez; xcrun simctl launch $udid $id; ini=$(date +%s)
  for t in 6 15 30 60; do e=$((ini+t-$(date +%s))); [ $e -gt 0 ] && sleep $e; foto $n-$t; [ $t = 6 ] && { p=$(xcrun simctl spawn $udid launchctl list | awk '/gymtrack.nativo/{print $1;exit}'); [ -n "$p" ] && sample $p 1 -file out/$n-pila.txt >/dev/null 2>&1; }; done
done; done
