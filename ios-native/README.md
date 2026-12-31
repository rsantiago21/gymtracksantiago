# GymTrack for iPhone (all native)

The whole GymTrack app in SwiftUI, with no web page inside. It uses the
**same Supabase account and tables** as the web, so what you save on one shows
up on the other, and it works with no signal: changes wait on the phone and
upload later.

It has its own ID, separate from `ios/` (the old app with the web inside), so
both can be installed. Once this one works for you, delete the old one.

## What it has

- **Inicio** with the body silhouette, **Entrenar**, **Progreso** and
  **Rutinas**, with the panel that slides up, themes and accent colors.
- **Workout:** sets with last time's numbers, rest timer with voice or beeps
  that never pause the music, plate calculator, summary at the end.
- **Routines and exercises:** create, edit, reorder; sets and reps per exercise.
- **Historial**, records, measurements, progress photos, goals, coach.
- **Comida:** food log and targets; goes to Apple Health by itself.
- **Apnea:** tables by day of the week, record test, sessions with voice.
- **Rutas:** GPS recording with the screen off, barometer, GPX / KML / KMZ /
  FIT import, slope colors, height profile, photos, weather, following a route
  with off-route alerts, trail map with contour lines, maps for no signal,
  sharing as a sticker, image, flat video or 3D drone video.
- **Lock screen:** the route (Pausar / Seguir) and the rest between sets.
- **Widgets:** Hoy, Tu semana and Accesos, for the Home Screen and the lock screen.

## Install

**Easiest (Windows):** open `ios\windows\GymTrack-Instalar.bat`, pick
**"GymTrack nativa (la completa)"** in the App list, then tap **Instalar en el
iPhone elegido**.

By hand: do the setup in `../ios/README.md` first (WSL, Swift, USB, Xcode,
xtool). Then:

```bash
cd gymtracksantiago/ios-native
./run.sh          # build and install on the iPhone (USB)
./run.sh ipa      # make xtool/GymTrackNative.ipa for SideStore
```

A free Apple ID signs the app for **7 days** and allows **3 apps** at a time.
The installer can renew it by itself.

## Working on it

`GUIA.md` explains the code, `PROGRESO.md` says what is done, what is missing
and what only a real iPhone can confirm. The logic is in `GymTrackCore`, with
tests that run on Linux (`swift test`). GitHub compiles the screens on a Mac
and can open them on a simulated iPhone (workflow "iPhone app (compilar)").
