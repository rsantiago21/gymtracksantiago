#!/usr/bin/env bash
# Xcode arma la lista de botones de la pantalla bloqueada (App Intents) al
# compilar; xtool no. Esa lista va guardada en AppIntents/Metadata.appintents.
# Acá se compara la guardada con la que arma Xcode.
set -euo pipefail
xc="build/Build/Products/Debug-iphoneos/GymTrackShared.appintents/Metadata.appintents"
[ -d "$xc" ] || { echo "Xcode no armó la lista"; find build/Build/Products -name '*.appintents'; exit 1; }
rm -rf intents-xcode; cp -R "$xc" intents-xcode
ls -la intents-xcode; cat intents-xcode/*
python3 - <<'P'
import json,sys,os
def acts(p):
    try: return json.load(open(p+'/extract.actionsdata')).get('actions',{})
    except OSError: return None
a,b=acts('AppIntents/Metadata.appintents'),acts('intents-xcode')
key=lambda d:{k:(v.get('identifier'),v.get('mangledTypeName') or v.get('mangledTypeNameV2')) for k,v in (d or {}).items()}
if a is None: print('AVISO: todavía no hay lista guardada'); sys.exit(0)
if key(a)!=key(b): print('La lista guardada no coincide con la de Xcode:',key(a),key(b)); sys.exit(1)
print('Lista de botones al día')
P
