# Botones de la pantalla bloqueada

`Metadata.appintents` es la lista de botones (Pausar, Seguir, Serie hecha, +15 s)
que iOS lee para saber qué hacer al tocarlos con la pantalla bloqueada. Xcode la
arma solo; xtool no. Por eso va guardada acá y `xtool.yml` la copia en la app.

Si cambian los `Intent` de `Sources/GymTrackShared/Activities.swift`, el paso
"Botones de la pantalla bloqueada" de GitHub falla y muestra la lista nueva en
el registro: hay que copiarla acá.
