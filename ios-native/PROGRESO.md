# Progreso de la app nativa completa

Rama: `nativa-completa`. Se entrega **una sola versión**, cuando está todo.

## Listo (compila y tiene pruebas donde se puede)
- Base, entrada, logo nuevo, Inicio con la silueta, Entrenar y el entreno, Rutinas y su editor, ejercicios, Historial.
- Comida, Metas, Apnea, Progreso, medidas, Coach, Perfil, Ajustes con colores, Admin, tutorial.
- Compartir de Rutas: sticker, imagen, video plano y vuelo 3D.
- Rutas: grabación (GPS + barómetro, copia cada 5 s), seguir con avisos, ruta guardada, importar GPX/KML/KMZ/FIT/GZ/ZIP,
  mapa de senderos propio con curvas de nivel, zonas sin señal, copia a la cuenta, entrenamiento en Salud.
- Pantalla bloqueada: ruta y descanso.

## Falta
- Repasar todas las pantallas en los tres temas y con letra grande (fotos en las ramas `capturas-nativa/...`).
- PR y pasar a main (Vercel: no justo antes de las 12:35 AM; el video 3D de la web sale el jueves 31 a las 10 AM).

## Para después (no está en la web tampoco)
- Compartir la ubicación en vivo (decisión 28 del plan): necesita una tabla y una página en la web.
- Contar las rutas como cardio en "Tu semana".

## Solo se puede confirmar en un iPhone real
- GPS con la pantalla apagada, botones de la pantalla bloqueada, música y voces, cámara, Salud, avisos.

## Revisión a fondo (30 dic)
Se leyó todo el código por partes y se arreglaron unos 50 errores: cola sin señal con dueño por cuenta, borrar lo que se
estaba subiendo, descanso con el teléfono bloqueado, doble toque, Salud, disco lleno grabando, límite de 8 h del cuadro
de la pantalla bloqueada. Pruebas nuevas: `DatosTests`, `RutasRevisionTests`.

## Se sabe y queda así
- Si iOS cierra la app a la fuerza grabando, la ruta vuelve en pausa.
- Cerrar sesión la cierra en todos los aparatos, igual que la web.
- «Repetir» un entreno abre las series sin marcar (la web las marca).
- La comida y las fotos de progreso viven en cada aparato, igual que en la web.
