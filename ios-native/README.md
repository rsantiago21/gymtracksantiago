# GymTrack native iPhone app (all SwiftUI)

This is the **all-native** GymTrack: every screen is SwiftUI, no web page
inside. It uses the **same Supabase account and data** as the web app, so
workouts you save here show up on the web, and the other way around.

It is a separate app from `ios/` (the one with the web inside). It has its
own name on the phone, **"GymTrack N"**, and its own ID, so you can have
both.

## What it does now (version 0.1)

- **Sign in** with your GymTrack email and password (and "forgot password").
- **Inicio:** workouts this week, last workout, start a free workout.
- **Rutinas:** your routines; tap one to start it.
- **Workout screen:**
  - each exercise starts with the weights and reps from **last time**;
  - type kg × reps (comma or dot), tap the type to switch
    normal / warm-up (C) / drop (D) / failure (F);
  - tap ✓ when a set is done: the **rest timer** starts;
  - add sets, swipe to delete a set, add or remove exercises;
  - the workout is **saved on the phone with every change**, so closing the
    app does not lose it.
- **Rest timer:** −15 / +15 / skip. When it ends, a voice or beeps play and
  your **music goes down for a moment, then back up** (never pauses). With
  the screen locked, a normal iPhone notification arrives.
- **Saving:** only sets marked ✓ are saved. With no signal, the workout
  waits on the phone and uploads later, without duplicates (same rule as the
  web).
- **Historial:** past workouts by month, with sets; you can delete one.
- **Ajustes:** rest time, voice or beeps, keep the screen on, sign out.

Not in this version yet (still on the web): creating or editing routines and
exercises, the body silhouette, progress charts, food, coach, apnea, body
measurements.

## Build and install

**Easiest (Windows):** open `ios\windows\GymTrack-Instalar.bat`, and in
step 3 pick **"GymTrack N (toda nativa)"** in the App list, then tap
**Instalar en el iPhone elegido** (or **Crear .ipa para SideStore**).

By hand: do the setup in `../ios/README.md` first (WSL, Swift, USB, Xcode,
xtool). Then:

```bash
cd gymtracksantiago/ios-native
./run.sh          # build and install on the iPhone (USB)
./run.sh ipa      # make xtool/GymTrackNative.ipa for SideStore
```

A free Apple ID can sign **3 apps** at a time. SideStore + GymTrack (web
inside) + GymTrack N = 3.

## Not tested yet

Nothing here has run on a real iPhone. The GitHub check only proves the
Swift code compiles.
