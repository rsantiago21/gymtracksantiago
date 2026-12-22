// =========================================================
// js/features/body/hero.js
// La silueta como pieza central de Inicio: grande arriba, gira entre
// frente y espalda (botón o deslizando el dedo), los músculos se encienden
// con una animación corta y al tocar uno se abre su ficha: series de la
// semana, puntaje de fuerza, último día que se entrenó y sus ejercicios.
// Los colores salen de --accent y --heat-color, así que respeta lo que
// cada quien elige en Ajustes.
// =========================================================
import { esc, kgToDisplay, unitLabel, lastNDays, inRange, daysBetween } from '../../core/utils.js';
import { workSets } from '../../core/set-kind.js';
import { state } from '../../core/state.js';
import { renderSilhouette, silhouetteBody } from './silhouette.js';
import {
  setsByZone, normalizeHeat, heatSummaryHtml, exerciseShares, indexAnatomy
} from './heatmap.js';
import { zoneLabel } from './muscle-map.js';
import { muscleDetail } from './muscle-names.js';
import {
  computeStrengthScores, strengthHeat, strengthGroupForZone, STRENGTH_GROUPS, STRENGTH_DAYS
} from './strength-score.js';
import { displayName } from '../workout/exercise-guide.js';
import { computeRecovery, recoveryLevels, readyText, recoveryColor, RECOVERY_HOURS } from './recovery.js';
import { nav } from '../../core/nav.js';

const MODE_KEY = 'gymtrack_sil_mode';
const DETAIL_DAYS = 90;        // de cuánto atrás salen "último día" y los ejercicios
const MIN_SHARE = 0.1;         // menos de esto es solo ayuda (no cuenta como "lo entrenaste")

// Músculos que se muestran juntos en la ficha (igual que en la lista).
const DETAIL_GROUPS = {
  chest:   { label: 'Pecho',   zones: ['chest', 'chest_upper', 'chest_mid', 'chest_lower'] },
  biceps:  { label: 'Bíceps',  zones: ['biceps_long', 'biceps_short'] },
  triceps: { label: 'Tríceps', zones: ['triceps_long', 'triceps_lateral'] }
};
const ZONE_TO_DETAIL = {};
Object.entries(DETAIL_GROUPS).forEach(([k, g]) => g.zones.forEach(z => { ZONE_TO_DETAIL[z] = k; }));

function detailKey(zone) { return ZONE_TO_DETAIL[zone] || zone; }
function detailZones(key) { return DETAIL_GROUPS[key]?.zones || [key]; }
function detailLabel(key) { return DETAIL_GROUPS[key]?.label || zoneLabel(key); }

// Recuperación de un músculo o grupo: la de su parte menos recuperada
function recoveryFor(rec, key) {
  return detailZones(key).map(z => rec?.[z]).filter(Boolean)
    .reduce((a, r) => (!a || r.pct < a.pct ? r : a), null);
}

const reduceMotion = () => {
  try { return window.matchMedia('(prefers-reduced-motion: reduce)').matches; } catch { return false; }
};

// ---------------------------------------------------------
// Estado de la vista (se mantiene entre renders de Inicio)
// ---------------------------------------------------------
const ui = {
  view: 'front',
  mode: (() => {
    try {
      const m = localStorage.getItem(MODE_KEY);
      return m === 'strength' || m === 'recovery' ? m : 'sets';
    } catch { return 'sets'; }
  })(),
  selected: null,       // clave de la ficha abierta (zona o grupo)
  lastSig: '',          // para encender la silueta solo cuando algo cambia
  handle: null,
  flipping: false
};

// Datos calculados una vez por render
let data = null;

// ---------------------------------------------------------
// Escenario fijo (teléfono): la misma silueta, del mismo tamaño y en el
// mismo lugar, en todas las secciones (js/core/body-stage.js). Cada
// sección le pone su "lente": qué se pinta y qué pasa al tocar un músculo.
// Inicio usa lo de siempre (series o fuerza y la ficha del músculo).
// ---------------------------------------------------------
const lenses = {};            // página → { key, label, opts }
let stageMode = false;
let stagePage = 'dashboard';

export function setStageMode(on) { stageMode = !!on; }

export function setPageLens(page, lens) {
  const prev = lenses[page];
  lenses[page] = lens || null;
  if (!stageMode || page !== stagePage) return;
  if (prev && lens && prev.key && prev.key === lens.key) return;
  redrawStage(false);
}

export function setStagePage(page) {
  const changed = page !== stagePage;
  stagePage = page;
  if (stageMode && changed) redrawStage(true);
}

function activeLens() {
  return stageMode && stagePage !== 'dashboard' ? (lenses[stagePage] || null) : null;
}

function redrawStage(animate) {
  if (!document.getElementById('dashboardSilhouette') || !state.db?.workouts) return;
  if (!data) data = computeData();
  draw({ animate });
}

function setLensText(text) {
  const el = document.getElementById('stageLens');
  if (el) el.textContent = text || '';
}

// Puntaje de fuerza como mapa de calor (para Progreso).
export function strengthHeatNow() {
  return strengthHeat(computeData().strength);
}

function computeData() {
  const workouts = state.db.workouts || [];
  const anatomy = state.db.exerciseAnatomy;
  const exercises = state.db.exercises;
  const totals = setsByZone(workouts, anatomy, exercises, { days: 7 });
  const strength = computeStrengthScores({
    workouts, anatomy, exercises,
    bodyweightLogs: state.db.bodyweight,
    sex: state.db.userProfile?.sex || null
  });
  const recovery = computeRecovery(workouts, anatomy, exercises);
  return { totals, strength, recovery, perZone: null };
}

// Por músculo: último día, y ejercicios con sus series (se calcula al
// abrir la primera ficha, no en cada render).
function perZoneIndex() {
  if (data.perZone) return data.perZone;
  const { desde, hasta } = lastNDays(DETAIL_DAYS);
  const { desde: weekFrom } = lastNDays(7);
  const anatomyByEx = indexAnatomy(state.db.exerciseAnatomy);
  const exById = {};
  (state.db.exercises || []).forEach(e => { exById[e.id] = e; });
  const sharesCache = {};
  const out = {};   // zona → { last: Date, ex: { exId: { name, ex, last, week, share } } }

  (state.db.workouts || []).forEach(w => {
    if (!inRange(w.date, desde, hasta)) return;
    const date = new Date(w.date);
    const inWeek = date >= weekFrom;
    (w.ex || []).forEach(block => {
      const exId = block.exercise_id;
      if (exId == null) return;
      const sets = workSets(block).length;
      if (!sets) return;
      if (!(exId in sharesCache)) {
        const ex = exById[exId] || (block.name ? { id: exId, name: block.name, muscle_group: block.muscle_group } : null);
        sharesCache[exId] = { shares: exerciseShares(exId, ex, anatomyByEx), ex };
      }
      const { shares, ex } = sharesCache[exId];
      if (!shares) return;
      Object.entries(shares).forEach(([zone, f]) => {
        const z = (out[zone] ||= { last: null, ex: {} });
        if (f >= MIN_SHARE && (!z.last || date > z.last)) z.last = date;
        const e = (z.ex[exId] ||= { name: block.name, ex, last: null, week: 0, share: f });
        e.share = Math.max(e.share, f);
        if (!e.last || date > e.last) e.last = date;
        if (inWeek) e.week += sets;
      });
    });
  });
  data.perZone = out;
  return out;
}

// ---------------------------------------------------------
// Textos
// ---------------------------------------------------------
function fmtSets(v) {
  if (!(v > 0)) return '0';
  const r = Math.max(0.5, Math.round(v * 2) / 2);
  return String(r).replace('.', ',');
}

function agoText(date) {
  if (!date) return '—';
  const d = daysBetween(date, new Date());
  if (d <= 0) return 'hoy';
  if (d === 1) return 'ayer';
  return `hace ${d} días`;
}

function fmtKg(kg) {
  return `${String(kgToDisplay(kg)).replace('.', ',')} ${unitLabel()}`;
}

function exName(e) {
  try { return e.ex ? displayName(e.ex) : e.name; } catch { return e.name; }
}

// ---------------------------------------------------------
// Ficha de un músculo
// ---------------------------------------------------------
function detailHtml(key) {
  const zones = detailZones(key);
  const label = detailLabel(key);
  const sub = !DETAIL_GROUPS[key] ? muscleDetail(key) : '';
  const weekSets = zones.reduce((a, z) => a + (data.totals[z] || 0), 0);
  const allSets = Object.values(data.totals).reduce((a, x) => a + (x > 0 ? x : 0), 0);
  const pct = allSets > 0 ? Math.round((weekSets / allSets) * 100) : 0;

  // Fuerza: el grupo de la primera zona que tenga uno
  const gid = zones.map(strengthGroupForZone).find(Boolean);
  const s = gid ? data.strength.groups[gid] : null;
  const strengthVal = s ? `${s.score}` : '—';
  const strengthSub = s
    ? (data.strength.relative ? 'vs. tu grupo más fuerte' : (s.label || ''))
    : 'sin datos';

  // Último día y ejercicios
  const idx = perZoneIndex();
  let last = null;
  const exMap = {};
  zones.forEach(z => {
    const info = idx[z];
    if (!info) return;
    if (info.last && (!last || info.last > last)) last = info.last;
    Object.entries(info.ex).forEach(([id, e]) => {
      const cur = exMap[id];
      if (!cur) exMap[id] = { ...e };
      else {
        cur.share += e.share;
        if (e.last > cur.last) cur.last = e.last;
        cur.week = Math.max(cur.week, e.week);
      }
    });
  });
  const exList = Object.values(exMap)
    .filter(e => e.share >= MIN_SHARE)
    .sort((a, b) => (b.week - a.week) || (b.last - a.last))
    .slice(0, 5);

  // Pecho: alto, medio y bajo, con una barrita cada uno
  let parts = '';
  if (key === 'chest') {
    const rows = [['chest_upper', 'Alto'], ['chest_mid', 'Medio'], ['chest_lower', 'Bajo']]
      .map(([z, l]) => [l, Math.max(0, data.totals[z] || 0)]);
    const top = Math.max(...rows.map(r => r[1]), 0);
    parts = `<p class="scp-cap">Por partes · series en 7 días</p><div class="sil-chest-parts" role="list" aria-label="Pecho por partes, últimos 7 días">${rows.map(([l, v]) => `
        <div class="scp-row" role="listitem">
          <span class="scp-label">${l}</span>
          <span class="scp-bar"><i style="width:${top > 0 ? Math.round((v / top) * 100) : 0}%"></i></span>
          <b class="scp-val">${fmtSets(v)}</b>
        </div>`).join('')}</div>`;
  }

  const exHtml = exList.length
    ? `<ul class="sil-detail-ex">${exList.map(e => `
        <li>
          <span>${esc(exName(e))}</span>
          <small>${e.week ? `${e.week} ${e.week === 1 ? 'serie' : 'series'} esta semana` : agoText(e.last)}</small>
        </li>`).join('')}</ul>`
    : `<p class="muted sil-detail-empty">No lo has entrenado en los últimos ${DETAIL_DAYS} días.</p>`;

  const best = s?.best ? `<p class="muted sil-detail-best">Tu mejor: ${esc(s.best.name)}, ${fmtKg(s.best.e1rm)} máx. estimado</p>` : '';

  return `
    <div class="sil-detail-head">
      <div>
        <h3>${esc(label)}${sub ? `<small>${esc(sub)}</small>` : ''}</h3>
      </div>
      <button type="button" class="sil-detail-close" aria-label="Cerrar" data-detail-close>×</button>
    </div>
    <div class="sil-detail-stats">
      <div><span>Series · 7 días</span><b>${fmtSets(weekSets)}</b><small>${weekSets > 0 ? `${pct}% de tu semana` : 'nada esta semana'}</small></div>
      <div><span>Fuerza</span><b>${strengthVal}</b><small>${esc(strengthSub)}</small></div>
      <div><span>Último día</span><b class="sil-detail-ago">${agoText(last)}</b><small>${last ? last.toLocaleDateString('es-CR', { weekday: 'short', day: 'numeric', month: 'short' }) : `en ${DETAIL_DAYS} días`}</small></div>
    </div>
    ${recoveryLineHtml(key)}
    ${parts}
    ${best}
    <h4>Ejercicios</h4>
    ${exHtml}
    <button type="button" class="textbtn sil-detail-more" data-detail-more>Ver su progreso →</button>`;
}

function recoveryLineHtml(key) {
  const r = recoveryFor(data.recovery, key);
  if (!r) return ui.mode === 'recovery'
    ? `<p class="sil-detail-rec"><i style="background:${recoveryColor(1)}"></i>Listo · no lo entrenaste en los últimos 7 días</p>`
    : '';
  const pct = Math.round(r.pct * 100);
  return `<p class="sil-detail-rec"><i style="background:${recoveryColor(r.pct)}"></i>${esc(readyText(r))} · ${pct}% recuperado</p>`;
}

// ---------------------------------------------------------
// Selección: resalta el músculo en la silueta y abre la ficha
// ---------------------------------------------------------
function paintSelection() {
  const h = ui.handle;
  if (!h) return;
  const zones = ui.selected ? new Set(detailZones(ui.selected)) : null;
  h.svg.classList.toggle('has-selection', !!zones);
  Object.values(h.pieceMap).forEach(el => {
    const on = !!zones && (zones.has(el.dataset.zone) || zones.has(el.dataset.subzone));
    el.classList.toggle('is-selected', on);
  });
}

function openDetail(zone, { reveal = true } = {}) {
  const key = detailKey(zone);
  const box = document.getElementById('silHeroDetail');
  if (!box) return;
  // Tocar el mismo músculo otra vez cierra la ficha
  if (ui.selected === key && box.classList.contains('open')) return closeDetail();
  ui.selected = key;
  box.innerHTML = detailHtml(key);
  box.classList.add('open');
  box.querySelector('[data-detail-close]').onclick = closeDetail;
  box.querySelector('[data-detail-more]').onclick = () => {
    import('./zone-modal.js').then(({ openZoneModal }) => {
      openZoneModal(detailZones(key)[0] === 'chest' ? 'chest' : detailZones(key)[0], detailLabel(key), { mode: 'ejercicios' });
    });
  };
  paintSelection();
  // Teléfono con la silueta fija: la ficha está en el panel de abajo
  if (stageMode) {
    if (reveal) document.dispatchEvent(new CustomEvent('gymtrack:reveal', { detail: { el: box } }));
    return;
  }
  // Que la ficha quede a la vista sin saltos bruscos
  if (!reduceMotion()) {
    const r = box.getBoundingClientRect();
    if (r.bottom > window.innerHeight) box.scrollIntoView({ behavior: 'smooth', block: 'nearest' });
  }
}

function closeDetail() {
  ui.selected = null;
  const box = document.getElementById('silHeroDetail');
  if (box) { box.classList.remove('open'); box.innerHTML = hintHtml(); }
  paintSelection();
}

function hintHtml() {
  return `<p class="muted sil-hint">Tocá un músculo para ver sus series, tu fuerza y tus ejercicios.</p>`;
}

// ---------------------------------------------------------
// Animación: los músculos se encienden de más a menos trabajado
// ---------------------------------------------------------
function lightUp(handle) {
  if (!handle || reduceMotion()) return;
  // En recuperación se encienden primero los menos recuperados
  const val = el => el.classList.contains('is-rec')
    ? 1 - (+el.style.getPropertyValue('--rec') || 0)
    : (+el.style.getPropertyValue('--heat') || 0);
  const lit = Object.values(handle.pieceMap)
    .filter(el => el.classList.contains('is-heat') || el.classList.contains('is-rec'))
    .sort((a, b) => val(b) - val(a));
  // Las piezas de un mismo músculo se encienden juntas
  const order = {};
  let n = 0;
  lit.forEach(el => {
    const k = detailKey(el.dataset.zone);
    if (!(k in order)) order[k] = n++;
    el.style.setProperty('--i', String(order[k]));
  });
  handle.svg.classList.remove('sil-lighting');
  void handle.svg.getBoundingClientRect();   // reinicia la animación
  handle.svg.classList.add('sil-lighting');
  const total = 700 + n * 55;
  clearTimeout(lightUp._t);
  lightUp._t = setTimeout(() => handle.svg.classList.remove('sil-lighting'), total);
}

// ---------------------------------------------------------
// Giro frente/espalda
// ---------------------------------------------------------
// Cuánto calor de un mapa cae en un lado (frente o espalda) de la silueta dibujada
function heatOnView(heat, view) {
  const svg = ui.handle?.svg;
  if (!svg || !heat) return 0;
  const keys = Object.keys(heat).filter(k => heat[k] > 0);
  let sum = 0;
  svg.querySelectorAll(`[data-view="${view}"] .sil-piece[data-zone]`).forEach(el => {
    const z = el.dataset.zone;
    keys.forEach(k => { if (k === z || k.startsWith(z + '_')) sum += heat[k]; });
  });
  return sum;
}

function flipTo(next) {
  if (ui.flipping || next === ui.view) return;
  const stage = document.getElementById('silHeroStage');
  if (!stage || reduceMotion()) {
    ui.view = next;
    return draw({ animate: true });
  }
  ui.flipping = true;
  stage.classList.add('flip-out');
  setTimeout(() => {
    ui.view = next;
    draw({ animate: true });
    stage.classList.remove('flip-out');
    stage.classList.add('flip-in');
    // fuerza el estado inicial antes de animar de vuelta
    void stage.getBoundingClientRect();
    stage.classList.remove('flip-in');
    setTimeout(() => { ui.flipping = false; }, 200);
  }, 170);
}

function bindSwipe(stage) {
  if (stage._swipeBound) return;
  stage._swipeBound = true;
  let x0 = null, y0 = null;
  stage.addEventListener('touchstart', e => {
    const t = e.touches[0];
    x0 = t.clientX; y0 = t.clientY;
  }, { passive: true });
  stage.addEventListener('touchend', e => {
    if (x0 == null) return;
    const t = e.changedTouches[0];
    const dx = t.clientX - x0, dy = t.clientY - y0;
    x0 = y0 = null;
    if (Math.abs(dx) > 50 && Math.abs(dx) > Math.abs(dy) * 1.5) {
      flipTo(ui.view === 'front' ? 'back' : 'front');
    }
  }, { passive: true });
}

function paintViewTabs() {
  document.querySelectorAll('#silHeroViews [data-view]').forEach(b => {
    b.classList.toggle('active', b.dataset.view === ui.view);
    b.onclick = () => flipTo(b.dataset.view);
  });
}

// ---------------------------------------------------------
// Encabezado y lista según el modo
// ---------------------------------------------------------
function paintModeToggle() {
  const box = document.getElementById('dashboardSilMode');
  if (!box) return;
  box.querySelectorAll('[data-sil-mode]').forEach(btn => {
    btn.classList.toggle('active', btn.dataset.silMode === ui.mode);
    btn.onclick = () => {
      if (ui.mode === btn.dataset.silMode) return;
      ui.mode = btn.dataset.silMode;
      try { localStorage.setItem(MODE_KEY, ui.mode); } catch { /* sin almacenamiento */ }
      renderSilHero();
    };
  });
}

function paintSide() {
  const sub = document.getElementById('dashboardSilSub');
  const total = document.getElementById('dashboardStrengthTotal');
  const list = document.getElementById('dashboardSilMuscles');
  const res = data.strength;

  if (ui.mode === 'recovery') {
    if (sub) sub.textContent = 'Qué músculos ya descansaron y cuáles no';
    if (total) {
      total.classList.remove('hidden');
      total.innerHTML = `<div class="rec-legend" aria-hidden="true"><span class="rec-scale"></span><div><small>Recién entrenado</small><small>Listo</small></div></div>
        <p class="muted">Los músculos grandes tardan unos ${RECOVERY_HOURS.big / 24} días y los demás unos ${RECOVERY_HOURS.small / 24}. Si los trabajaste poco, se recuperan antes. Los que no entrenaste en 7 días quedan en gris.</p>`;
    }
    if (list) list.innerHTML = recoveryListHtml();
  } else if (ui.mode === 'sets') {
    if (sub) sub.textContent = 'Lo que trabajaste en los últimos 7 días';
    total?.classList.add('hidden');
    if (list) list.innerHTML = heatSummaryHtml(data.totals, { emptyText: 'Todavía no hay series en los últimos 7 días. Cuando entrenés, tus músculos se van a encender acá.' });
  } else {
    const has = Object.keys(res.groups).length > 0;
    if (sub) sub.textContent = `Puntaje de fuerza · últimos ${STRENGTH_DAYS} días`;
    if (total) {
      total.classList.toggle('hidden', !has);
      total.innerHTML = !has ? '' : res.relative
        ? `<p class="muted">Registrá tu peso corporal en Progreso para ver tu nivel. Por ahora se comparan tus músculos entre sí.</p>`
        : `<div class="strength-overall"><b>${res.overall}</b><span>${esc(res.overallLabel)}</span></div>
           <p class="muted">Puntaje general de ${Object.keys(res.groups).length} de ${STRENGTH_GROUPS.length} grupos · 60 = intermedio. Aproximado: tu máximo estimado comparado con tu peso (${fmtKg(res.bodyweight)}).</p>`;
    }
    if (list) {
      if (!has) {
        list.innerHTML = '<p class="muted sil-empty">Todavía no hay ejercicios con peso en los últimos 90 días para calcular el puntaje.</p>';
      } else {
        const rows = STRENGTH_GROUPS
          .map(g => ({ g, s: res.groups[g.id] }))
          .sort((a, b) => (b.s?.score ?? -1) - (a.s?.score ?? -1));
        list.innerHTML = `<ul class="strength-list">${rows.map(({ g, s }) => `
          <li data-zone="${g.zones[0]}" class="${s ? '' : 'is-empty'}">
            <span class="strength-name">${esc(g.label)}${s?.label ? `<small>${esc(s.label)}</small>` : ''}</span>
            <span class="strength-track"><i style="width:${s ? Math.max(3, s.score) : 0}%"></i></span>
            <b>${s ? s.score : '—'}</b>
          </li>`).join('')}</ul>`;
      }
    }
  }
  // Tocar una fila de la lista abre la misma ficha (y gira si el músculo es de la espalda)
  list?.querySelectorAll('li[data-zone]').forEach(li => {
    li.onclick = () => {
      const zone = li.dataset.zone;
      openDetail(zone);
      const onView = ui.handle?.svg.querySelector(`[data-view="${ui.view}"] .sil-piece.is-selected`);
      if (ui.selected && !onView) flipTo(ui.view === 'front' ? 'back' : 'front');
    };
  });
}

// Músculos entrenados en los últimos 7 días, del menos al más recuperado
function recoveryListHtml() {
  const seen = {};
  Object.keys(data.recovery).forEach(z => {
    const key = detailKey(z);
    if (!seen[key]) seen[key] = recoveryFor(data.recovery, key);
  });
  const rows = Object.entries(seen).sort((a, b) => a[1].pct - b[1].pct || a[1].left - b[1].left);
  if (!rows.length) return '<p class="muted sil-empty">No entrenaste en los últimos 7 días, así que todo está listo.</p>';
  const ready = rows.filter(([, r]) => r.left <= 0).length;
  return `${ready && ready < rows.length ? `<p class="muted rec-ready-count">${ready} de ${rows.length} ya están listos.</p>` : ''}
    <ul class="strength-list rec-list">${rows.map(([key, r]) => `
    <li data-zone="${detailZones(key)[0]}" style="--rec-color:${recoveryColor(r.pct)}">
      <span class="strength-name">${esc(detailLabel(key))}<small>${esc(readyText(r))}</small></span>
      <span class="strength-track"><i style="width:${Math.max(3, Math.round(r.pct * 100))}%"></i></span>
      <b>${Math.round(r.pct * 100)}%</b>
    </li>`).join('')}</ul>`;
}

// ---------------------------------------------------------
// Dibujo de la silueta
// ---------------------------------------------------------
function draw({ animate = false } = {}) {
  const container = document.getElementById('dashboardSilhouette');
  if (!container) return;
  const lens = activeLens();
  if (lens) {
    ui.handle = renderSilhouette(container, {
      ...lens.opts,
      view: ui.view,
      showToggle: false,
      onViewChange: (v) => flipTo(v)
    });
    setLensText(lens.label);
    paintViewTabs();
    if (animate) lightUp(ui.handle);
    // Entrenando: si los músculos del ejercicio están solo del otro lado, gira solo
    if (lens.autoFace && lens.key !== ui.facedKey) {
      ui.facedKey = lens.key;
      const other = ui.view === 'front' ? 'back' : 'front';
      if (heatOnView(lens.opts.heat, ui.view) === 0 && heatOnView(lens.opts.heat, other) > 0) {
        setTimeout(() => flipTo(other), 60);
      }
    }
    return;
  }
  setLensText(ui.mode === 'strength' ? `Fuerza · últimos ${STRENGTH_DAYS} días`
    : ui.mode === 'recovery' ? 'Recuperación · hoy' : 'Series · últimos 7 días');
  const isRec = ui.mode === 'recovery';
  const heat = ui.mode === 'strength' ? strengthHeat(data.strength) : isRec ? {} : normalizeHeat(data.totals);
  ui.handle = renderSilhouette(container, {
    view: ui.view,
    mode: isRec ? 'recovery' : 'heat',
    heat,
    recovery: isRec ? recoveryLevels(data.recovery) : {},
    showToggle: false,
    onZoneTap: (zone, _label, sub) => {
      if (stageMode && stagePage !== 'dashboard') nav('dashboard');
      openDetail(sub || zone);
    },
    onViewChange: (v) => flipTo(v)
  });
  paintSelection();
  paintViewTabs();
  if (animate) lightUp(ui.handle);
}

// ---------------------------------------------------------
// API
// ---------------------------------------------------------
export function renderSilHero() {
  if (!document.getElementById('dashboardSilhouette')) return;
  data = computeData();

  // Firma de lo que se ve: si cambió, se vuelve a encender
  const sig = [
    ui.mode, silhouetteBody(), (state.db.workouts || []).length,
    state.db.workouts?.[0]?.id ?? '', Object.values(data.totals).reduce((a, b) => a + b, 0).toFixed(2)
  ].join('|');
  const changed = sig !== ui.lastSig;
  ui.lastSig = sig;

  paintModeToggle();
  paintSide();
  draw({ animate: changed });
  bindSwipe(document.getElementById('silHeroStage'));

  // La ficha abierta se actualiza con los datos nuevos
  const box = document.getElementById('silHeroDetail');
  if (box) {
    if (ui.selected) {
      const key = ui.selected;
      ui.selected = null;
      box.classList.remove('open');
      openDetail(key, { reveal: false });
    } else {
      box.innerHTML = hintHtml();
    }
  }
}
