# Progreso de la app nativa completa

Rama: `nativa-completa`. Se entrega **una sola versión**, cuando está todo.

## Listo (compila y tiene pruebas donde se puede)
- Base, entrada, logo nuevo, Inicio con la silueta, Entrenar y el entreno, Rutinas y su editor, ejercicios, Historial.
- Comida, Metas, Apnea, Progreso, medidas, Coach, Perfil, Ajustes con colores, Admin, tutorial.
- Compartir de Rutas: sticker, imagen, video plano y vuelo 3D.
- Rutas: grabación (GPS + barómetro, copia cada 5 s), seguir con avisos, ruta guardada, importar GPX/KML/KMZ/FIT/GZ/ZIP,
  mapa de senderos propio con curvas de nivel, zonas sin señal, copia a la cuenta, entrenamiento en Salud.
- Pantalla bloqueada: ruta, descanso y apnea.

## Probado
- 108 pruebas de `GymTrackCore` (Linux) y la app entera compila para iPhone y la empaqueta xtool, como en la PC.
- En el iPhone simulado, tocando como una persona (`ci/Recorrido.swift`): entreno completo, crear rutina, anotar comida,
  tabla de apnea, temas y colores, todos los menús, grabar una ruta con GPS que se mueve, pausar, guardar, cerrar la app
  a la fuerza y recuperarla, ruta guardada, seguir una ruta, y **Pausar / Seguir con el teléfono bloqueado**.
- Fotos en claro, oscuro, negro y con letra gigante.

## Para después (no está en la web tampoco)
- Compartir la ubicación en vivo (decisión 28 del plan): necesita una tabla y una página en la web.
- Contar las rutas como cardio en "Tu semana".

## Solo se puede confirmar en un iPhone real
- GPS de verdad con la pantalla apagada, botones de la pantalla bloqueada con Face ID, música y voces, cámara, Salud, avisos.
- Subir y bajar datos de la cuenta real (en las pruebas son datos de mentira y un Supabase de mentira).

## Revisión a fondo (30 dic)
Se leyó todo el código por partes y se arreglaron unos 50 errores: cola sin señal con dueño por cuenta, borrar lo que se
estaba subiendo, descanso con el teléfono bloqueado, doble toque, Salud, disco lleno grabando, límite de 8 h del cuadro
de la pantalla bloqueada. Pruebas nuevas: `DatosTests`, `RutasRevisionTests`.

## Primera prueba en el iPhone de verdad (30 dic): seis arreglos
- **Pantalla bloqueada:** en la PC (Linux) la extensión quedaba vacía. Se arregla en `Package.swift` (`-u _main`) y lo
  revisa `ci/enlace.sh`. Armada en una Mac nunca se ve: no vale como prueba.
- **Distancia en cero adentro de la casa:** el filtro no distingue vueltas cortas de estar quieto. Ahora cuentan los pasos
  (`RouteTrack.step`), sin sumar dos veces.
- **Apnea:** encabezado propio en vez de `NavigationStack`, y el vidrio adentro del botón (no por fuera).
- **Ubicación:** se pide al abrir, después de la animación. **Coach y Calculadora:** botones redondos otra vez.
- **Animación al abrir:** `App/Intro.swift`.

## Segunda vuelta en el iPhone (30 dic)
- La pantalla bloqueada ya funciona en el entreno y en las rutas, confirmado en su iPhone.
- **Coach y Calculadora:** fijos encima de la barra (56 pt, borde del color de la app); antes subían con el panel y parecían
  parte de él. Solo se esconden con la lista del entreno abierta, donde taparían los ✓.
- **Apnea en la pantalla bloqueada** (`ApneaLive`, `ApneaLock`): sin botones, para no cambiar la lista de App Intents. Durante
  la sesión la app sigue despierta con un silencio mezclado; si iOS igual la duerme, el cuadro pasa solo a la fase que sigue y
  después hay que abrir la app. El sonido no cambia: lo decide "Sonido continuo con pantalla bloqueada".
- **Coach:** con los datos del usuario va la fecha y la hora de su primer mensaje de hoy (`CoachText.today`, igual que
  `coachToday` en la web). No se ve en el chat; `ai-chat` no cambia.
  Desde el 31 dic van también las reglas (`CoachText.rules`, igual que `COACH_RULES` en la web): solo entrenamiento, y si no
  entiende a qué se refiere, pregunta. Si se cambian, cambiar las dos y `reglas` en `Datos/ajustes-coach.json`.
- **Calculadora:** máximo 500 kg o 1100 lb, 15 discos por lado (30 en máquina), y el dibujo se acomoda al ancho. Igual en la web.

## Tercera vuelta (30 dic): Rutas
- **Inicio de Rutas limpio** (`RutasMapa.home`): donde está él, a unos 2,5 km. Sin permiso o sin posición, todo Costa Rica, y se
  acomoda solo cuando llega la primera, si no movió el mapa. Las rutas guardadas solo se ven al abrirlas. Igual en la web.
- **Fechas:** las dos apps usan el día del teléfono. La prueba que fallaba después de las 6 p. m. comparaba la ruta de prueba
  (que siempre es de hoy) con datos fijos del 30 de diciembre. Las pruebas ya no dependen ni del día ni de la zona.

- **Video de Compartir** (la imagen y el sticker no cambian): la ruta y el perfil van de un solo color, el de la app
  (`VideoLook`), y con el botón Datos él marca qué sale (`VideoDatum`, en `VideoData.swift`; en la web, `share-data.js`).
  Se recuerda en `gymtrack_rutas_video_datos`.
- **La línea quedaba atrás del punto en el 3D:** MapKit la redibuja a su ritmo. Ahora se le pide unas pocas veces por segundo,
  y los últimos 0,7 s de línea y el punto los dibuja la app juntos (`DroneTrail`). Las marcas invisibles `trail` dicen cuánto
  corre el terreno a cada lugar; si el mapa no dice dónde quedó el punto, sale el de respaldo. En la web la línea y el punto
  salen del mismo cuadro: no pasaba.
- También en el 3D: ya no se queda en "Cargando el satélite…" si el mapa no avisa que terminó, cambiar la duración con un video
  hecho no deja la vista previa quieta, y el video hecho sigue al volver a la app.
- **Falta ver en un iPhone:** que el pedazo que dibuja la app caiga justo encima de la línea del mapa en cerros empinados.

## Widgets (31 dic)
- **Hoy**, **Tu semana** y **Accesos** (`GymTrackWidgets/HomeWidgets.swift`, dibujados en `GymTrackShared/WidgetViews.swift`), para la
  pantalla de inicio y la bloqueada. Solo abren pantallas (`gymtrack://hoy`...), no empiezan nada y no agregan App Intents.
- La app les deja `widgets.json` en la carpeta compartida (App Group) cada vez que cambia algo (`WidgetSync`, `WidgetSnapshot`). Van las
  rutinas de cada día, no "lo de hoy": así cambian solos a medianoche. Lo que se anota en la web se ve al abrir la app.
- Con el Apple ID gratis se puede un solo grupo, y hace falta xtool 1.25 o más nuevo (con uno más viejo la app anda igual y los widgets
  quedan pidiendo abrir la app). xtool le cambia el nombre al grupo al firmar: `WidgetFile` lo busca en el permiso.
- **Probado en el iPhone simulado** (`testWidgets`): se agregan desde la galería, traen los datos de la app y abren la pantalla que toca.
- **Falta ver en un iPhone:** que lleguen los datos con la firma gratis, los de la pantalla bloqueada y los íconos en modo transparente.

## La app quedaba en el logo al abrir (31 dic), arreglado
- Con el teléfono (o el simulador) recién prendido, iOS tarda en contestar los pedidos de avisos, y `RouteSession.cameFront` y
  `Firma.check` los hacían en el hilo principal: la app esperaba en el logo. Pasaba desde antes de los widgets. Ahora `Notices` los
  hace en una fila aparte. Regla: al abrir, nada que le pregunte algo a iOS va en el hilo principal (la carpeta de los widgets tampoco).

## Apple Watch: para después (31 dic, todavía no tiene reloj)
- **Se puede, en teoría, con el Apple ID gratis:** Apple deja usar App Groups y Salud en el reloj sin pagar. También dura 7 días, gasta un
  App ID más (de 10 por semana) y el reloj cuenta como uno de los 3 aparatos.
- **Falta en xtool:** la versión publicada (1.27) no arma ni instala apps de reloj. Hay dos cambios abiertos: el PR 498 (app del reloj adentro
  de la del iPhone, el que serviría acá; su autor la instaló desde Linux con una cuenta gratis) y el PR 350 (reloj solo, probado desde Windows
  en un Ultra 2 con watchOS 27.0.1). Antes de empezar, ver si ya se publicaron.
- **Haría falta:** el reloj emparejado con el iPhone, Modo desarrollador en el reloj, el iPhone por cable la primera vez y los archivos de
  watchOS de Xcode (los relojes viejos usan arm64_32 y los nuevos arm64). Que se renueve sola por Wi-Fi no está probado por nadie que sepamos.

## Correr: series, metas y pista sin mapa (30 dic, su pedido)
- Solo con el deporte Correr. En "Listo para empezar" se elige la carrera (libre, lista o propia) y "Pista, sin mapa". Elegir no
  empieza nada; al guardar, la próxima vuelve a carrera libre.
- **Cuentas:** `RunWorkout` (las carreras) y `RunEngine` (pasos, vueltas, kilómetros, avisos), con pruebas en `CorrerTests`. En la
  web, `run.js` hace lo mismo y `run-ui.js` tiene las pantallas: si cambia una, cambia la otra.
- **Las propias** van en `settings.runWorkouts` (sin tablas nuevas). Para apuntar a una desde otro lado (un plan semanal) alcanza
  con el `id`: `RunWorkouts.find(id, settings)` y `RutasPrefs.shared.runId = id` antes de abrir "Listo para empezar". Los `id` de las
  listas (`suave-30`, `5k`, `10x1min`, `8x400`, `5x1000`, `ritmo-20`) no se cambian.
- **Pista:** la distancia sale de las vueltas (botón Vuelta × lo que mide la pista), no del GPS. Una serie por distancia termina al
  marcarla. `LapWatch` marca sola la vuelta cuando el GPS vuelve a pasar por el mismo lugar; el botón siempre manda. Se puede
  empezar sin permiso de ubicación.
- **Avisos:** tonos y voz con `CueAudio`, bajando la música sin pausarla, y un silencio mezclado para seguir despierta con el teléfono
  bloqueado, como en Apnea. En la pantalla bloqueada sale el paso y su cuenta atrás; ahí no hay botón Vuelta (cambiaría la lista de
  App Intents).
- **Guardada:** `Route.run` (vueltas), que va a la cuenta dentro del GPX (`gt:carrera`). En pista no hay línea: sin mapa ni Compartir.
- **Falta ver en un iPhone:** voz y tonos con el teléfono bloqueado y música, cuánto acierta la vuelta sola en una pista de verdad.

## Apnea: relajación, avisos y preparación del récord (31 dic). Igual en la web
- **Relajación** antes de la tabla (`relaxSec`, 2 min): es una fase `prep`, se puede saltar y se ve en la pantalla bloqueada.
- **Avisos** (`ApneaCuesView`, `Apnea.cues`): 10 s antes de aguantar y a la mitad vienen encendidos; los demás los elige él.
- **Los pitidos suenan también con el teléfono bloqueado**, siempre, sin pausar la música. El aviso del iPhone es el respaldo.
- **Preparación del récord** (`Apnea.recordPhases`): respirar tranquilo, 2 apneas suaves, 4 min y la máxima.
- `Datos/apnea.mjs` vuelve a calcular con la web los datos de las pruebas.
- **Falta oírlo en un iPhone de verdad** con la pantalla bloqueada y música.

## Ciclos listos (31 dic), igual que la web
- `ReadyCycle` (5×5, Texas, ruso, Smolov), `RoutinePlan` con semanas de varios días, quién sigue el ciclo, series de los demás y
  minutos de cardio. `CycleQuestion` pregunta al terminar o al pedir el máximo nuevo: nada empieza solo.
- Las pruebas comparan cada día de enero a abril con la web (`Datos/rutinas.mjs`).
- «Cargar un plan» (pegar un texto) queda solo en la web: lo que carga se ve acá.

## Seis ideas (31 dic), también en la web
Salieron de comparar GymTrack con openGym (AGPL: solo las ideas, no se copió código). Las cuentas están repetidas en las dos apps: si
cambia una, cambia la otra. Pruebas en `IdeasTests`.
- **Contador de series por tiempo** (`HoldTimer`, `HoldRunner`; web `hold.js`): ▶ en la serie que toca, 3-2-1, y al llegar a cero la marca
  y arranca el descanso. Parar, o el ✓, anota lo que se aguantó. Mientras cuenta la app sigue despierta con un silencio mezclado.
- **Calentamiento** (`Warmup`; `warmup.js`): el cuadro lo ofrece solo si esos músculos no trabajaron hoy; en la lista está siempre (menú …).
- **Cambiar ejercicio** (`Swap`; `swap.js`): primero los de los mismos músculos. Quedan las series y la meta de reps; el peso es el del nuevo.
  Con series hechas pregunta si se quedan con el anterior.
- **Corregir** un entreno guardado (`WorkoutFix`, `Corregir.swift`; `workout-fix.js`): cambia en la cuenta solo las filas tocadas.
- **Copia de seguridad** (`Backup`, `Zip`; `backup.js`): un .zip con fotos y comida, el mismo en las dos apps. `Datos/copia-web.zip` lo hizo la web.
- **Alimentos**: la lista se cambia en `js/features/food/foods.js` y se pasa al iPhone con `node ios-native/Tests/GymTrackCoreTests/Datos/comida.mjs`
  (escribe `Comida/FoodsData.swift` y lo que revisa `ComidaTests`). Cada número sale de una tabla o etiqueta que se abrió; la fuente va en `src`.
- **Producto propio con su etiqueta** (`Product`, `ProductSheet.swift`; web `label.js`, `product.js`): foto o números, por porción o por 100 g, kcal o kJ.
  Avisa si las calorías no cuadran. En el iPhone la foto se lee con Vision, sin internet; en la web, con la función `leer-etiqueta` (Gemini, aparte de
  `ai-chat`; hay que pegarla en Supabase, y mientras tanto se escribe a mano). Van en `foods`, dentro del archivo de comida, y en la copia de seguridad.
- **Entrenos en Salud** (`GymHealth`): al terminar, sin calorías inventadas. Solo los que se terminan en el teléfono, desde ahora.
- **Falta ver en un iPhone:** los pitidos con música y con el teléfono bloqueado, el entreno en Salud, guardar la copia en Archivos.

## Escribir el entreno (31 dic), igual que la web
- En Nueva rutina, «Escribir el entreno» pasa un texto a la lista (`RoutineText.swift` = `routine-text.js`). Las tablas de palabras y
  los 87 ejercicios de CrossFit salen de la web: después de cambiarlas, `node ios-native/scripts/crossfit.mjs` y
  `node ios-native/Tests/GymTrackCoreTests/Datos/texto.mjs`.
- En `settings.routineSets` hay claves nuevas: `list` (21-15-9), `w` (kg), `tip` («400 m») y `note` («AMRAP 12 min»). `reps` sigue
  llevando el rango para las versiones viejas.
- El coach solo se usa si algo no quedó claro, con la misma `ai-chat`. Sus nombres se revisan contra la lista.
- Los ejercicios de CrossFit que falten en el catálogo se crean en la cuenta al guardar la rutina (`Store.addMoves`). Con
  `sql/2026-12-31-crossfit.sql` quedan en el catálogo general. Los porcentajes son estimados.
- Sin probar: el coach de verdad y la cuenta real.

## Plan de comida (31 dic), igual que la web
- En Comida, la tarjeta «Plan de comida»: la app pregunta cuántas comidas y qué no come, y arma cada día con sus calorías y proteína.
  Cada comida se cambia o se anota con un toque; lo que ya anotó se resta y el resto se ajusta. También lee un plan pegado como texto.
- `MealPlan` = `plan-data.js`, `MealText` = `plan-text.js`, `CoachGoal` = `coach-goal.js`; pantallas en `PlanComida.swift`. Los platos se
  cambian en la web: después, `node ios-native/scripts/plan-comida.mjs` y `node ios-native/Tests/GymTrackCoreTests/Datos/plan-comida.mjs`.
- Solo se guardan las respuestas y los platos cambiados (`Log.plan`), en el teléfono y en la copia de seguridad.
- **Meta con fecha** (`TargetSettings.deficit/until/next`): al pasar el día vuelve a la anterior. El déficit no pasa de 750 kcal ni del 25 % del gasto,
  y no hay corte para menores de 18 ni con peso bajo.
- **Coach:** termina con `[META cut 500 15]`; la app lo quita y muestra una tarjeta con «Aplicar» y «Deshacer». Nada cambia sin el toque. `ai-chat` no cambió.
- Sin probar: las respuestas del coach de verdad.

## Recordatorios de comida (2 ene), solo en el iPhone
- Comida › «Recordatorios de comida» (también en Ajustes): un interruptor general, y la hora y el interruptor de cada comida. Vienen apagados.
  Las comidas son las del plan, si hay; si no, las cuatro de siempre. Se guardan en el teléfono (`UserDefaults`), no en la cuenta ni en la copia.
- `Food.Reminders` (Core, `RecordatoriosTests`) dice qué avisos van; `MealNotices` los pone con `Notices.fix`. Uno por comida y por día de la
  semana, que se repite solo: no hace falta servidor, internet ni abrir la app. Si la comida ya se anotó, el de ese día pasa a la otra semana.
- Tocar el aviso abre «Añadir comida» en esa comida y en el día del aviso. No tapa una apnea ni una comida a medio anotar.
- La web no los tiene: necesitaría el servidor de avisos (`push`), y lo que se anota allá no se ve en el teléfono.
- `testRecordatorio` (con `GYMTRACK_AVISOS=1`) los recibe de verdad en el iPhone simulado. **Falta ver en un iPhone.**

## Se sabe y queda así
- Si iOS cierra la app a la fuerza grabando, la ruta vuelve en pausa.
- Cerrar sesión la cierra en todos los aparatos, igual que la web.
- «Repetir» un entreno abre las series sin marcar (la web las marca).
- La comida y las fotos de progreso viven en cada aparato, igual que en la web.

## Voz (2 ene), igual que la web
- Hablan: el descanso, la serie por tiempo, Apnea, Correr y el tutorial. **Ajustes › Voz** (`voiceCues`, va con la cuenta) la apaga en toda la app;
  el freno está en `CueAudio.speak`. Apnea y Correr tienen además su interruptor propio, y un parlante (`VoiceButton`) en la sesión y grabando.
- Los pitidos y la vibración no dependen de la voz. El descanso y la serie por tiempo, que con voz no pitan, sin voz dan los tres pitidos.
- **Voces grabadas** (él eligió dos, mujer y hombre; `settings.voiceWho`, Ajustes › Quién habla, «mujer» si nunca la cambió). Son 681 pedazos por voz en
  `assets/voz` (un `.bin` con los MP3 y su índice), los mismos en las dos apps; `copy-icon.sh` los copia acá. `VoicePieces` arma la frase
  (igual que `js/core/voice-pieces.js`), `VoiceClips` la junta en un audio y `CueAudio` la toca después de los pitidos, sin pausar la música.
  Un ejercicio creado por la persona no está grabado: no se nombra. Si falta algo más, habla la voz del iPhone. La app vieja (`ios/`) usa siempre esa.
- **Frase nueva:** agregarla en `scripts/voz/lista.mjs`, grabar (`grabar.py`) y juntar (`empaquetar.py`) con las dos voces, subir el número del archivo en
  `voice-clips.js` y `VoiceClips.swift`, y correr `Datos/voz.mjs`, que falla si a alguna frase le falta un pedazo.
- **Falta oírlas en un iPhone de verdad**, con música y con la pantalla bloqueada.
