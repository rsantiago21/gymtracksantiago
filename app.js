// =========================================================
// GymTrack — app.js (v2: orquestación con radar, medidas y perfil)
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
  loadWorkoutIntoLog, addExerciseRow, showHome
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
    body_measurements: data.bodyMeasurements,
    userProfile: data.userProfile,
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
      },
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
        // Después de nav, cargamos directo el log con la rutina
        setTimeout(() => {
          import('./js/features/workout/index.js').then(m => {
            // Show log + cargar
            const ev = new CustomEvent('loadRoutineIntoLog', { detail: routine });
            document.dispatchEvent(ev);
          });
        }, 0);
      }
    });

    // Listener para cargar rutina desde Routines page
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
      if (!draft || !draft.blocks?.length) {
        showHome();
      }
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
// Fix PWA: recalcular altura real cuando corre como app instalada
(function fixStandaloneHeight(){
  function update(){
    const isStandalone =
      window.matchMedia('(display-mode: standalone)').matches ||
      window.navigator.standalone === true;

    if (isStandalone) {
      document.documentElement.style.setProperty('--app-height', window.innerHeight + 'px');
    }
  }
  update();
  window.addEventListener('resize', update);
  window.addEventListener('orientationchange', update);
  setTimeout(update, 100);
  setTimeout(update, 500);
  setTimeout(update, 1500);
})();
// DEBUG temporal
// DEBUG temporal — versión compacta
// DEBUG temporal — versión compacta con safeB
(function debugHeights(){
  let el = document.getElementById('debugOverlay');
  if (!el) {
    el = document.createElement('div');
    el.id = 'debugOverlay';
    document.body.appendChild(el);
  }
  function update(){
    const vv = window.visualViewport;
    const nav = document.querySelector('.bottom-nav');
    const main = document.querySelector('main');
    const app = document.querySelector('.app');
    const navRect = nav?.getBoundingClientRect();
    const isStandalone = window.navigator.standalone === true ||
      window.matchMedia('(display-mode: standalone)').matches;
    const safeTop = getComputedStyle(document.documentElement).getPropertyValue('--safe-top').trim() || '0';
    const safeBottom = getComputedStyle(document.documentElement).getPropertyValue('--safe-bottom').trim() || '0';

    el.textContent =
      `std:${isStandalone?'Y':'N'} scrH:${screen.height} scrA:${screen.availHeight} ` +
      `inH:${window.innerHeight} outH:${window.outerHeight} ` +
      `docH:${document.documentElement.clientHeight} ` +
      `vvH:${vv?.height|0} vvT:${vv?.offsetTop|0} ` +
      `appH:${app?.getBoundingClientRect().height|0} ` +
      `mainH:${main?.getBoundingClientRect().height|0} ` +
      `navT:${navRect?.top|0} navB:${navRect?.bottom|0} navH:${navRect?.height|0} ` +
      `safeTop:${safeTop} safeBot:${safeBottom}`;
  }
  update();
  setInterval(update, 500);
  window.visualViewport?.addEventListener('resize', update);
  window.visualViewport?.addEventListener('scroll', update);
  window.addEventListener('resize', update);
})();
// Fix PWA iOS: forzar altura real del viewport en modo standalone
(function fixStandaloneHeight(){
  function update(){
    const isStandalone =
      window.navigator.standalone === true ||
      window.matchMedia('(display-mode: standalone)').matches;

    if (!isStandalone) return;

    // En PWA, iOS reporta innerHeight mal (resta safeTop). outerHeight da la correcta.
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
  // iOS tarda en reportar bien; reintentamos varias veces
  setTimeout(update, 50);
  setTimeout(update, 200);
  setTimeout(update, 500);
  setTimeout(update, 1000);
  setTimeout(update, 2000);
})();
