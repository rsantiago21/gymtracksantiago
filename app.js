// =========================================================
// GymTrack — app.js
// =========================================================
// La intro va primero: así se ve la silueta mientras carga lo demás.
import { splashReady, removeSplash } from './js/core/splash.js';
import { USE_SUPABASE } from './config.js';
import './js/core/safe-bottom.js';
import * as SB from './supabase-client.js';

import { state } from './js/core/state.js';
import { $, initNumericInputs } from './js/core/utils.js';
import { applyAllSettings, loadLocalSettings, saveLocalSettings } from './js/core/theme.js';
import { loadLocal } from './js/core/persistence.js';
import { initUI } from './js/core/ui.js';
import { initNoAutofill } from './js/core/no-autofill.js';
import { initNav, nav } from './js/core/nav.js';
import { initCalculator } from './js/features/calculator.js';
import {
  initWorkout, renderWorkout, newWorkout, getDraft,
  checkWorkoutDraft, hideWorkoutDraft,
  loadWorkoutIntoLog, addExerciseRow, addRoutineExercises, showHome, renderRoutinesLens
} from './js/features/workout/index.js';
import { initBodyStage, syncPage } from './js/core/body-stage.js';
import { renderStageWidgets } from './js/core/stage-widgets.js';
import { silhouetteBody } from './js/features/body/silhouette.js';
import { initHistory, openHistoryDrawer, syncHistoryButton } from './js/features/history.js';
import { initExercises, renderExercises } from './js/features/exercises.js';
import { initRoutines, renderRoutines } from './js/features/routines.js';
import { resumePlanImport } from './js/features/plan-import.js';
import { initCoach } from './js/features/coach.js';
import { renderDashboard } from './js/features/dashboard.js';
import { initProgress, renderProgress } from './js/features/progress/index.js';
import { initPWAInstall } from './js/core/pwa-install.js';
import { warmVoice } from './js/core/cue-audio.js';
import {
  registerServiceWorker, initOffline, flushQueue, overlayPending,
  saveSnapshot, loadSnapshot, isNetworkError, withTimeout
} from './js/core/offline.js';
import {
  initAuth, showAuthScreen, hideAuthScreen, updateUserBadge
} from './js/features/auth.js';

// Datos desde Supabase. Sin señal (o con señal tan mala que no carga) se usa
// la copia guardada en el teléfono, y si después llegan los datos reales se
// actualiza la pantalla sola.
async function loadRemote({ fast = false } = {}) {
  const uid = state.session?.user?.id;
  const remote = SB.fetchAll();
  remote.catch(() => {});   // el error se maneja abajo; evita avisos sueltos
  // Al abrir la app: mostrar ya lo guardado en el teléfono y traer lo de la
  // nube por detrás. Antes la pantalla quedaba negra hasta que llegaba todo.
  if (fast) {
    const snap = await loadSnapshot(uid);
    if (snap?.db) {
      state.db = overlayPending(snap.db);
      // Tema y color guardados en el teléfono (antes llegaban con la nube)
      state.settings = loadLocalSettings();
      remote.then(d => { applyRemote(d); applyAllSettings(); renderAll(); }).catch(() => {});
      return;
    }
  }
  let data = null;
  try {
    data = await (navigator.onLine ? withTimeout(remote, 9000) : Promise.reject(new Error('sin conexión')));
  } catch (e) {
    const snap = isNetworkError(e) ? await loadSnapshot(uid) : null;
    if (!snap) {
      if (navigator.onLine || !isNetworkError(e)) data = await remote;  // esperar o fallar como antes
      else throw e;
    } else {
      state.db = overlayPending(snap.db);
      state.offlineData = true;
      state.settings = loadLocalSettings();
      // Si la red responde más tarde, usar los datos reales.
      remote.then(d => { applyRemote(d); applyAllSettings(); renderAll(); }).catch(() => {});
      return;
    }
  }
  applyRemote(data);
}

function applyRemote(data) {
  const uid = state.session?.user?.id;
  state.offlineData = false;
  state.db = {
    exercises: data.exercises,
    routines: data.routines,
    workouts: data.workouts,
    bodyweight: data.bodyweight,
    body_measurements: data.bodyMeasurements,
    exerciseAnatomy: data.exerciseAnatomy,
    exerciseMeta: data.exerciseMeta,
    adminUsers: data.adminUsers,
    userProfile: data.userProfile,
    userGoals: data.userGoals
  };
  saveSnapshot(uid, state.db);
  overlayPending(state.db);
  if (data.userSettings && Object.keys(data.userSettings).length) {
    state.settings = { ...state.settings, ...data.userSettings };
    // Cache local para evitar depender de la red para el tema en el próximo arranque
    saveLocalSettings();
  }
}

async function refresh(opts) {
  if (USE_SUPABASE) await loadRemote(opts);
  else state.db = loadLocal();
  renderAll();
}

function renderAll() {
  renderDashboard();
  renderRoutines();
  renderRoutinesLens();
  renderExercises();
  renderStageWidgets();
  if ($('#progress').classList.contains('active')) renderProgress();
  if ($('#workout').classList.contains('active')) renderWorkout();
  if (state.session || !USE_SUPABASE) import('./js/features/body/recap.js').then(m => m.maybeShowSundayRecap()).catch(() => {});
  if (state.session || !USE_SUPABASE) import('./js/features/tour.js').then(m => m.maybeStartTour()).catch(() => {});
}


(async function init() {
  try {
    initUI();
    initNoAutofill();
    initCoach();
    initNumericInputs();

    registerServiceWorker();
    initPWAInstall();
    window.addEventListener('pwa-install-dismissed', () => {
      if (state.session) {
        // Ya logueado, mostrar app
        hideAuthScreen();
        document.querySelector('.app').style.display = '';
      } else {
        // Mostrar auth
        showAuthScreen();
      }
    });

    initNav({
      onPageChange: (page, opts = {}) => {
        syncHistoryButton(page);
        if (page === 'progress') renderProgress();
        if (page === 'routines') renderRoutinesLens();
        syncPage(page);
        if (page === 'workout') checkWorkoutDraft();
        else hideWorkoutDraft();
        if (opts.rerenderAll) {
          renderAll();
          if (page === 'progress') renderProgress();
        }
      }
    });

    initBodyStage();
    initCalculator();
    initAuth();

    if (USE_SUPABASE) {
      initOffline({
        getSession: () => SB.getSession(),
        saveWorkout: SB.saveWorkout,
        onSynced: async () => { try { await refresh(); } catch (e) { console.warn(e); } }
      });
      // Al volver la señal: renovar la sesión y traer los datos reales.
      window.addEventListener('online', async () => {
        if (!state.session?.offline) return;
        try {
          const s = await withTimeout(SB.getSession(), 8000);
          if (s) { state.session = s; await refresh(); flushQueue(); }
        } catch {}
      });
    }

    initWorkout({
      onSaved: async () => { await refresh(); },
      onRequestHistory: () => openHistoryDrawer('workout')
    });

    initHistory({
      onRepeatWorkout: (w) => { nav('workout'); loadWorkoutIntoLog(w); },
      onDataChanged: refresh
    });

    initExercises({ onDataChanged: refresh });

    initRoutines({
      onDataChanged: refresh,
      onUseRoutine: (routine) => {
        nav('workout');
        showHome();
        setTimeout(() => {
          const ev = new CustomEvent('loadRoutineIntoLog', { detail: routine });
          document.dispatchEvent(ev);
        }, 0);
      }
    });

    document.addEventListener('loadRoutineIntoLog', (e) => {
      const routine = e.detail;
      import('./js/features/workout/index.js').then(m => {
        m.showLog?.();
        m.newWorkout?.();
        addRoutineExercises(routine, { prefill: true });
      });
    });

    // Datos de prueba (Más › Admin): recargar todo al terminar.
    window.addEventListener('gymtrack:data-changed', async () => {
      try { await refresh(); } catch (e) { console.warn(e); }
    });

    initProgress({
      onDataChanged: refresh,
      onRepeatWorkout: (w) => { nav('workout'); loadWorkoutIntoLog(w); }
    });

    $('#quickStart').onclick = () => {
      nav('workout');
      const draft = getDraft();
      if (!draft || !draft.blocks?.length) showHome();
    };

    // ⚠️ El tema NO se aplica aquí.
    // El <html> arranca en data-theme="black" (ver index.html) y el splash
    // siempre se ve negro. El tema real del usuario entra en finishInit().

    const finishInit = () => {
      // Aplicar tema + acento justo antes de quitar el splash:
      // cuando el splash se desvanece, la app ya está con el tema correcto.
      applyAllSettings();
      // Intro: la silueta de la app se arma y lo demás aparece alrededor (js/core/splash.js).
      splashReady({ body: silhouetteBody(), accent: state.settings?.accent, intro: !USE_SUPABASE || !!state.session });
    };

    if (!USE_SUPABASE) {
      state.settings = loadLocalSettings();
      state.db = loadLocal();
      hideAuthScreen();
      updateUserBadge();
      renderAll();
      nav('dashboard');
      finishInit();
      return;
    }

    // Detectar cambio real de usuario (evita navegar a dashboard en refresh de token)
    let _lastUserId = null;
    let _started = false;
    SB.onAuthChange(async (s, evt) => {
      // El arranque ya carga la sesión y los datos: este aviso inicial
      // solo duplicaba la carga y volvía a pintar todo (un parpadeo).
      if (evt === 'INITIAL_SESSION' || !_started) return;
      // Renovar el token no cambia los datos
      if (evt === 'TOKEN_REFRESHED' && s) { state.session = s; return; }
      const prevUserId = _lastUserId;
      const newUserId = s?.user?.id || null;
      _lastUserId = newUserId;

      // Sin señal Supabase puede avisar "sin sesión" porque no pudo renovar el
      // token. Si la sesión sigue guardada en el teléfono, no es un cierre de
      // sesión real: seguir en la app con los datos guardados.
      if (!s) {
        const stored = SB.getStoredUser();
        if (stored) {
          _lastUserId = stored.id;
          if (!state.session) state.session = { user: stored, offline: true };
          return;
        }
      }

      state.session = s;
      updateUserBadge();

      if (s) {
        hideAuthScreen();
        try {
          await refresh();
          applyAllSettings();
          // Solo navegar a dashboard si es login nuevo o cambio de usuario
          if (prevUserId !== newUserId) {
            nav('dashboard');
          }
          // Quedó un plan a medias porque la sesión se había cerrado
          resumePlanImport(refresh);
        } catch (e) { console.error(e); }
      } else {
        showAuthScreen();
      }
    });

    const storedUser = SB.getStoredUser();
    const sessionP = SB.getSession();
    sessionP.catch(() => {});
    try {
      // Con la sesión guardada en el teléfono no hace falta esperar mucho.
      state.session = await withTimeout(sessionP, !navigator.onLine ? 1500 : storedUser ? 2500 : 6000);
    } catch { state.session = null; }
    if (!state.session) {
      // Sin señal (o lenta): entrar con la sesión guardada en el teléfono.
      if (storedUser) {
        state.session = { user: storedUser, offline: true };
        sessionP.then(s => { if (s && state.session?.offline) state.session = s; }).catch(() => {});
      }
    }
    _lastUserId = state.session?.user?.id || null;
    _started = true;

    if (state.session) {
      hideAuthScreen();
      try { await refresh({ fast: true }); }
      catch (e) { console.error(e); renderAll(); }
      const lastPage = localStorage.getItem('gymtrack_lastPage') || 'dashboard';
      nav(lastPage === 'workout' ? 'workout' : 'dashboard');
      finishInit();
      flushQueue();
      setTimeout(warmVoice, 6000);
    } else {
      // Sin sesión: no hay splash que proteger, aplicamos tema ya
      // para que el login se vea con el tema guardado del usuario.
      applyAllSettings();
      showAuthScreen();
      finishInit();
    }
  } catch (err) {
    console.error('INIT FALLÓ:', err);
    removeSplash();
  }
})();

(function fixStandaloneHeight(){
  function update(){
    const isStandalone =
      window.navigator.standalone === true ||
      window.matchMedia('(display-mode: standalone)').matches;
    if (!isStandalone) return;
    const realHeight = Math.max(
      window.outerHeight || 0,
      window.screen?.height || 0,
      window.innerHeight || 0
    );
    if (realHeight > 0) {
      document.documentElement.style.setProperty('--app-height', realHeight + 'px');
    }
  }
  update();
  window.addEventListener('resize', update);
  window.addEventListener('orientationchange', update);
  setTimeout(update, 50);
  setTimeout(update, 200);
  setTimeout(update, 500);
  setTimeout(update, 1000);
  setTimeout(update, 2000);
})();
