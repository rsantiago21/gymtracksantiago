# Progreso de la app nativa completa

Rama: `nativa-completa`. Se entrega **una sola versión**, cuando está todo.

## Listo (compila y tiene pruebas donde se puede)
- Base, entrada, logo nuevo, Inicio con la silueta, Entrenar y el entreno, Rutinas y su editor, ejercicios, Historial.
- Comida, Metas, Apnea, Progreso, medidas, Coach, Perfil, Ajustes con colores, Admin, tutorial.
- Compartir de Rutas: sticker, imagen, video plano y vuelo 3D.
- Rutas: grabación (GPS + barómetro, copia cada 5 s), seguir con avisos, ruta guardada, importar GPX/KML/KMZ/FIT/GZ/ZIP,
  mapa de senderos propio con curvas de nivel, zonas sin señal, copia a la cuenta, entrenamiento en Salud.
- Pantalla bloqueada: ruta y descanso.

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

## Se sabe y queda así
- Si iOS cierra la app a la fuerza grabando, la ruta vuelve en pausa.
- Cerrar sesión la cierra en todos los aparatos, igual que la web.
- «Repetir» un entreno abre las series sin marcar (la web las marca).
- La comida y las fotos de progreso viven en cada aparato, igual que en la web.
