# Guía para trabajar en la app nativa

App de iPhone 100 % nativa (SwiftUI, iOS 17+, Swift 5), sin web adentro. Hace lo
mismo que la web (`js/`, que es la referencia de comportamiento, textos y
cuentas) con la misma cuenta y las mismas tablas de Supabase, y funciona sin
señal. **No se toca nada fuera de `ios-native/`** (y del flujo `.github/workflows/ios-build.yml`).

## Carpetas

- `Sources/GymTrackCore/`: datos y cuentas, solo Foundation. Se compila y se
  prueba en Linux. **Toda la lógica va acá**, no en las pantallas.
- `Sources/GymTrackNative/`: pantallas y lo del iPhone.
  - `App/` base: `Kit.swift` (piezas: Card, SectionTitle, StatCell, EmptyNote,
    `.buttonStyle(.primary/.secondary/.danger)`, Segments, NumberField, `.box()`,
    SheetPage, Bar, Haptics, ShareSheet, `.glass()`), `Theme.swift` (`@Environment(\.pal)`),
    `Router.swift`, `Stage.swift` (silueta y datos alrededor), `Shell.swift`,
    `Pantallas.swift`, `Notices.swift` (avisos), `Login.swift`.
  - `Datos/`: `Store.shared` (todo lo guardado; ver sus funciones), `Demo`.
  - `Cuerpo/BodyView.swift` y `BodyData.shared` (mapa de calor ya calculado).
  - Una carpeta por sección.
- `Sources/GymTrackShared/`: lo que comparten la app y la pantalla bloqueada.
- `Sources/GymTrackWidgets/`: pantalla bloqueada, Dynamic Island y widgets (`HomeWidgets.swift`). Si agregás un campo a
  `WidgetSnapshot`, que sea opcional: la app nueva puede encontrarse un archivo viejo.
- `Tests/GymTrackCoreTests/`: pruebas. Lo ideal: correr la misma entrada en el
  JS de la web con node, guardar el resultado en `Datos/*.json` y compararlo.

## Reglas

- Textos en español de Costa Rica con voseo, iguales a los de la web. Nada de
  emojis: íconos SF Symbols.
- Colores solo de `pal`. Tiene que verse bien en los tres temas (oscuro, claro,
  negro) y con letra grande. Botones de 44 pt o más.
- Ajustes: `store.settings["clave"]` y `store.setSettings { $0["clave"] = ... }`.
  Es un JSON compartido con la web: **mismas claves y misma forma**, y solo se
  cambia lo tocado. Ojo: cambiar una clave de un objeto grande lo sube entero.
- Pesos guardados en kg; mostrar con `store.units.text(kg)` y guardar con `.toKg`.
- Sin barra encima del teclado (ni flechas ni "Listo"): se cierra tocando afuera.
- El vidrio (`.glass(interactive:)`) va adentro del `label` del botón, nunca por fuera del `Button`.
- Un toque por error no empieza nada: primero se ve, después un botón grande.
- Sin círculos en los botones alrededor del cuerpo.
- Nada caro en `body`: calcular una vez y guardar por `store.version`.
- Cosas que fallan (sin señal, sin permiso) se dicen en una línea clara.
- Comentarios cortos, en español, solo donde haga falta. Código simple.
- Cada vista que se abre con `.sheet` o `.fullScreenCover` usa `SheetPage` o `.themed()`.

## Compilar y probar

- Core (Linux con Docker): `ci/nucleo.sh` (segundos).
- La PC de Santiago usa Xcode 27 y xtool en Linux. Para probar parecido: `mac: xcode-27` y `paquete: true` (la app
  armada por xtool). Lo que cambia al enlazar en Linux solo lo ve `ci/enlace.sh`.
- Pantallas: solo compila en Mac. Flujo de GitHub "iPhone app (compilar)" sobre la
  rama. Con `simular` abre la app en un iPhone simulado con datos de mentira y
  deja fotos en la rama `capturas-nativa/<rama>`.
- `GYMTRACK_DEMO=1` abre sin cuenta y con datos de mentira (`DemoData`), y
  `GYMTRACK_PANTALLA=historial` abre esa pantalla (`DemoScreens` en `Pantallas.swift`;
  cada sección puede leer `Demo.screen` para abrir un estado suyo, p. ej. `historial-detalle`).
