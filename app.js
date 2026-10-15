// =========================================================
// GymTrack — app.js
// =========================================================
import { USE_SUPABASE } from './config.js';
import * as SB from './supabase-client.js';

import { state } from './js/core/state.js';
import { $, initNumericInputs } from './js/core/utils.js';
import { applyAllSettings, loadLocalSettings, saveLocalSettings } from './js/core/theme.js';
import { loadLocal } from './js/core/persistence.js';
import { initUI } from './js/core/ui.js';
import { initNav, nav } from './js/core/nav.js';
import { initCalculator } from './js/features/calculator.js';
import {
  initWorkout, renderWorkout, newWorkout, getDraft,
  checkWorkoutDraft, hideWorkoutDraft,
  loadWorkoutIntoLog, addExerciseRow, showHome
} from './js/features/workout/index.js';
import { initHistory, openHistoryDrawer, syncHistoryButton } from './js/features/history.js';
import { initExercises, renderExercises } from './js/features/exercises.js';
import { initRoutines, renderRoutines } from './js/features/routines.js';
import { initCoach } from './js/features/coach.js';
import { renderDashboard } from './js/features/dashboard.js';
import { initProgress, renderProgress } from './js/features/progress/index.js';
import { initPWAInstall } from './js/core/pwa-install.js';
import {
  initAuth, showAuthScreen, hideAuthScreen, updateUserBadge
} from './js/features/auth.js';

async function loadRemote() {
  const data = await SB.fetchAll();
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
  if (data.userSettings && Object.keys(data.userSettings).length) {
    state.settings = { ...state.settings, ...data.userSettings };
    // Cache local para evitar depender de la red para el tema en el próximo arranque
    saveLocalSettings();
  }
}

async function refresh() {
  if (USE_SUPABASE) await loadRemote();
  else state.db = loadLocal();
  renderAll();
}

function renderAll() {
  renderDashboard();
  renderRoutines();
  renderExercises();
  if ($('#progress').classList.contains('active')) renderProgress();
  if ($('#workout').classList.contains('active')) renderWorkout();
}

function hideSplash() {
  const s = $('#splash');
  if (s) {
    s.classList.add('hidden');
    setTimeout(() => s.remove(), 400);
  }
}

(async function init() {
  try {
    initUI();
    initCoach();
    initNumericInputs();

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
        if (page === 'workout') checkWorkoutDraft();
        else hideWorkoutDraft();
        if (opts.rerenderAll) {
          renderAll();
          if (page === 'progress') renderProgress();
        }
      }
    });

    initCalculator();
    initAuth();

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
        routine.ex.forEach(ex => {
          const name = typeof ex === 'string' ? ex : ex.name;
          addExerciseRow(name, { prefill: true });
        });
      });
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

    const splashStart = Date.now();
    const finishInit = () => {
      // Aplicar tema + acento justo antes de quitar el splash:
      // cuando el splash se desvanece, la app ya está con el tema correcto.
      applyAllSettings();

      const elapsed = Date.now() - splashStart;
      const wait = Math.max(0, 500 - elapsed);
      setTimeout(hideSplash, wait);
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
    SB.onAuthChange(async (s) => {
      const prevUserId = _lastUserId;
      const newUserId = s?.user?.id || null;
      _lastUserId = newUserId;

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
        } catch (e) { console.error(e); }
      } else {
        showAuthScreen();
      }
    });

    state.session = await SB.getSession();
    _lastUserId = state.session?.user?.id || null;

    if (state.session) {
      hideAuthScreen();
      await refresh();
      const lastPage = localStorage.getItem('gymtrack_lastPage') || 'dashboard';
      nav(lastPage === 'workout' ? 'workout' : 'dashboard');
      finishInit();
    } else {
      // Sin sesión: no hay splash que proteger, aplicamos tema ya
      // para que el login se vea con el tema guardado del usuario.
      applyAllSettings();
      showAuthScreen();
      finishInit();
    }
  } catch (err) {
    console.error('INIT FALLÓ:', err);
    const s = document.getElementById('splash');
    if (s) s.remove();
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
