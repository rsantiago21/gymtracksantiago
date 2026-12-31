#!/bin/bash
# ¿Por qué simctl deja la app en el logo? Base (main) contra widgets, y formas de abrir.
mkdir -p out; id=com.rsantiago21.gymtrack.nativo
udid=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
d=json.load(sys.stdin)["devices"]
c=[(k,x["name"],x["udid"]) for k,v in d.items() if "iOS" in k for x in v if x["name"] in ("iPhone 17","iPhone 16","iPhone 15")]
c.sort(); print(c[-1][2]); print(c[-1],file=sys.stderr)')
xcrun simctl boot $udid; xcrun simctl bootstatus $udid -b >/dev/null; sleep 30
export SIMCTL_CHILD_GYMTRACK_DEMO=1 SIMCTL_CHILD_GYMTRACK_PANTALLA=inicio
foto(){ xcrun simctl io $udid screenshot --type=jpeg out/$1.jpg >/dev/null 2>&1; echo "$(date +%T) $1 $(stat -f %z out/$1.jpg)" | tee -a out/tamanos.txt; }
probar(){ # nombre, opciones de launch...
  n=$1; shift; xcrun simctl terminate $udid $id 2>/dev/null; sleep 1
  xcrun simctl launch "$@" $udid $id; for t in 4 8 20; do sleep $((t==4?4:t==8?4:12)); foto $n-$t; done
  p=$(xcrun simctl spawn $udid launchctl list | awk '/gymtrack.nativo/{print $1;exit}'); echo "$n pid=$p" >> out/tamanos.txt
  [ -n "$p" ] && sample $p 2 -file out/$n-pila.txt >/dev/null 2>&1
}
for v in base widgets; do
  app=ios-native/build-sim/Build/Products/Debug-iphonesimulator/GymTrackSim.app; [ $v = base ] && app=base/$app
  xcrun simctl uninstall $udid $id; xcrun simctl install $udid "$app"; xcrun simctl privacy $udid grant location $id
  probar $v-salida --stdout="$PWD/out/$v.log" --stderr="$PWD/out/$v.err"
  probar $v-simple
  probar $v-simple2
  xcrun simctl spawn $udid log show --last 3m --style compact --predicate 'process == "SpringBoard" AND eventMessage CONTAINS "gymtrack"' 2>/dev/null | tail -60 | cut -c1-400 > out/$v-springboard.txt
done
