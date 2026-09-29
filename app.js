// =========================================================
// GymTrack — app.js (completo)
// =========================================================
import { USE_SUPABASE } from './config.js';
import * as SB from './supabase-client.js';

const KEY = 'gymtrack_v1';
const SETTINGS_KEY = 'gymtrack_settings_v1';

const defaults = {
  exercises: [], routines: [], workouts: [], bodyweight: [],
  userGoals: { target_weight_kg: null, target_body_fat_pct: null }
};

const DEFAULT_SETTINGS = {
  version: 1,
  theme: 'dark',
  accent: '#b7ff3c',
  units: 'kg'
};

let db = structuredClone(defaults);
let settings = { ...DEFAULT_SETTINGS };
let session = null;
let progressExercise = null;
let progressMode = '1rm';
let historyContext = 'dashboard';

const $  = s => document.querySelector(s);
const $$ = s => [...document.querySelectorAll(s)];
const esc = s => String(s).replace(/[&<>"']/g, m => ({
  '&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'
}[m]));
const fmtDate = d => new Date(d).toLocaleDateString('es-CR',{day:'2-digit',month:'2-digit'});
const fmtDateLong = d => new Date(d).toLocaleDateString('es-CR',{day:'2-digit',month:'short',year:'numeric'});
const fmtDateTime = d => new Date(d).toLocaleString('es-CR');
// Fecha local en formato YYYY-MM-DD (evita desfase UTC)
function todayLocalISO() {
  const d = new Date();
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

const KG_TO_LB = 2.20462;

// ---------- Conversión de unidades ----------
function kgToDisplay(kg) {
  if (kg == null) return null;
  return settings.units === 'lb' ? +(kg * KG_TO_LB).toFixed(1) : +(+kg).toFixed(1);
}
function displayToKg(val) {
  if (val == null || val === '') return null;
  return settings.units === 'lb' ? +(val / KG_TO_LB).toFixed(2) : +val;
}
function unitLabel() { return settings.units; }

// =========================================================
// Aplicar tema + acento
// =========================================================
function resolveTheme(theme) {
  if (theme !== 'auto') return theme;
  return window.matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light';
}
function applyTheme(theme) {
  const resolved = resolveTheme(theme);
  document.documentElement.dataset.theme = resolved;
  const meta = document.querySelector('meta[name="theme-color"]');
  if (meta) {
    const bg = getComputedStyle(document.documentElement).getPropertyValue('--bg').trim();
    if (bg) meta.setAttribute('content', bg);
  }
}
function applyAccent(hex) {
  document.documentElement.style.setProperty('--accent', hex);
  // Aproximar contraste (texto oscuro si accent es claro)
  const r = parseInt(hex.slice(1,3),16);
  const g = parseInt(hex.slice(3,5),16);
  const b = parseInt(hex.slice(5,7),16);
  const luminance = (0.299*r + 0.587*g + 0.114*b) / 255;
  const contrast = luminance > 0.5 ? '#101500' : '#ffffff';
  document.documentElement.style.setProperty('--accent-contrast', contrast);
}
function applyAllSettings() {
  applyTheme(settings.theme);
  applyAccent(settings.accent);
}
window.matchMedia('(prefers-color-scheme: dark)').addEventListener('change', () => {
  if (settings.theme === 'auto') applyTheme('auto');
});

// =========================================================
// Carga
// =========================================================
function loadLocal() {
  try {
    const stored = JSON.parse(localStorage.getItem(KEY) || 'null');
    if (!stored) return structuredClone(defaults);
    return {
      exercises:  Array.isArray(stored.exercises)  ? stored.exercises  : [],
      routines:   Array.isArray(stored.routines)   ? stored.routines   : [],
      workouts:   Array.isArray(stored.workouts)   ? stored.workouts   : [],
      bodyweight: Array.isArray(stored.bodyweight) ? stored.bodyweight : [],
      userGoals:  stored.userGoals || { target_weight_kg:null, target_body_fat_pct:null }
    };
  } catch { return structuredClone(defaults); }
}
function saveLocal() { localStorage.setItem(KEY, JSON.stringify(db)); }

function loadLocalSettings() {
  try {
    const raw = JSON.parse(localStorage.getItem(SETTINGS_KEY) || 'null');
    return raw ? { ...DEFAULT_SETTINGS, ...raw } : { ...DEFAULT_SETTINGS };
  } catch { return { ...DEFAULT_SETTINGS }; }
}
function saveLocalSettings() {
  localStorage.setItem(SETTINGS_KEY, JSON.stringify(settings));
}

async function saveSettings() {
  if (USE_SUPABASE) {
    try { await SB.upsertUserSettings(settings); }
    catch (e) { console.warn('No se pudo guardar settings', e); }
  } else {
    saveLocalSettings();
  }
}

// =========================================================
// Borrador del workout (auto-save local)
// =========================================================
const DRAFT_KEY = 'gymtrack_draft_v1';

function saveDraft() {
  try {
    const cards = $$('#exerciseLog .exercise-card');
    if (!cards.length) {
      localStorage.removeItem(DRAFT_KEY);
      return;
    }

    const blocks = [];
    cards.forEach(c => {
      const name = c.dataset.exercise;
      const type = c.dataset.type;
      const sets = [];
      c.querySelectorAll('.set-row').forEach(r => {
        const w = r.querySelector('.weight')?.value || '';
        const durSec = r.querySelector('.duration')?.value || '';
        const durMin = r.querySelector('.duration-min')?.value || '';
        const dist = r.querySelector('.distance')?.value || '';
        const reps = r.querySelector('.reps')?.value || '';
        const rpe = r.querySelector('.rpe')?.value || '';
        const note = r.querySelector('.set-note')?.value || '';
        if (w || durSec || durMin || reps) {
          sets.push({ w, durSec, durMin, dist, reps, rpe, note });
        }
      });
      if (name) blocks.push({ name, type, sets });
    });

    if (!blocks.length) {
      localStorage.removeItem(DRAFT_KEY);
      return;
    }

    localStorage.setItem(DRAFT_KEY, JSON.stringify({
      name: $('#workoutName').value || '',
      blocks,
      savedAt: new Date().toISOString()
    }));
  } catch (e) {
    console.warn('saveDraft error', e);
  }
}

function clearDraft() {
  localStorage.removeItem(DRAFT_KEY);
  hideDraftBanner();
}

function getDraft() {
  try {
    const raw = localStorage.getItem(DRAFT_KEY);
    return raw ? JSON.parse(raw) : null;
  } catch { return null; }
}

function restoreDraft(draft) {
  $('#workoutName').value = draft.name || ('Entrenamiento ' + fmtDate(new Date()));
  $('#exerciseLog').innerHTML = '';

  draft.blocks.forEach(block => {
    addExerciseRow(block.name, { prefill: false });
    const card = [...$$('#exerciseLog .exercise-card')].pop();
    if (!card) return;
    const ex = findExercise(block.name);
    const setsContainer = card.querySelector('.sets');
    setsContainer.innerHTML = block.sets.map(s => setRowHtml({
      w: s.w !== '' ? +s.w : 0,
      reps: s.reps !== '' ? +s.reps : 0,
      rpe: s.rpe !== '' ? +s.rpe : null,
      duration_sec: s.durMin ? (+s.durMin) * 60 : (s.durSec ? +s.durSec : null),
      distance_km: s.dist !== '' ? +s.dist : null,
      note: s.note || ''
    }, ex?.type)).join('') || setRowHtml({}, ex?.type);

    bindSetEvents(card);
    renumberSets(card);
  });

  updateWorkoutSummary();
  hideDraftBanner();
}

function showDraftBanner(draft) {
  hideDraftBanner();
  const banner = document.createElement('div');
  banner.id = 'draftBanner';
  banner.className = 'draft-banner';
  const ago = Math.round((Date.now() - new Date(draft.savedAt).getTime()) / 60000);
  const when = ago < 1 ? 'hace unos segundos' : `hace ${ago} min`;
  banner.innerHTML = `
    <span>📝 Tienes un borrador sin guardar (${when})</span>
    <div>
      <button class="secondary" id="draftDiscard">Descartar</button>
      <button class="primary" id="draftRestore">Recuperar</button>
    </div>`;
  const target = $('#workout .panel');
  if (target) target.insertBefore(banner, target.firstChild);

  $('#draftRestore').onclick = () => restoreDraft(draft);
  $('#draftDiscard').onclick = () => {
    if (confirm('¿Descartar el borrador? Se perderá lo que tenías.')) clearDraft();
  };
}

function hideDraftBanner() {
  const b = $('#draftBanner');
  if (b) b.remove();
}

function checkDraftBanner() {
  const draft = getDraft();
  if (!draft || !draft.blocks?.length) {
    hideDraftBanner();
    return;
  }
  showDraftBanner(draft);
}

async function loadRemote() {
  const data = await SB.fetchAll();
  db = {
    exercises: data.exercises,
    routines: data.routines,
    workouts: data.workouts,
    bodyweight: data.bodyweight,
    userGoals: data.userGoals
  };
  if (data.userSettings && Object.keys(data.userSettings).length) {
    settings = { ...DEFAULT_SETTINGS, ...data.userSettings };
  }
}
async function refresh() {
  if (USE_SUPABASE) await loadRemote();
  else db = loadLocal();
  renderAll();
}

// =========================================================
// Navegación
// =========================================================
let nav = function(page) {
  if (page === 'more') {
    openMoreSheet();
    return;
  }
  $$('.page').forEach(x => x.classList.toggle('active', x.id === page));
  $$('.nav').forEach(x => x.classList.toggle('active', x.dataset.page === page));
  $$('.bottom-nav button').forEach(x => x.classList.toggle('active', x.dataset.page === page));
  $('#title').textContent = {
    dashboard:'Dashboard', workout:'Entrenamiento', progress:'Progreso',
    routines:'Rutinas', exercises:'Ejercicios'
  }[page] || 'Dashboard';
  window.scrollTo(0,0);
  if (page === 'progress') renderProgress();
  if (page === 'workout') checkDraftBanner();
  else hideDraftBanner();
  updateCalcFab();
};
$$('.nav').forEach(b => b.onclick = () => nav(b.dataset.page));

function buildBottomNav() {
  if ($('.bottom-nav')) return;
  const items = [
    { page:'dashboard', ico:'⌂', label:'Inicio' },
    { page:'workout',   ico:'＋', label:'Entrenar' },
    { page:'progress',  ico:'↗', label:'Progreso' },
    { page:'routines',  ico:'▦', label:'Rutinas' },
    { page:'more',      ico:'⋯', label:'Más' }
  ];
  const bnav = document.createElement('nav');
  bnav.className = 'bottom-nav';
  bnav.innerHTML = items.map(i =>
    `<button data-page="${i.page}"><span class="ico">${i.ico}</span>${i.label}</button>`
  ).join('');
  document.body.appendChild(bnav);
  bnav.querySelectorAll('button').forEach(b => b.onclick = () => nav(b.dataset.page));
}

function updateCalcFab() {
  const fab = $('#calcFab');
  if (!fab) return;
  const onWorkout = $('#workout').classList.contains('active');
  fab.classList.toggle('visible', onWorkout);
}

// =========================================================
// Sheet "Más"
// =========================================================
function openMoreSheet() {
  const sheet = $('#moreSheet');
  sheet.classList.remove('hidden');
  renderMoreMenu();
}
function closeMoreSheet() {
  $('#moreSheet').classList.add('hidden');
}
function renderMoreMenu() {
  $('#moreTitle').textContent = 'Más';
  $('#moreBody').innerHTML = `
    <div class="sheet-nav">
      <button class="sheet-item" data-more-action="exercises">
        <span class="si-ico">◇</span>
        <span class="si-label">Ejercicios</span>
        <span class="si-chev">›</span>
      </button>
      <button class="sheet-item" data-more-action="settings">
        <span class="si-ico">⚙</span>
        <span class="si-label">Ajustes</span>
        <span class="si-chev">›</span>
      </button>
      <button class="sheet-item" data-more-action="about">
        <span class="si-ico">ℹ</span>
        <span class="si-label">Acerca de</span>
        <span class="si-chev">›</span>
      </button>
    </div>`;

  $$('#moreBody [data-more-action]').forEach(b => {
    b.onclick = () => {
      const action = b.dataset.moreAction;
      if (action === 'exercises') {
        closeMoreSheet();
        // Desactivar botón "Más" visualmente
        $$('.nav, .bottom-nav button').forEach(x => x.classList.remove('active'));
        nav('exercises');
      } else if (action === 'settings') {
        renderSettingsPanel();
      } else if (action === 'about') {
        renderAboutPanel();
      }
    };
  });
}
$$('#moreSheet [data-close-sheet]').forEach(el => el.onclick = closeMoreSheet);

function renderSettingsPanel() {
  $('#moreTitle').textContent = 'Ajustes';
  $('#moreBody').innerHTML = `
    <div class="settings-section">
      <h3>Tema</h3>
      <div class="theme-options">
        <button class="theme-opt ${settings.theme === 'dark' ? 'active' : ''}" data-theme="dark">
          <span class="swatch"></span> Oscuro
        </button>
        <button class="theme-opt ${settings.theme === 'light' ? 'active' : ''}" data-theme="light">
          <span class="swatch"></span> Claro
        </button>
        <button class="theme-opt ${settings.theme === 'auto' ? 'active' : ''}" data-theme="auto">
          <span class="swatch"></span> Auto
        </button>
        <button class="theme-opt ${settings.theme === 'black' ? 'active' : ''}" data-theme="black">
          <span class="swatch"></span> Full black
        </button>
      </div>
    </div>

    <div class="settings-section">
      <h3>Color de acento</h3>
      <div class="settings-row">
        <div>
          <b>Color</b>
          <small>Elige el color principal de la app</small>
        </div>
        <div class="color-picker-row">
          <input type="color" id="accentPicker" value="${settings.accent}">
        </div>
      </div>
      <div class="settings-row">
        <div>
          <b>Hex actual</b>
        </div>
        <span class="hex" id="accentHex">${settings.accent}</span>
      </div>
    </div>

    <div class="settings-section">
      <h3>Unidades</h3>
      <div class="settings-row">
        <div>
          <b>Sistema</b>
          <small>Los datos se guardan siempre en kg</small>
        </div>
        <div class="units-toggle">
          <button class="${settings.units === 'kg' ? 'active' : ''}" data-units="kg">kg</button>
          <button class="${settings.units === 'lb' ? 'active' : ''}" data-units="lb">lb</button>
        </div>
      </div>
    </div>

    <button class="secondary" id="settingsBack" style="width:100%;margin-top:8px">← Volver</button>
  `;

  $$('#moreBody [data-theme]').forEach(b => {
    b.onclick = async () => {
      settings.theme = b.dataset.theme;
      applyTheme(settings.theme);
      await saveSettings();
      $$('#moreBody [data-theme]').forEach(x => x.classList.toggle('active', x.dataset.theme === settings.theme));
    };
  });

  const picker = $('#accentPicker');
  const hexLbl = $('#accentHex');
  picker.oninput = () => {
    settings.accent = picker.value;
    hexLbl.textContent = picker.value;
    applyAccent(picker.value);
  };
  picker.onchange = async () => { await saveSettings(); };

  $$('#moreBody [data-units]').forEach(b => {
    b.onclick = async () => {
      settings.units = b.dataset.units;
      await saveSettings();
      $$('#moreBody [data-units]').forEach(x => x.classList.toggle('active', x.dataset.units === settings.units));
      renderAll();
      if ($('#progress').classList.contains('active')) renderProgress();
    };
  });

  $('#settingsBack').onclick = renderMoreMenu;
}

function renderAboutPanel() {
  $('#moreTitle').textContent = 'Acerca de';
  $('#moreBody').innerHTML = `
    <div class="about">
      <div class="about-logo">GYM<span>TRACK</span></div>
      <p class="muted" style="text-align:center">Control de entrenamiento personal</p>
      <div class="about-meta">
        <div><span>Versión</span><span>1.0.0</span></div>
        <div><span>Santiago Rojas Doza</span><span>rojasdozasantiago@gmail.com </span></div>
        <div><span>Deploy</span><span>Vercel</span></div>
      </div>
      <p class="muted" style="margin-top:20px;font-size:12px;text-align:center">
        Hecho para uso personal :)
      </p>
      <button class="secondary" id="aboutBack" style="width:100%;margin-top:16px">← Volver</button>
    </div>
  `;
  $('#aboutBack').onclick = renderMoreMenu;
}

// =========================================================
// Calculadora
// =========================================================
let calcPlateMode = 'bar';       // bar | machine
let calcPlateSub = 'how-much';   // how-much | which

function openCalcSheet() {
  $('#calcSheet').classList.remove('hidden');
  renderCalcPlates();
}
function closeCalcSheet() {
  $('#calcSheet').classList.add('hidden');
}
$$('#calcSheet [data-close-calc]').forEach(el => el.onclick = closeCalcSheet);

$('#calcFab').onclick = openCalcSheet;

// Tabs
$$('#calcSheet .calc-tab').forEach(t => {
  t.onclick = () => {
    $$('#calcSheet .calc-tab').forEach(x => x.classList.toggle('active', x === t));
    const tab = t.dataset.calcTab;
    $('#calcPanelConv').classList.toggle('active', tab === 'conv');
    $('#calcPanelPlates').classList.toggle('active', tab === 'plates');
  };
});

// Conversión
const convKg = $('#convKg');
const convLb = $('#convLb');
convKg.oninput = () => {
  const v = parseFloat(convKg.value);
  convLb.value = isNaN(v) ? '' : (v * KG_TO_LB).toFixed(2);
};
convLb.oninput = () => {
  const v = parseFloat(convLb.value);
  convKg.value = isNaN(v) ? '' : (v / KG_TO_LB).toFixed(2);
};

// Discos
$$('#calcSheet [data-plate-mode]').forEach(b => {
  b.onclick = () => {
    calcPlateMode = b.dataset.plateMode;
    $$('#calcSheet [data-plate-mode]').forEach(x => x.classList.toggle('active', x === b));
    renderCalcPlates();
  };
});
$$('#calcSheet [data-plate-sub]').forEach(b => {
  b.onclick = () => {
    calcPlateSub = b.dataset.plateSub;
    $$('#calcSheet [data-plate-sub]').forEach(x => x.classList.toggle('active', x === b));
    renderCalcPlates();
  };
});

const DEFAULT_PLATES = [20, 15, 10, 5, 2.5, 1.25];

function renderCalcPlates() {
  const inputs = $('#plateInputs');
  const unit = 'kg';

  if (calcPlateSub === 'how-much') {
    inputs.innerHTML = `
      ${calcPlateMode === 'bar' ? `
        <label class="muted" style="display:block;margin-bottom:6px">Barra (kg)</label>
        <input class="input" id="plateBar" type="number" step="0.5" inputmode="decimal" value="20" style="margin-bottom:12px">
      ` : ''}
      <label class="muted" style="display:block;margin-bottom:6px">
        Discos por lado (${calcPlateMode === 'machine' ? 'totales' : 'por lado'})
      </label>
      <input class="input" id="plateList" type="text" inputmode="decimal" placeholder="ej. 20+10+5" style="margin-bottom:10px">
      <button class="primary" id="plateCalc" style="width:100%">Calcular</button>
    `;
    $('#plateCalc').onclick = () => {
      const bar = calcPlateMode === 'bar' ? (parseFloat($('#plateBar').value) || 0) : 0;
      const parts = ($('#plateList').value || '').split(/[+,\s]+/).map(x => parseFloat(x)).filter(x => !isNaN(x));
      const sum = parts.reduce((a,b) => a + b, 0);
      const total = calcPlateMode === 'bar' ? bar + sum * 2 : bar + sum;
      showPlateResult(total, unit, `${parts.length} disco${parts.length === 1 ? '' : 's'} ${calcPlateMode === 'bar' ? 'por lado' : 'totales'}`);
    };
  } else {
    inputs.innerHTML = `
      ${calcPlateMode === 'bar' ? `
        <label class="muted" style="display:block;margin-bottom:6px">Barra (kg)</label>
        <input class="input" id="plateBar" type="number" step="0.5" inputmode="decimal" value="20" style="margin-bottom:12px">
      ` : ''}
      <label class="muted" style="display:block;margin-bottom:6px">Peso objetivo (kg)</label>
      <input class="input" id="plateTarget" type="number" step="0.5" inputmode="decimal" placeholder="ej. 100" style="margin-bottom:10px">
      <button class="primary" id="plateCalc" style="width:100%">Calcular</button>
    `;
    $('#plateCalc').onclick = () => {
      const bar = calcPlateMode === 'bar' ? (parseFloat($('#plateBar').value) || 0) : 0;
      const target = parseFloat($('#plateTarget').value) || 0;
      if (!target) return;

      let remaining = calcPlateMode === 'bar' ? (target - bar) / 2 : target;
      if (remaining < 0) remaining = 0;
      const plates = [];
      for (const p of DEFAULT_PLATES) {
        while (remaining >= p - 0.001) {
          plates.push(p);
          remaining -= p;
        }
      }
      const achieved = calcPlateMode === 'bar'
        ? bar + plates.reduce((a,b) => a + b, 0) * 2
        : plates.reduce((a,b) => a + b, 0);

      const hint = Math.abs(achieved - target) < 0.01
        ? 'Peso exacto'
        : `Más cercano: ${achieved} kg (objetivo ${target} kg)`;
      showPlateResult(achieved, unit, hint, plates);
    };
  }
}

function showPlateResult(total, unit, hint, plates = null) {
  const result = $('#plateResult');
  let html = `<span class="big">${total.toFixed(2).replace(/\.00$/, '')} ${unit}</span>`;
  html += `<span class="hint">${hint}</span>`;
  if (plates && plates.length) {
    html += `<div class="plate-list">${plates.map(p => `<span class="plate-pill">${p}</span>`).join('')}</div>`;
  }
  result.innerHTML = html;
}

// =========================================================
// Workout UI
// =========================================================
$('#quickStart').onclick = () => {
  const draft = getDraft();
  if (!draft || !draft.blocks?.length) {
    nav('workout');
    newWorkout();
  } else {
    nav('workout');
  }
};

function newWorkout() {
  $('#workoutName').value = 'Entrenamiento ' + fmtDate(new Date());
  $('#exerciseLog').innerHTML = '';
  updateWorkoutSummary();
  hideDraftBanner();
}

function findExercise(name) {
  return db.exercises.find(e => e.name.toLowerCase() === name.toLowerCase());
}

function addExerciseRow(name = '', opts = {}) {
  const exercise = findExercise(name);
  if (!exercise && name) return;

  const prefill = opts.prefill ?? true;
  const lastSets = exercise && prefill ? SB.lastPerformanceFor(exercise.name, db.workouts) : null;

  const box = document.createElement('div');
  box.className = 'exercise-card';
  box.dataset.exercise = exercise ? exercise.name : '';
  box.dataset.type = exercise ? exercise.type : 'weight';

  const setsHtml = lastSets
    ? lastSets.map(s => setRowHtml(s, exercise?.type)).join('')
    : setRowHtml({}, exercise?.type);

  box.innerHTML = `
    <div class="panel-head">
      <div class="ex-head-info">
        <select class="exercise-select">
          <option value="">Seleccionar ejercicio</option>
          ${db.exercises.map(e =>
            `<option value="${esc(e.name)}" ${exercise && e.name === exercise.name ? 'selected' : ''}>
               ${esc(e.name)}${e.muscle_group ? ' · ' + esc(e.muscle_group) : ''}
             </option>`
          ).join('')}
        </select>
        <div class="ex-meta">
          ${exercise?.muscle_group ? `<span class="tag">${esc(exercise.muscle_group)}</span>` : ''}
          ${exercise?.type ? `<span class="tag tag-alt">${typeLabel(exercise.type)}</span>` : ''}
        </div>
      </div>
      <button class="danger remove-ex" aria-label="Eliminar ejercicio">×</button>
    </div>
    <div class="sets">${setsHtml}</div>
    <button class="secondary add-set">+ Serie</button>`;

  $('#exerciseLog').appendChild(box);

  box.querySelector('.add-set').onclick = () => {
    const ex = findExercise(box.dataset.exercise);
    box.querySelector('.sets').insertAdjacentHTML('beforeend', setRowHtml({}, ex?.type));
    bindSetEvents(box);
    renumberSets(box);
    updateWorkoutSummary();
  };
  box.querySelector('.remove-ex').onclick = () => { box.remove(); updateWorkoutSummary(); };
  box.querySelector('.exercise-select').onchange = e => {
    const newName = e.target.value;
    const newEx = findExercise(newName);
    box.dataset.exercise = newName;
    box.dataset.type = newEx?.type || 'weight';

    const last = newEx ? SB.lastPerformanceFor(newEx.name, db.workouts) : null;
    const setsContainer = box.querySelector('.sets');
    setsContainer.innerHTML = last
      ? last.map(s => setRowHtml(s, newEx?.type)).join('')
      : setRowHtml({}, newEx?.type);

    const meta = box.querySelector('.ex-meta');
    meta.innerHTML = `
      ${newEx?.muscle_group ? `<span class="tag">${esc(newEx.muscle_group)}</span>` : ''}
      ${newEx?.type ? `<span class="tag tag-alt">${typeLabel(newEx.type)}</span>` : ''}`;

    bindSetEvents(box);
    renumberSets(box);
    updateWorkoutSummary();
  };

  bindSetEvents(box);
  renumberSets(box);
  updateWorkoutSummary();
}

function typeLabel(t) {
  return {
    weight:'Peso × reps',
    reps:'Reps',
    time:'Tiempo',
    cardio:'Cardio'
  }[t] || t;
}

function setRowHtml(s = {}, exerciseType = 'weight') {
  const isCardio = exerciseType === 'cardio';
  const isTime   = exerciseType === 'time';

  const reps = s.reps ?? '';
  const weight = s.w != null && s.w !== '' ? kgToDisplay(s.w) : '';
  const rpe = s.rpe ?? '';
  const durSec = isCardio && s.duration_sec ? Math.round(s.duration_sec / 60) : (s.duration_sec ?? '');
  const dist = s.distance_km ?? '';
  const note = s.note ?? '';
  const hasNote = !!note;

  if (isCardio) {
    return `
      <div class="set-row cardio-row ${hasNote ? 'has-note' : ''}">
        <span class="set-num"></span>
        <input class="input duration-min" type="number" inputmode="numeric" enterkeyhint="next" placeholder="min" value="${durSec}">
        <input class="input distance" type="number" step="0.01" inputmode="decimal" enterkeyhint="next" placeholder="km (opc.)" value="${dist}">
        <input class="input rpe" type="number" step="0.5" inputmode="decimal" enterkeyhint="done" placeholder="RPE" value="${rpe}">
        <button class="note-toggle" type="button" aria-label="Añadir nota" title="Nota">${hasNote ? '✎' : '+'}</button>
        <button class="danger del-set" aria-label="Eliminar serie">×</button>
        <input class="input set-note ${hasNote ? '' : 'hidden'}" type="text" enterkeyhint="done" placeholder="nota (sensaciones, clima...)" value="${esc(note)}" maxlength="40">
      </div>`;
  }

  return `
    <div class="set-row ${hasNote ? 'has-note' : ''}">
      <span class="set-num"></span>
      ${isTime
        ? `<input class="input duration" type="number" inputmode="numeric" enterkeyhint="next" placeholder="seg" value="${durSec}">`
        : `<input class="input weight" type="number" step="0.5" inputmode="decimal" enterkeyhint="next" placeholder="${unitLabel()}" value="${weight}">`
      }
      <input class="input reps" type="number" inputmode="numeric" enterkeyhint="next" placeholder="reps" value="${reps}">
      <input class="input rpe" type="number" step="0.5" inputmode="decimal" enterkeyhint="done" placeholder="RPE" value="${rpe}">
      <button class="note-toggle" type="button" aria-label="Añadir nota" title="Nota">${hasNote ? '✎' : '+'}</button>
      <button class="danger del-set" aria-label="Eliminar serie">×</button>
      <input class="input set-note ${hasNote ? '' : 'hidden'}" type="text" enterkeyhint="done" placeholder="nota (fallo, drop set, ...)" value="${esc(note)}" maxlength="40">
    </div>`;
}

function bindSetEvents(box) {
  box.querySelectorAll('.set-row .del-set').forEach(btn => {
    btn.onclick = () => {
      btn.closest('.set-row').remove();
      renumberSets(box);
      updateWorkoutSummary();
    };
  });
  box.querySelectorAll('.set-row .note-toggle').forEach(btn => {
    btn.onclick = () => {
      const row = btn.closest('.set-row');
      const input = row.querySelector('.set-note');
      const hidden = input.classList.toggle('hidden');
      if (!hidden) input.focus();
      btn.textContent = hidden ? '+' : '✎';
    };
  });
}

function renumberSets(box) {
  box.querySelectorAll('.set-row').forEach((r, i) => {
    r.querySelector('.set-num').textContent = i + 1;
  });
}

$('#addExercise').onclick = () => {
  modal(
    'Añadir ejercicio',
    `<div class="form">
       <select id="pickEx" class="input">
         <option value="">Seleccionar ejercicio</option>
         ${db.exercises.map(e =>
           `<option value="${esc(e.name)}">${esc(e.name)}${e.muscle_group ? ' · ' + esc(e.muscle_group) : ''}</option>`
         ).join('')}
       </select>
       <label class="muted"><input type="checkbox" id="prefillEx" checked> Usar la última sesión como base</label>
       <button class="primary" id="ok">Añadir</button>
     </div>`,
    () => {
      $('#ok').onclick = () => {
        const name = $('#pickEx').value;
        if (!name) return;
        addExerciseRow(name, { prefill: $('#prefillEx').checked });
        $('#modal').classList.add('hidden');
      };
    }
  );
};

$('#loadRoutine').onclick = () => {
  if (!db.routines.length) return alert('No tienes rutinas guardadas.');
  modal(
    'Cargar rutina',
    `<div class="form">
       <select id="pickRoutine" class="input">
         <option value="">Seleccionar rutina</option>
         ${db.routines.map((r,i) =>
           `<option value="${i}">${esc(r.name)} — ${r.ex.length} ejercicios</option>`
         ).join('')}
       </select>
       <label class="muted"><input type="checkbox" id="prefillRoutine" checked> Usar la última sesión de cada ejercicio</label>
       <label class="muted"><input type="checkbox" id="replaceLog" checked> Reemplazar el log actual</label>
       <button class="primary" id="ok">Cargar</button>
     </div>`,
    () => {
      $('#ok').onclick = () => {
        const idx = $('#pickRoutine').value;
        if (idx === '') return;
        clearDraft();
        const routine = db.routines[+idx];
        const prefill = $('#prefillRoutine').checked;
        if ($('#replaceLog').checked) {
          $('#exerciseLog').innerHTML = '';
          $('#workoutName').value = routine.name + ' — ' + fmtDate(new Date());
        }
        routine.ex.forEach(ex => {
          const name = typeof ex === 'string' ? ex : ex.name;
          addExerciseRow(name, { prefill });
        });
        $('#modal').classList.add('hidden');
      };
    }
  );
};

$('#saveWorkout').onclick = async () => {
  const blocks = [];
  $$('#exerciseLog .exercise-card').forEach(c => {
    const name = c.dataset.exercise;
    if (!name) return;
    const type = c.dataset.type;
    const sets = [];
    c.querySelectorAll('.set-row').forEach(r => {
      const wRaw = +r.querySelector('.weight')?.value || 0;
      const w = displayToKg(wRaw) || 0;
      const durSec = +r.querySelector('.duration')?.value || 0;
      const durMin = +r.querySelector('.duration-min')?.value || 0;
      const dist = +r.querySelector('.distance')?.value || null;
      const reps = +r.querySelector('.reps')?.value || 0;
      const rpe = +r.querySelector('.rpe')?.value || null;
      const note = r.querySelector('.set-note')?.value.trim() || '';

      if (type === 'cardio') {
        if (!durMin) return;
        sets.push({ w: 0, reps: 0, rpe, duration_sec: durMin * 60, distance_km: dist, note });
      } else if (type === 'time' && durSec) {
        sets.push({ w: 0, reps: 0, rpe, duration_sec: durSec, distance_km: null, note });
      } else if (type !== 'time' && (w || reps)) {
        sets.push({ w, reps, rpe, duration_sec: null, distance_km: null, note });
      }
    });
    if (sets.length) blocks.push({ name, sets });
  });
  if (!blocks.length) return alert('Agrega al menos un ejercicio con una serie válida.');

  const name = $('#workoutName').value || 'Entrenamiento';

  try {
    clearDraft();
    if (USE_SUPABASE) {
      await SB.saveWorkout(name, blocks, db.exercises);
    } else {
      db.workouts.unshift({
        id: Date.now(), name, date: new Date().toISOString(),
        type: 'strength', ex: blocks
      });
      saveLocal();
    }
    await refresh();
    openHistoryDrawer('workout');
  } catch (e) {
    alert('Error guardando: ' + e.message);
    console.error(e);
  }
};

function updateWorkoutSummary() {
  let totalSets = 0, totalVol = 0, cardioMin = 0;
  $$('#exerciseLog .exercise-card').forEach(c => {
    const type = c.dataset.type;
    const sets = c.querySelectorAll('.set-row');
    totalSets += sets.length;
    sets.forEach(r => {
      if (type === 'cardio') {
        cardioMin += +r.querySelector('.duration-min')?.value || 0;
      } else {
        const wRaw = +r.querySelector('.weight')?.value || 0;
        const w = displayToKg(wRaw) || 0;
        const reps = +r.querySelector('.reps')?.value || 0;
        totalVol += w * reps;
      }
    });
  });
  const el = $('#workoutSummary');
  if (el) {
    const parts = [];
    parts.push(`${$$('#exerciseLog .exercise-card').length} ejercicios`);
    parts.push(`${totalSets} series`);
    if (totalVol) parts.push(`${Math.round(kgToDisplay(totalVol)).toLocaleString()} ${unitLabel()}`);
    if (cardioMin) parts.push(`${cardioMin} min cardio`);
    el.textContent = parts.join(' · ');
  }
}
document.addEventListener('input', e => {
  if (e.target.closest('#exerciseLog')) updateWorkoutSummary();
});

// =========================================================
// Dashboard
// =========================================================
function renderDashboard() {
  const ws = db.workouts;
  $('#statWorkouts').textContent = ws.length;

  const vol = ws.reduce((a,w) => a + (w.ex || []).reduce((x,e) =>
    x + e.sets.reduce((z,s) => z + (s.w || 0) * (s.reps || 0), 0), 0), 0);
  $('#statVolume').textContent = Math.round(kgToDisplay(vol)).toLocaleString() + ' ' + unitLabel();

  const exSet = new Set();
  ws.forEach(w => (w.ex || []).forEach(e => exSet.add(e.name)));
  $('#statExercises').textContent = exSet.size;

  let prs = 0;
  for (const ex of db.exercises) {
    let best = 0;
    ws.flatMap(w => (w.ex || []).filter(e => e.name === ex.name)).forEach(e =>
      e.sets.forEach(s => {
        const est = (s.w || 0) * (1 + (s.reps || 0) / 30);
        if (est > best) best = est;
      })
    );
    if (best) prs++;
  }
  $('#statPRs').textContent = prs;

  $('#recent').innerHTML = ws.slice(0,5).map(w => {
    const cardioMin = (w.ex || []).reduce((a,e) =>
      a + e.sets.reduce((z,s) => z + (s.duration_sec ? Math.round(s.duration_sec / 60) : 0), 0), 0);
    const totalSets = (w.ex || []).reduce((a,e) => a + e.sets.length, 0);
    const hasCardio = (w.ex || []).some(e => {
      const ex = findExercise(e.name);
      return ex?.type === 'cardio';
    });

    return `<div class="row">
       <div>
         <b>${esc(w.name)}</b>
         <div class="statline">
           ${w.ex.length} ejercicios · ${totalSets} series${hasCardio ? ` · ${cardioMin} min cardio` : ''}
         </div>
       </div>
       <span class="date">${fmtDateLong(w.date)}</span>
     </div>`;
  }).join('') || '<div class="empty">Todavía no hay entrenamientos.</div>';

  const now = new Date(), days = [];
  for (let i = 6; i >= 0; i--) {
    const d = new Date(now); d.setDate(now.getDate() - i);
    const count = ws.filter(w => new Date(w.date).toDateString() === d.toDateString()).length;
    days.push({ d, count });
  }
  const mx = Math.max(1, ...days.map(x => x.count));
  $('#week').innerHTML = days.map(x =>
    `<div class="day">
       <div class="bar" style="height:${10 + x.count / mx * 105}px"></div>
       <span>${x.d.toLocaleDateString('es-CR',{weekday:'short'}).slice(0,2)}</span>
     </div>`
  ).join('');
}

// =========================================================
// Historial (drawer)
// =========================================================
$('#openHistory').onclick = () => openHistoryDrawer(currentPage());

function currentPage() {
  const active = $('.page.active');
  return active ? active.id : 'dashboard';
}

function openHistoryDrawer(context) {
  historyContext = context || currentPage();
  $('#historyDrawer').classList.remove('hidden');
  document.body.style.overflow = 'hidden';

  if (historyContext === 'progress') {
    $('#drawerTitle').textContent = 'Historial';
    $('#drawerSubtitle').textContent = progressExercise ? `Sesiones de ${progressExercise}` : 'Sesiones por ejercicio';
  } else if (historyContext === 'exercises') {
    $('#drawerTitle').textContent = 'Historial';
    $('#drawerSubtitle').textContent = 'Por ejercicio';
  } else {
    $('#drawerTitle').textContent = 'Historial';
    $('#drawerSubtitle').textContent = 'Últimos 20 entrenamientos';
  }

  renderDrawerContent();
}

function closeHistoryDrawer() {
  $('#historyDrawer').classList.add('hidden');
  document.body.style.overflow = '';
}
$('#drawerClose').onclick = closeHistoryDrawer;
$('#drawerOverlay').onclick = closeHistoryDrawer;
document.addEventListener('keydown', e => {
  if (e.key === 'Escape' && !$('#historyDrawer').classList.contains('hidden')) closeHistoryDrawer();
});

function renderDrawerContent() {
  const body = $('#drawerBody');
  const foot = $('#drawerFoot');
  foot.classList.add('hidden');

  if (historyContext === 'exercises') {
    body.innerHTML = renderHistoryByExercise();
    bindHistoryByExercise(body);
    return;
  }

  let workouts = db.workouts;

  if (historyContext === 'progress' && progressExercise) {
    workouts = workouts.filter(w => (w.ex || []).some(e => e.name === progressExercise));
  } else {
    if (db.workouts.length > 20) {
      workouts = db.workouts.slice(0, 20);
      foot.classList.remove('hidden');
      $('#drawerShowAll').onclick = () => {
        foot.classList.add('hidden');
        body.innerHTML = renderHistoryList(db.workouts);
        bindHistoryList(body);
      };
    }
  }

  if (!workouts.length) {
    body.innerHTML = '<div class="empty">No hay sesiones registradas.</div>';
    return;
  }

  body.innerHTML = renderHistoryList(workouts);
  bindHistoryList(body);
}

function renderHistoryList(workouts) {
  const unit = unitLabel();
  return workouts.map(w => {
    const totalVol = (w.ex || []).reduce((a,e) =>
      a + e.sets.reduce((z,s) => z + (s.w || 0) * (s.reps || 0), 0), 0);
    const totalSets = (w.ex || []).reduce((a,e) => a + e.sets.length, 0);
    const cardioMin = (w.ex || []).reduce((a,e) =>
      a + e.sets.reduce((z,s) => z + (s.duration_sec ? Math.round(s.duration_sec / 60) : 0), 0), 0);

    return `
      <div class="history-item" data-id="${w.id}">
        <button class="history-head" type="button">
          <div class="hh-left">
            <div class="hh-title">${esc(w.name)}</div>
            <div class="statline">
              ${fmtDateTime(w.date)} · ${w.ex.length} ej · ${totalSets} series
              ${totalVol ? ` · ${Math.round(kgToDisplay(totalVol)).toLocaleString()} ${unit}` : ''}
              ${cardioMin ? ` · ${cardioMin} min cardio` : ''}
            </div>
          </div>
          <span class="chev">▸</span>
        </button>
        <div class="history-body hidden">
          ${w.ex.map(block => {
            const ex = findExercise(block.name);
            const isCardio = ex?.type === 'cardio' || block.type === 'cardio';
            return `
            <div class="hist-block">
              <div class="hist-block-head">
                <b>${esc(block.name)}</b>
                ${block.muscle_group ? `<span class="tag">${esc(block.muscle_group)}</span>` : ''}
                ${isCardio ? '<span class="tag tag-alt">Cardio</span>' : ''}
              </div>
              <div class="hist-sets">
                ${block.sets.map((s, i) => `
                  <div class="hist-set">
                    <span class="hs-num">${i+1}</span>
                    ${isCardio
                      ? `<span class="hs-val">${Math.round((s.duration_sec || 0) / 60)} min${s.distance_km ? ` · ${s.distance_km} km` : ''}</span>`
                      : s.duration_sec
                        ? `<span class="hs-val">${s.duration_sec}s</span>`
                        : `<span class="hs-val">${kgToDisplay(s.w || 0)} ${unit} × ${s.reps || 0}</span>`}
                    ${s.rpe ? `<span class="hs-rpe">RPE ${s.rpe}</span>` : ''}
                    ${s.note ? `<span class="hs-note">${esc(s.note)}</span>` : ''}
                  </div>
                `).join('')}
              </div>
            </div>`;
          }).join('')}
          <div class="hist-actions">
            <button class="secondary" data-repeat-workout="${w.id}">Repetir</button>
            <button class="danger" data-del-workout="${w.id}">Eliminar</button>
          </div>
        </div>
      </div>`;
  }).join('');
}

function renderHistoryByExercise() {
  const usedNames = new Set(db.workouts.flatMap(w => (w.ex || []).map(e => e.name)));
  const sorted = [...usedNames].sort();

  if (!sorted.length) return '<div class="empty">Sin datos.</div>';

  const unit = unitLabel();

  return sorted.map(name => {
    const sessions = db.workouts.filter(w => (w.ex || []).some(e => e.name === name));
    const ex = findExercise(name);
    const isCardio = ex?.type === 'cardio';

    return `
      <div class="history-item" data-exercise="${esc(name)}">
        <button class="history-head" type="button">
          <div class="hh-left">
            <div class="hh-title">${esc(name)}</div>
            <div class="statline">${sessions.length} sesione${sessions.length === 1 ? '' : 's'}${isCardio ? ' · Cardio' : ''}</div>
          </div>
          <span class="chev">▸</span>
        </button>
        <div class="history-body hidden">
          ${sessions.map(w => {
            const block = w.ex.find(e => e.name === name);
            if (!block) return '';
            return `
              <div class="hist-block">
                <div class="hist-block-head">
                  <b>${esc(w.name)}</b>
                  <span class="statline">${fmtDateTime(w.date)}</span>
                </div>
                <div class="hist-sets">
                  ${block.sets.map((s, i) => `
                    <div class="hist-set">
                      <span class="hs-num">${i+1}</span>
                      ${isCardio
                        ? `<span class="hs-val">${Math.round((s.duration_sec || 0) / 60)} min${s.distance_km ? ` · ${s.distance_km} km` : ''}</span>`
                        : s.duration_sec
                          ? `<span class="hs-val">${s.duration_sec}s</span>`
                          : `<span class="hs-val">${kgToDisplay(s.w || 0)} ${unit} × ${s.reps || 0}</span>`}
                      ${s.rpe ? `<span class="hs-rpe">RPE ${s.rpe}</span>` : ''}
                      ${s.note ? `<span class="hs-note">${esc(s.note)}</span>` : ''}
                    </div>
                  `).join('')}
                </div>
              </div>`;
          }).join('')}
        </div>
      </div>`;
  }).join('');
}

function bindHistoryList(container) {
  container.querySelectorAll('.history-head').forEach(btn => {
    btn.onclick = () => {
      const item = btn.closest('.history-item');
      const body = item.querySelector('.history-body');
      const chev = item.querySelector('.chev');
      const open = !body.classList.toggle('hidden');
      chev.textContent = open ? '▾' : '▸';
    };
  });
  container.querySelectorAll('[data-repeat-workout]').forEach(b => {
    b.onclick = () => {
      const id = b.dataset.repeatWorkout;
      const w = db.workouts.find(x => String(x.id) === String(id));
      if (!w) return;
      loadWorkoutIntoLog(w);
      closeHistoryDrawer();
    };
  });
  container.querySelectorAll('[data-del-workout]').forEach(b => {
    b.onclick = async () => {
      if (!confirm('¿Eliminar este entrenamiento?')) return;
      const id = b.dataset.delWorkout;
      try {
        if (USE_SUPABASE) await SB.deleteWorkout(id);
        else {
          db.workouts = db.workouts.filter(w => String(w.id) !== String(id));
          saveLocal();
        }
        await refresh();
        renderDrawerContent();
      } catch (e) { alert('Error: ' + e.message); }
    };
  });
}

function bindHistoryByExercise(container) {
  container.querySelectorAll('.history-head').forEach(btn => {
    btn.onclick = () => {
      const item = btn.closest('.history-item');
      const body = item.querySelector('.history-body');
      const chev = item.querySelector('.chev');
      const open = !body.classList.toggle('hidden');
      chev.textContent = open ? '▾' : '▸';
    };
  });
}

function loadWorkoutIntoLog(w) {
  nav('workout');
  $('#exerciseLog').innerHTML = '';
  $('#workoutName').value = w.name + ' — ' + fmtDate(new Date());
  (w.ex || []).forEach(block => {
    addExerciseRow(block.name, { prefill: false });
    const card = [...$$('#exerciseLog .exercise-card')].pop();
    const ex = findExercise(block.name);
    const setsContainer = card.querySelector('.sets');
    setsContainer.innerHTML = block.sets.map(s => setRowHtml(s, ex?.type)).join('');
    bindSetEvents(card);
    renumberSets(card);
  });
  updateWorkoutSummary();
  hideDraftBanner();
}

// =========================================================
// Rutinas
// =========================================================
function renderRoutines() {
  $('#routineList').innerHTML = db.routines.map((r,i) =>
    `<div class="row">
       <div>
         <b>${esc(r.name)}</b>
         <div class="routine-ex">${r.ex.map(e => esc(typeof e === 'string' ? e : e.name)).join(' · ')}</div>
       </div>
       <div class="routine-actions">
         <button class="secondary" data-use-routine="${i}">Usar</button>
         <button class="secondary" data-edit-routine="${i}">Editar</button>
         <button class="danger" data-del-routine="${i}">Eliminar</button>
       </div>
     </div>`
  ).join('') || '<div class="empty">No hay rutinas.</div>';

  $$('#routineList [data-use-routine]').forEach(b => {
    b.onclick = () => {
      const routine = db.routines[+b.dataset.useRoutine];
      nav('workout');
      $('#exerciseLog').innerHTML = '';
      $('#workoutName').value = routine.name + ' — ' + fmtDate(new Date());
      routine.ex.forEach(ex => {
        const name = typeof ex === 'string' ? ex : ex.name;
        addExerciseRow(name, { prefill: true });
      });
      if (!routine.ex.length) alert('Esa rutina no tiene ejercicios.');
    };
  });

  $$('#routineList [data-edit-routine]').forEach(b => {
    b.onclick = () => openRoutineModal(db.routines[+b.dataset.editRoutine], +b.dataset.editRoutine);
  });

  $$('#routineList [data-del-routine]').forEach(b => {
    b.onclick = async () => {
      const r = db.routines[+b.dataset.delRoutine];
      if (!confirm(`¿Eliminar la rutina "${r.name}"?`)) return;
      try {
        if (USE_SUPABASE) await SB.deleteRoutine(r.id);
        else { db.routines.splice(+b.dataset.delRoutine, 1); saveLocal(); }
        await refresh();
      } catch (e) { alert('Error: ' + e.message); }
    };
  });
}

// =========================================================
// Ejercicios
// =========================================================
function renderExercises() {
  $('#exerciseList').innerHTML = db.exercises.map((e,i) => `
    <div class="exercise-tile">
      <div class="tile-head">
        <b>${esc(e.name)}</b>
        <div class="tile-tags">
          ${e.muscle_group ? `<span class="tag">${esc(e.muscle_group)}</span>` : ''}
          ${e.type ? `<span class="tag tag-alt">${typeLabel(e.type)}</span>` : ''}
        </div>
      </div>
      ${e.notes ? `<div class="tile-notes">${esc(e.notes)}</div>` : ''}
      <div class="tile-actions">
        <button class="secondary" data-edit-ex="${i}">Editar</button>
        <button class="danger" data-del-ex="${i}">Eliminar</button>
      </div>
    </div>
  `).join('') || '<div class="empty">No hay ejercicios.</div>';

  $$('#exerciseList [data-edit-ex]').forEach(b => {
    b.onclick = () => openExerciseModal(db.exercises[+b.dataset.editEx], +b.dataset.editEx);
  });

  $$('#exerciseList [data-del-ex]').forEach(b => {
    b.onclick = async () => {
      const ex = db.exercises[+b.dataset.delEx];
      if (!confirm(`¿Eliminar "${ex.name}"? Se quitará también de rutinas y entrenamientos.`)) return;
      try {
        if (USE_SUPABASE) await SB.deleteExercise(ex.id);
        else {
          db.exercises.splice(+b.dataset.delEx, 1);
          db.routines.forEach(r => r.ex = r.ex.filter(x =>
            (typeof x === 'string' ? x : x.name).toLowerCase() !== ex.name.toLowerCase()));
          db.workouts.forEach(w => w.ex = (w.ex || []).filter(x =>
            x.name.toLowerCase() !== ex.name.toLowerCase()));
          saveLocal();
        }
        await refresh();
      } catch (e) { alert('Error: ' + e.message); }
    };
  });
}

// =========================================================
// PROGRESO
// =========================================================
function renderProgress() {
  renderBodyweightCard();
  renderProgressExercise();
}

function renderBodyweightCard() {
  const logs = [...db.bodyweight].sort((a,b) => a.date.localeCompare(b.date));
  const last = logs[logs.length - 1];
  const goal = db.userGoals?.target_weight_kg;
  const unit = unitLabel();

  $('#bwLast').textContent = last ? `${kgToDisplay(last.weight)} ${unit}` : '—';
  $('#bwDate').textContent = last ? fmtDateLong(last.date) : 'Sin registros';

  if (last && goal) {
    const diff = kgToDisplay(last.weight - goal);
    const sign = diff > 0 ? '+' : '';
    $('#bwDate').textContent += ` · objetivo ${kgToDisplay(goal)} ${unit} (${sign}${diff})`;
  }

  const today = todayLocalISO();
  $('#bwInput').value = '';
  $('#bwFatInput').value = '';
  $('#bwDateInput').value = today;
  $('#goalWeight').value = goal != null ? kgToDisplay(goal) : '';
  $('#goalFat').value = db.userGoals?.target_body_fat_pct ?? '';
  $('#bwInput').placeholder = unit;
  $('#goalWeight').placeholder = `${unit} objetivo`;

  $('#bwSave').onclick = async () => {
    const weightDisplay = +$('#bwInput').value;
    const weight = displayToKg(weightDisplay);
    const fat = +$('#bwFatInput').value || null;
    const date = $('#bwDateInput').value || today;
    if (!weight) return;
    try {
      if (USE_SUPABASE) {
        await SB.upsertBodyweight(weight, date, fat);
      } else {
        const existing = db.bodyweight.find(b => b.date === date);
        if (existing) { existing.weight = weight; existing.body_fat_pct = fat; }
        else db.bodyweight.push({ id: Date.now(), weight, body_fat_pct: fat, date, note: '' });
        saveLocal();
      }
      await refresh();
    } catch (e) { alert('Error: ' + e.message); }
  };

  $('#goalSave').onclick = async () => {
    const gwDisplay = +$('#goalWeight').value || null;
    const gw = gwDisplay != null ? displayToKg(gwDisplay) : null;
    const gf = +$('#goalFat').value || null;
    try {
      if (USE_SUPABASE) {
        await SB.upsertGoals(gw, gf);
      } else {
        db.userGoals = { target_weight_kg: gw, target_body_fat_pct: gf };
        saveLocal();
      }
      await refresh();
    } catch (e) { alert('Error: ' + e.message); }
  };

  const displayLogs = logs.map(l => ({ x: l.date, y: kgToDisplay(l.weight) }));
  const displayGoal = goal != null ? kgToDisplay(goal) : null;

  $('#bwChart').innerHTML = logs.length >= 2
    ? drawLineChart(displayLogs, {
        color:'#7cc4ff', unit, target: displayGoal, height: 200
      })
    : '<div class="empty" style="padding:20px 0">Registra tu peso 2+ veces para ver la tendencia.</div>';

  $('#bwList').innerHTML = [...logs].reverse().slice(0,10).map(l => `
    <div class="hist-set">
      <span class="hs-num">⚖</span>
      <span class="hs-val">${kgToDisplay(l.weight)} ${unit}</span>
      ${l.body_fat_pct ? `<span class="hs-rpe">${l.body_fat_pct}% grasa</span>` : ''}
      <span class="statline">${fmtDateLong(l.date)}</span>
      <button class="danger" data-del-bw="${l.id}" style="margin-left:auto">×</button>
    </div>
  `).join('') || '';

  $$('#bwList [data-del-bw]').forEach(b => {
    b.onclick = async () => {
      const id = b.dataset.delBw;
      try {
        if (USE_SUPABASE) await SB.deleteBodyweight(id);
        else {
          db.bodyweight = db.bodyweight.filter(x => String(x.id) !== String(id));
          saveLocal();
        }
        await refresh();
      } catch (e) { alert('Error: ' + e.message); }
    };
  });
}

function renderProgressExercise() {
  const selectEl = $('#progressExercise');
  const usedNames = new Set(db.workouts.flatMap(w => (w.ex || []).map(e => e.name)));
  const available = db.exercises.filter(e => usedNames.has(e.name));

  if (!available.length) {
    $('#progressChart').innerHTML = '<div class="empty">Registra entrenamientos para ver tu progreso.</div>';
    $('#progressStats').innerHTML = '';
    $('#progressList').innerHTML = '';
    selectEl.innerHTML = '<option value="">Sin datos aún</option>';
    return;
  }

  if (!progressExercise || !available.find(e => e.name === progressExercise)) {
    progressExercise = available[0].name;
  }

  selectEl.innerHTML = available.map(e =>
    `<option value="${esc(e.name)}" ${e.name === progressExercise ? 'selected' : ''}>${esc(e.name)}</option>`
  ).join('');
  selectEl.onchange = () => { progressExercise = selectEl.value; renderProgressExercise(); };

  const sessions = [];
  db.workouts.forEach(w => {
    const block = (w.ex || []).find(e => e.name === progressExercise);
    if (!block) return;
    const best1RM = Math.max(...block.sets.map(s =>
      (s.w || 0) * (1 + (s.reps || 0) / 30)), 0);
    const volume = block.sets.reduce((a,s) => a + (s.w || 0) * (s.reps || 0), 0);
    const totalDuration = block.sets.reduce((a,s) => a + (s.duration_sec || 0), 0);
    const totalDistance = block.sets.reduce((a,s) => a + (s.distance_km || 0), 0);
    sessions.push({ date: w.date, name: w.name, block, best1RM, volume, totalDuration, totalDistance });
  });
  sessions.sort((a,b) => new Date(a.date) - new Date(b.date));

  if (!sessions.length) {
    $('#progressChart').innerHTML = '<div class="empty">Sin datos para este ejercicio.</div>';
    return;
  }

  const ex = findExercise(progressExercise);
  const isCardio = ex?.type === 'cardio';
  const unit = unitLabel();

  const allSets = sessions.flatMap(s => s.block.sets);
  const best1RM = Math.max(...sessions.map(s => s.best1RM));
  const bestSet = allSets.reduce((best, s) =>
    ((s.w || 0) > (best.w || 0) ? s : best), { w:0, reps:0 });
  const totalVol = sessions.reduce((a,s) => a + s.volume, 0);
  const totalSessions = sessions.length;

  if (isCardio) {
    const totalMin = sessions.reduce((a,s) => a + Math.round(s.totalDuration / 60), 0);
    const totalKm = sessions.reduce((a,s) => a + s.totalDistance, 0);
    const maxMin = Math.max(...sessions.map(s => Math.round(s.totalDuration / 60)));
    $('#progressStats').innerHTML = `
      <div class="pstat"><span>Mejor sesión</span><b>${maxMin} min</b></div>
      <div class="pstat"><span>Tiempo total</span><b>${totalMin} min</b></div>
      <div class="pstat"><span>Distancia total</span><b>${totalKm.toFixed(1)} km</b></div>
      <div class="pstat"><span>Sesiones</span><b>${totalSessions}</b></div>
    `;
  } else {
    $('#progressStats').innerHTML = `
      <div class="pstat"><span>PR estimado</span><b>${kgToDisplay(best1RM)} ${unit}</b></div>
      <div class="pstat"><span>Mejor serie</span><b>${kgToDisplay(bestSet.w || 0)} ${unit} × ${bestSet.reps || 0}</b></div>
      <div class="pstat"><span>Volumen total</span><b>${(kgToDisplay(totalVol)/1000).toFixed(1)} t</b></div>
      <div class="pstat"><span>Sesiones</span><b>${totalSessions}</b></div>
    `;
  }

  const points = sessions.map(s => ({
    x: s.date,
    y: isCardio
      ? (progressMode === '1rm' ? Math.round(s.totalDuration / 60) : s.totalDistance)
      : (progressMode === '1rm' ? kgToDisplay(s.best1RM) : kgToDisplay(s.volume))
  }));
  const chartUnit = isCardio
    ? (progressMode === '1rm' ? 'min' : 'km')
    : (progressMode === '1rm' ? unit : `${unit}·rep`);
  const color = progressMode === '1rm' ? settings.accent : '#ff9f4a';

  const toggleLabels = isCardio
    ? ['Minutos', 'Distancia']
    : ['1RM estimado', 'Volumen'];
  $$('.toggle').forEach((t, i) => {
    t.textContent = toggleLabels[i];
    t.dataset.mode = i === 0 ? '1rm' : 'volume';
  });

  $('#progressChart').innerHTML = points.length >= 2
    ? drawLineChart(points, { color, unit: chartUnit, height: 260 })
    : '<div class="empty" style="padding:20px 0">Necesitas 2+ sesiones para ver la gráfica.</div>';

  const recent = [...sessions].reverse().slice(0,5);
  $('#progressList').innerHTML = recent.map(s => {
    const sets = s.block.sets.map(x => {
      if (isCardio) return `${Math.round((x.duration_sec || 0) / 60)}min${x.distance_km ? `/${x.distance_km}km` : ''}`;
      return x.duration_sec ? `${x.duration_sec}s` : `${kgToDisplay(x.w || 0)}×${x.reps || 0}`;
    }).join(' · ');
    const isPR = !isCardio && Math.abs(s.best1RM - best1RM) < 0.01;
    return `
      <div class="hist-set">
        <span class="statline">${fmtDate(s.date)}</span>
        <span class="hs-val" style="flex:1">${sets}</span>
        ${!isCardio ? `<span class="hs-rpe">1RM ${kgToDisplay(s.best1RM)}</span>` : ''}
        ${isPR ? '<span class="tag">PR</span>' : ''}
        <button class="secondary" style="padding:6px 10px;min-height:32px" data-rep-date="${s.date}">↻</button>
      </div>`;
  }).join('');

  $$('#progressList [data-rep-date]').forEach(b => {
    b.onclick = () => {
      const date = b.dataset.repDate;
      const w = db.workouts.find(x => x.date === date);
      if (!w) return;
      loadWorkoutIntoLog(w);
    };
  });

  $$('.toggle').forEach(t => {
    t.classList.toggle('active', t.dataset.mode === progressMode);
    t.onclick = () => {
      progressMode = t.dataset.mode;
      renderProgressExercise();
    };
  });
}

// =========================================================
// Gráfica SVG
// =========================================================
function drawLineChart(points, opts = {}) {
  const W = 800, H = opts.height || 220;
  const padL = 44, padR = 16, padT = 20, padB = 36;
  const color = opts.color || settings.accent;
  const unit = opts.unit || '';
  const target = opts.target;

  if (points.length < 2) return '';

  const xs = points.map(p => new Date(p.x).getTime());
  const ys = points.map(p => p.y);
  const minX = Math.min(...xs), maxX = Math.max(...xs);
  const rawMinY = Math.min(...ys, target != null ? target : Infinity);
  const rawMaxY = Math.max(...ys, target != null ? target : -Infinity);
  const spanY = Math.max(1, rawMaxY - rawMinY);
  const minY = rawMinY - spanY * 0.1;
  const maxY = rawMaxY + spanY * 0.1;

  const xScale = t => padL + ((t - minX) / Math.max(1, maxX - minX)) * (W - padL - padR);
  const yScale = v => padT + (1 - (v - minY) / (maxY - minY)) * (H - padT - padB);

  const gridLines = 4;
  let grid = '';
  for (let i = 0; i <= gridLines; i++) {
    const v = minY + (maxY - minY) * (i / gridLines);
    const y = yScale(v);
    grid += `<line x1="${padL}" y1="${y}" x2="${W - padR}" y2="${y}" stroke="currentColor" stroke-opacity="0.12" stroke-width="1"/>`;
    grid += `<text x="${padL - 8}" y="${y + 4}" text-anchor="end" fill="currentColor" fill-opacity="0.5" font-size="11">${Math.round(v)}</text>`;
  }

  const path = points.map((p, i) =>
    `${i === 0 ? 'M' : 'L'} ${xScale(xs[i])} ${yScale(p.y)}`
  ).join(' ');

  const area = `${path} L ${xScale(xs[xs.length-1])} ${yScale(minY)} L ${xScale(xs[0])} ${yScale(minY)} Z`;

  const maxIdx = ys.indexOf(rawMaxY);
  const dots = points.map((p, i) => {
    const isMax = i === maxIdx;
    return `<circle cx="${xScale(xs[i])}" cy="${yScale(p.y)}" r="${isMax ? 5 : 3.5}"
      fill="${isMax ? color : 'var(--panel2)'}" stroke="${color}" stroke-width="2"/>`;
  }).join('');

  const targetLine = target != null
    ? `<line x1="${padL}" y1="${yScale(target)}" x2="${W - padR}" y2="${yScale(target)}"
        stroke="#7cc4ff" stroke-width="1.5" stroke-dasharray="6 6"/>
       <text x="${W - padR}" y="${yScale(target) - 6}" text-anchor="end" fill="#7cc4ff" font-size="11">objetivo ${target}${unit}</text>`
    : '';

  const gradId = 'grad-' + color.replace('#','');

  return `
    <svg class="chart" viewBox="0 0 ${W} ${H}" preserveAspectRatio="xMidYMid meet" xmlns="http://www.w3.org/2000/svg" style="color:var(--text)">
      <defs>
        <linearGradient id="${gradId}" x1="0" x2="0" y1="0" y2="1">
          <stop offset="0%" stop-color="${color}" stop-opacity="0.25"/>
          <stop offset="100%" stop-color="${color}" stop-opacity="0"/>
        </linearGradient>
      </defs>
      ${grid}
      ${targetLine}
      <path d="${area}" fill="url(#${gradId})"/>
      <path d="${path}" fill="none" stroke="${color}" stroke-width="2.5" stroke-linejoin="round" stroke-linecap="round"/>
      ${dots}
    </svg>`;
}

// =========================================================
// Modal genérico
// =========================================================
function modal(title, html, submit) {
  $('#modalTitle').textContent = title;
  $('#modalBody').innerHTML = html;
  $('#modal').classList.remove('hidden');
  submit();
}
$('#closeModal').onclick = () => $('#modal').classList.add('hidden');
$('#modal').onclick = e => { if (e.target.id === 'modal') $('#modal').classList.add('hidden'); };

// =========================================================
// Modal de rutina (crear / editar)
// =========================================================
$('#newRoutine').onclick = () => openRoutineModal();

function openRoutineModal(existing = null, index = -1) {
  const isEdit = !!existing;
  const initialEx = isEdit
    ? existing.ex.map(e => typeof e === 'string' ? e : e.name)
    : [];

  modal(
    isEdit ? 'Editar rutina' : 'Nueva rutina',
    `<div class="form">
       <label class="muted">Nombre</label>
       <input id="rtName" class="input" placeholder="Ej. Upper A" value="${esc(existing?.name || '')}" autocomplete="off">

       <label class="muted">Ejercicios <span id="rtCount" class="muted" style="font-weight:400"></span></label>
       <div id="rtList" class="routine-builder"></div>

       <div class="rt-add">
         <input id="rtSearch" class="input" placeholder="Buscar ejercicio para añadir..." autocomplete="off">
         <div id="rtResults" class="rt-results hidden"></div>
       </div>

       <div class="actions" style="margin-top:6px">
         <button class="secondary" id="cancelRt" type="button">Cancelar</button>
         <button class="primary" id="ok" type="button">${isEdit ? 'Guardar cambios' : 'Crear rutina'}</button>
       </div>
     </div>`,
    () => {
      const state = [...initialEx];

      const renderBuilder = () => {
        const list = $('#rtList');
        if (!state.length) {
          list.innerHTML = '<div class="empty" style="padding:14px 0;font-size:13px">Aún no has añadido ejercicios.</div>';
        } else {
          list.innerHTML = state.map((name, i) => {
            const ex = findExercise(name);
            return `
              <div class="rt-item" data-idx="${i}">
                <span class="rt-num">${i + 1}</span>
                <span class="rt-name">${esc(name)}</span>
                ${ex?.muscle_group ? `<span class="tag">${esc(ex.muscle_group)}</span>` : ''}
                <div class="rt-item-actions">
                  <button class="rt-move" data-dir="up" data-idx="${i}" ${i === 0 ? 'disabled' : ''} title="Subir">▲</button>
                  <button class="rt-move" data-dir="down" data-idx="${i}" ${i === state.length - 1 ? 'disabled' : ''} title="Bajar">▼</button>
                  <button class="danger rt-remove" data-idx="${i}" title="Quitar">×</button>
                </div>
              </div>`;
          }).join('');
        }
        $('#rtCount').textContent = state.length ? `(${state.length})` : '';

        $$('#rtList .rt-move').forEach(btn => {
          btn.onclick = () => {
            const i = +btn.dataset.idx;
            const dir = btn.dataset.dir;
            const j = dir === 'up' ? i - 1 : i + 1;
            if (j < 0 || j >= state.length) return;
            [state[i], state[j]] = [state[j], state[i]];
            renderBuilder();
          };
        });
        $$('#rtList .rt-remove').forEach(btn => {
          btn.onclick = () => {
            state.splice(+btn.dataset.idx, 1);
            renderBuilder();
          };
        });
      };

      const renderResults = (query) => {
        const q = query.trim().toLowerCase();
        const results = $('#rtResults');

        if (!q) {
          results.classList.add('hidden');
          results.innerHTML = '';
          return;
        }

        const matches = db.exercises
          .filter(e => e.name.toLowerCase().includes(q))
          .slice(0, 8);

        if (!matches.length) {
          results.innerHTML = '<div class="rt-noresults">Sin resultados</div>';
          results.classList.remove('hidden');
          return;
        }

        results.innerHTML = matches.map(e => `
          <button class="rt-result" data-name="${esc(e.name)}" type="button">
            <span>${esc(e.name)}</span>
            ${e.muscle_group ? `<span class="tag">${esc(e.muscle_group)}</span>` : ''}
          </button>
        `).join('');
        results.classList.remove('hidden');

        $$('#rtResults .rt-result').forEach(btn => {
          btn.onclick = () => {
            const name = btn.dataset.name;
            if (!state.includes(name)) state.push(name);
            $('#rtSearch').value = '';
            renderResults('');
            renderBuilder();
            $('#rtSearch').focus();
          };
        });
      };

      $('#rtSearch').oninput = (e) => renderResults(e.target.value);
      $('#rtSearch').onfocus = (e) => renderResults(e.target.value);

      $('#cancelRt').onclick = () => $('#modal').classList.add('hidden');

      $('#ok').onclick = async () => {
        const name = $('#rtName').value.trim();
        if (!name) return alert('Ponle un nombre a la rutina.');
        if (!state.length) return alert('Añade al menos un ejercicio.');

        try {
          if (USE_SUPABASE) {
            if (isEdit) {
              await SB.updateRoutine(existing.id, name, state, db.exercises);
            } else {
              await SB.addRoutine(name, state, db.exercises);
            }
          } else {
            if (isEdit) {
              db.routines[index].name = name;
              db.routines[index].ex = state;
            } else {
              db.routines.push({ name, ex: state });
            }
            saveLocal();
          }
          $('#modal').classList.add('hidden');
          await refresh();
        } catch (e) { alert('Error: ' + e.message); }
      };

      renderBuilder();
      setTimeout(() => $('#rtName').focus(), 100);
    }
  );
}

// =========================================================
// Modal de ejercicio (crear / editar)
// =========================================================
function openExerciseModal(existing = null, index = -1) {
  const isEdit = !!existing;
  const muscles = ['Pecho','Espalda','Hombros','Bíceps','Tríceps','Piernas','Glúteos','Core','Cardio','Otro'];

  modal(
    isEdit ? 'Editar ejercicio' : 'Nuevo ejercicio',
    `<div class="form">
       <label class="muted">Nombre</label>
       <input id="exName" class="input" placeholder="Ej. Press banca" value="${esc(existing?.name || '')}">

       <label class="muted">Grupo muscular</label>
       <input id="exMuscle" class="input" list="muscleList" placeholder="Ej. Pecho" value="${esc(existing?.muscle_group || '')}">
       <datalist id="muscleList">${muscles.map(m => `<option value="${m}">`).join('')}</datalist>

       <label class="muted">Tipo de registro</label>
       <select id="exType" class="input">
         <option value="weight" ${existing?.type === 'weight' ? 'selected' : ''}>Peso × reps</option>
         <option value="reps"   ${existing?.type === 'reps'   ? 'selected' : ''}>Solo reps</option>
         <option value="time"   ${existing?.type === 'time'   ? 'selected' : ''}>Por tiempo (seg)</option>
         <option value="cardio" ${existing?.type === 'cardio' ? 'selected' : ''}>Cardio (min + km)</option>
       </select>

       <label class="muted">Notas (opcional)</label>
       <input id="exNotes" class="input" placeholder="Técnica, tempo, etc." value="${esc(existing?.notes || '')}">

       <button class="primary" id="ok">${isEdit ? 'Guardar cambios' : 'Crear ejercicio'}</button>
     </div>`,
    () => {
      $('#ok').onclick = async () => {
        const payload = {
          name: $('#exName').value.trim(),
          muscle_group: $('#exMuscle').value.trim(),
          type: $('#exType').value,
          notes: $('#exNotes').value.trim()
        };
        if (!payload.name) return;
        try {
          if (USE_SUPABASE) {
            if (isEdit) await SB.updateExercise(existing.id, payload);
            else await SB.addExercise(payload);
          } else {
            if (isEdit) Object.assign(db.exercises[index], payload);
            else if (!db.exercises.some(e => e.name.toLowerCase() === payload.name.toLowerCase()))
              db.exercises.push({ id: Date.now(), ...payload });
            saveLocal();
          }
          $('#modal').classList.add('hidden');
          await refresh();
        } catch (e) { alert('Error: ' + e.message); }
      };
    }
  );
}
$('#newExercise').onclick = () => openExerciseModal();

// =========================================================
// Auth UI
// =========================================================
function showAuthScreen() {
  $('#auth').classList.remove('hidden');
  $('.app').style.display = 'none';
}
function hideAuthScreen() {
  $('#auth').classList.add('hidden');
  $('.app').style.display = '';
}
function updateUserBadge() {
  const email = session?.user?.email || '';
  $('#userEmail').textContent = email;
  $('#logoutBtn').style.display = session ? 'inline-block' : 'none';
}

$('#loginForm').onsubmit = async e => {
  e.preventDefault();
  const email = $('#authEmail').value.trim();
  const password = $('#authPassword').value;
  const isSignup = $('#authMode').textContent.includes('Crear');
  $('#authMsg').textContent = '';
  try {
    if (isSignup) await SB.signUp(email, password, email.split('@')[0]);
    else await SB.signIn(email, password);
    $('#authMsg').textContent = isSignup ? 'Revisa tu correo si se requiere confirmación.' : '';
  } catch (e) {
    $('#authMsg').textContent = 'Error: ' + e.message;
  }
};
$('#toggleAuth').onclick = () => {
  const t = $('#authMode');
  t.textContent = t.textContent.includes('Crear') ? 'Iniciar sesión' : 'Crear cuenta';
  $('#authSubmit').textContent = t.textContent;
};
$('#logoutBtn').onclick = async () => { await SB.signOut(); };

// =========================================================
// Auto-guardado del borrador
// =========================================================
let draftTimer = null;

document.addEventListener('input', e => {
  if (!e.target.closest('#exerciseLog')) return;
  clearTimeout(draftTimer);
  draftTimer = setTimeout(() => saveDraft(), 800);
});

const draftObserver = new MutationObserver(() => {
  if ($('#workout')?.classList.contains('active')) {
    clearTimeout(draftTimer);
    draftTimer = setTimeout(() => saveDraft(), 800);
  }
});

// =========================================================
// Init
// =========================================================
function renderAll() {
  renderDashboard();
  renderRoutines();
  renderExercises();
  if ($('#progress').classList.contains('active')) renderProgress();
  if ($('#workout').classList.contains('active')) updateWorkoutSummary();
  updateCalcFab();
}

function hideSplash() {
  const s = $('#splash');
  if (s) {
    s.classList.add('hidden');
    setTimeout(() => s.remove(), 400);
  }
}

(async function init() {
  buildBottomNav();

  const logEl = $('#exerciseLog');
  if (logEl) draftObserver.observe(logEl, { childList: true, subtree: true });

  // Aplicar settings ANTES de mostrar nada
  if (!USE_SUPABASE) {
    settings = loadLocalSettings();
  }
  applyAllSettings();

  // Splash: al menos 500ms
  const splashStart = Date.now();

  const finishInit = () => {
    const elapsed = Date.now() - splashStart;
    const wait = Math.max(0, 500 - elapsed);
    setTimeout(hideSplash, wait);
  };

  if (!USE_SUPABASE) {
    db = loadLocal();
    hideAuthScreen();
    updateUserBadge();
    renderAll();
    nav('dashboard');
    finishInit();
    return;
  }

  SB.onAuthChange(async (s) => {
    session = s;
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

  session = await SB.getSession();
  if (session) {
    hideAuthScreen();
    await refresh();
    applyAllSettings();
    nav('dashboard');
    finishInit();
  } else {
    showAuthScreen();
    finishInit();
  }
})();
