// =========================================================
// js/features/body/recap.js
// Al terminar un entreno: la silueta de frente y de espalda con los
// músculos de ese entreno encendiéndose uno tras otro, y un resumen corto.
// =========================================================
import { esc, startOfWeek } from '../../core/utils.js';
import { LEGACY_GROUP_TO_ZONES, ZONE_TO_PIECES, zoneLabel } from './muscle-map.js';
import { workSets } from '../../core/set-kind.js';
import { state } from '../../core/state.js';
import { renderSilhouette } from './silhouette.js';
import { setsByZoneForBlocks, normalizeHeat, heatSummaryHtml } from './heatmap.js';

const reduceMotion = () => {
  try { return window.matchMedia('(prefers-reduced-motion: reduce)').matches; } catch { return false; }
};

function lightOrder(handles) {
  // Un solo orden para las dos vistas: de más a menos trabajado
  const lit = handles.flatMap(h => Object.values(h.pieceMap).filter(el => el.classList.contains('is-heat')));
  const zones = [...new Set(
    lit.sort((a, b) => (+b.style.getPropertyValue('--heat') || 0) - (+a.style.getPropertyValue('--heat') || 0))
       .map(el => el.dataset.zone)
  )];
  lit.forEach(el => el.style.setProperty('--i', String(zones.indexOf(el.dataset.zone))));
  return zones.length;
}

// ---------------------------------------------------------
// Estado de cada músculo en la semana (series efectivas). Cambiá los
// números acá: menos de LOW = poco, de LOW a HIGH = bien, más de HIGH = mucho.
// ---------------------------------------------------------
export const WEEK_SET_RANGE = { low: 10, high: 20 };
const STATUS = {
  under: { cls: 'st-under', label: 'Poco' },
  ok:    { cls: 'st-ok',    label: 'Bien' },
  over:  { cls: 'st-over',  label: 'Mucho' }
};
function statusFor(sets) {
  if (!(sets > 0)) return null;
  if (sets < WEEK_SET_RANGE.low) return 'under';
  if (sets > WEEK_SET_RANGE.high) return 'over';
  return 'ok';
}
// Series de una zona; el pecho suma sus tres partes
function zoneSets(totals, z) {
  return (totals[z] || 0) + (z === 'chest' ? (totals.chest_upper || 0) + (totals.chest_mid || 0) + (totals.chest_lower || 0) : 0);
}
function fmtN(v) { return String(Math.round(v * 2) / 2).replace('.', ','); }

function paintStatus(handle, totals) {
  const byPiece = {};
  Object.keys(totals).forEach(z => {
    const zone = z.startsWith('chest_') ? 'chest' : z;
    const v = zoneSets(totals, zone);
    (ZONE_TO_PIECES[zone] || []).forEach(pid => {
      if (!byPiece[pid] || v > byPiece[pid].v) byPiece[pid] = { v, zone };
    });
  });
  Object.entries(byPiece).forEach(([pid, { v }]) => {
    const el = handle.pieceMap[pid];
    const st = statusFor(v);
    if (el && st) el.classList.add('st-piece', STATUS[st].cls);
  });
}

function statusLegendHtml() {
  const { low, high } = WEEK_SET_RANGE;
  return `<div class="week-legend" aria-label="Colores">
      <span><i class="st-under"></i>Poco <small>menos de ${low}</small></span>
      <span><i class="st-ok"></i>Bien <small>${low} a ${high}</small></span>
      <span><i class="st-over"></i>Mucho <small>más de ${high}</small></span>
    </div>
    <p class="week-tap muted">Tocá un músculo para ver sus series.</p>`;
}

export function showWorkoutRecap({ name = 'Entrenamiento', blocks = [], durationMinutes = null, eyebrow = 'Entreno terminado', extraHtml = '', meta = '', status = false } = {}) {
  const totals = setsByZoneForBlocks(blocks, state.db.exerciseAnatomy, state.db.exercises);
  if (!Object.keys(totals).length) return;   // nada que pintar (p. ej. solo cardio sin músculos)
  const heat = normalizeHeat(totals);
  const sets = blocks.reduce((a, b) => a + workSets(b).length, 0);
  const mins = durationMinutes ? Math.round(durationMinutes) : null;

  document.querySelector('.sil-recap')?.remove();
  const box = document.createElement('div');
  box.className = 'sil-recap';
  box.setAttribute('role', 'dialog');
  box.setAttribute('aria-label', eyebrow);
  box.innerHTML = `
    <div class="sil-recap-box">
      <p class="sil-recap-eyebrow">${esc(eyebrow)}</p>
      <h2>${esc(name)}</h2>
      <p class="muted sil-recap-meta">${meta ? esc(meta) : `${blocks.length} ${blocks.length === 1 ? 'ejercicio' : 'ejercicios'} · ${sets} ${sets === 1 ? 'serie' : 'series'}${mins ? ` · ${mins} min` : ''}`}</p>
      <div class="sil-recap-bodies">
        <div class="sil-container" data-recap="front"></div>
        <div class="sil-container" data-recap="back"></div>
      </div>
      ${status ? statusLegendHtml() : ''}
      ${heatSummaryHtml(totals)}
      ${extraHtml}
      <button type="button" class="primary sil-recap-done">Listo</button>
    </div>`;
  document.body.appendChild(box);

  const onZoneTap = status ? (zone) => {
    const z = zone.startsWith('chest_') ? 'chest' : zone;
    const v = zoneSets(totals, z);
    const st = statusFor(v);
    const tap = box.querySelector('.week-tap');
    if (!tap) return;
    tap.classList.remove('muted');
    tap.innerHTML = `<b>${esc(zoneLabel(z))}</b>: ${v > 0 ? `${fmtN(v)} ${v === 1 ? 'serie' : 'series'}` : 'sin series'} esta semana${st ? ` · <span class="${STATUS[st].cls}">${STATUS[st].label}</span>` : ''}`;
  } : null;
  const handles = ['front', 'back'].map(view =>
    renderSilhouette(box.querySelector(`[data-recap="${view}"]`), status
      ? { view, mode: 'heat', heat: {}, showToggle: false, onZoneTap }
      : { view, mode: 'heat', heat, showToggle: false })
  );
  if (status) handles.forEach(h => paintStatus(h, totals));
  else if (!reduceMotion()) {
    lightOrder(handles);
    handles.forEach(h => h.svg.classList.add('sil-lighting', 'sil-lighting-slow'));
  }

  const close = () => {
    box.classList.add('closing');
    setTimeout(() => box.remove(), reduceMotion() ? 0 : 180);
  };
  box.querySelector('.sil-recap-done').onclick = close;
  box.onclick = e => { if (e.target === box) close(); };
  requestAnimationFrame(() => box.classList.add('open'));
}

// ---------------------------------------------------------
// Resumen de la semana: qué músculos trabajaste (en la silueta, con
// series) y qué grupos te saltaste. Los domingos se abre solo una vez;
// cualquier día se abre desde Progreso.
// ---------------------------------------------------------
const WEEK_GROUPS = ['Pecho', 'Espalda', 'Hombros', 'Bíceps', 'Tríceps', 'Piernas', 'Glúteos', 'Core'];

export function weekBlocks(now = new Date()) {
  const from = startOfWeek(now).getTime();
  const ws = (state.db.workouts || []).filter(w => new Date(w.date).getTime() >= from);
  return { workouts: ws, blocks: ws.flatMap(w => w.ex || []) };
}

export function showWeekRecap() {
  const { workouts, blocks } = weekBlocks();
  const totals = blocks.length ? setsByZoneForBlocks(blocks, state.db.exerciseAnatomy, state.db.exercises) : {};
  const hit = z => (totals[z] || 0) + (z === 'chest' ? (totals.chest_upper || 0) + (totals.chest_mid || 0) + (totals.chest_lower || 0) : 0);
  const skipped = WEEK_GROUPS.filter(g => !(LEGACY_GROUP_TO_ZONES[g] || []).some(z => hit(z) >= 1));
  const sets = blocks.reduce((a, b) => a + workSets(b).length, 0);
  const skippedHtml = skipped.length
    ? `<p class="week-skip"><span>Te saltaste</span><b>${skipped.map(esc).join(' · ')}</b></p>`
    : '<p class="week-skip"><b>Trabajaste todos los grupos esta semana.</b></p>';
  if (!Object.keys(totals).length) {
    document.querySelector('.sil-recap')?.remove();
    const box = document.createElement('div');
    box.className = 'sil-recap';
    box.setAttribute('role', 'dialog');
    box.innerHTML = `<div class="sil-recap-box">
      <p class="sil-recap-eyebrow">Tu semana</p>
      <h2>Todavía no entrenaste esta semana</h2>
      <p class="muted sil-recap-meta">Cuando entrenes, tus músculos se van a encender acá.</p>
      <button type="button" class="primary sil-recap-done">Listo</button></div>`;
    document.body.appendChild(box);
    const close = () => box.remove();
    box.querySelector('.sil-recap-done').onclick = close;
    box.onclick = e => { if (e.target === box) close(); };
    requestAnimationFrame(() => box.classList.add('open'));
    return;
  }
  showWorkoutRecap({
    name: 'Resumen de la semana',
    eyebrow: 'Tu semana',
    blocks,
    meta: `${workouts.length} ${workouts.length === 1 ? 'entreno' : 'entrenos'} · ${sets} ${sets === 1 ? 'serie' : 'series'}`,
    extraHtml: skippedHtml,
    status: true
  });
}

// Domingo: se abre solo, una vez por semana, si entrenaste algo
export function maybeShowSundayRecap(now = new Date()) {
  if (now.getDay() !== 0) return;
  // Si el tutorial está por salir (o abierto), el resumen espera al próximo inicio
  try { if (localStorage.getItem('gymtrack_tourDone') !== '1' || document.body.classList.contains('tour-on')) return; } catch {}
  const key = startOfWeek(now).toISOString().slice(0, 10);
  try { if (localStorage.getItem('gymtrack_weekRecap') === key) return; } catch { return; }
  if (!weekBlocks(now).blocks.length) return;
  try { localStorage.setItem('gymtrack_weekRecap', key); } catch { /* sin guardar */ }
  setTimeout(() => { if (!document.querySelector('.sil-recap, #modal:not(.hidden)')) showWeekRecap(); }, 2600);
}
