// =========================================================
// GymTrack — app.js (Fase 6: orquestación final)
// =========================================================
import { USE_SUPABASE } from './config.js';
import * as SB from './supabase-client.js';

import { state } from './js/core/state.js';
import { $ } from './js/core/utils.js';
import { applyAllSettings, loadLocalSettings } from './js/core/theme.js';
import { loadLocal } from './js/core/persistence.js';
import { initUI } from './js/core/ui.js';
import { initNav, nav } from './js/core/nav.js';
import { initCalculator } from './js/features/calculator.js';
import {
  initWorkout, renderWorkout, newWorkout, getDraft,
  checkWorkoutDraft, hideWorkoutDraft,
  loadWorkoutIntoLog, addExerciseRow
} from './js/features/workout/index.js';
import { initHistory, openHistoryDrawer, syncHistoryButton } from './js/features/history.js';
import { initExercises, renderExercises } from './js/features/exercises.js';
import { initRoutines, renderRoutines } from './js/features/routines.js';
import { renderDashboard } from './js/features/dashboard.js';
import { initProgress, renderProgress } from './js/features/progress/index.js';
import {
  initAuth, showAuthScreen, hideAuthScreen, updateUserBadge
} from './js/features/auth.js';

// =========================================================
// Carga remota (Supabase)
// =========================================================
async function loadRemote() {
  const data = await SB.fetchAll();
  state.db = {
    exercises: data.exercises,
    routines: data.routines,
    workouts: data.workouts,
    bodyweight: data.bodyweight,
    userGoals: data.userGoals
  };
  if (data.userSettings && Object.keys(data.userSettings).length) {
    state.settings = { ...state.settings, ...data.userSettings };
  }
}

async function refresh() {
  if (USE_SUPABASE) await loadRemote();
  else state.db = loadLocal();
  renderAll();
}

// =========================================================
// Render orquestado
// =========================================================
function renderAll() {
  renderDashboard();
  renderRoutines();
  renderExercises();
  if ($('#progress').classList.contains('active')) renderProgress();
  if ($('#workout').classList.contains('active')) renderWorkout();
}

// =========================================================
// Splash
// =========================================================
function hideSplash() {
  const s = $('#splash');
  if (s) {
    s.classList.add('hidden');
    setTimeout(() => s.remove(), 400);
  }
}

// =========================================================
// Init
// =========================================================
(async function init() {
  try {
    initUI();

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
      onSaved: async () => {
        await refresh();
        openHistoryDrawer('workout');
      }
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
        newWorkout();
        routine.ex.forEach(ex => {
          const name = typeof ex === 'string' ? ex : ex.name;
          addExerciseRow(name, { prefill: true });
        });
      }
    });

    initProgress({
      onDataChanged: refresh,
      onRepeatWorkout: (w) => { nav('workout'); loadWorkoutIntoLog(w); }
    });

    $('#quickStart').onclick = () => {
      nav('workout');
      const draft = getDraft();
      if (!draft || !draft.blocks?.length) newWorkout();
    };

    if (!USE_SUPABASE) {
      state.settings = loadLocalSettings();
    }
    applyAllSettings();

    const splashStart = Date.now();
    const finishInit = () => {
      const elapsed = Date.now() - splashStart;
      const wait = Math.max(0, 500 - elapsed);
      setTimeout(hideSplash, wait);
    };

    if (!USE_SUPABASE) {
      state.db = loadLocal();
      hideAuthScreen();
      updateUserBadge();
      renderAll();
      nav('dashboard');
      finishInit();
      return;
    }

    SB.onAuthChange(async (s) => {
      state.session = s;
      updateUserBadge();
      if (s) {
        hideAuthScreen();
        try {
          await refresh();
          applyAllSettings();
          nav('dashboard');
        } catch (e) { console.error(e); }
      } else {
        showAuthScreen();
      }
    });

    state.session = await SB.getSession();
    if (state.session) {
      hideAuthScreen();
      await refresh();
      applyAllSettings();
      nav('dashboard');
      finishInit();
    } else {
      showAuthScreen();
      finishInit();
    }
  } catch (err) {
    console.error('INIT FALLÓ:', err);
    const s = document.getElementById('splash');
    if (s) s.remove();
  }
})();
