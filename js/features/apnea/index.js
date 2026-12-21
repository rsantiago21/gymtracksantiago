// =========================================================
// js/features/apnea/index.js
// Apnea: tarjeta en Entrenar, pantalla con tablas CO2/O2 guiadas,
// prueba de récord, y la sección "Apnea" de Progreso.
// =========================================================
import { icon } from '../../core/icons.js';
import { esc, fmtDate } from '../../core/utils.js';
import { state } from '../../core/state.js';
import { drawLineChart } from '../../charts/line.js';
import {
  DEFAULT_PREFS, buildTable, tablePhases, tableTotal, fmtTime, parseTime
} from './tables.js';
import {
  getApnea, addRecord, addSession, deleteItem, savePrefs, currentRecord, bestRecord
} from './data.js';
import { startSessionAudio, stopSessionAudio, speak } from './audio.js';

const TYPE_LABEL = { co2: 'Tabla CO2', o2: 'Tabla O2', record: 'Prueba de récord' };

const SAFETY_HTML = `
  <div class="apnea-safety">
    <b>Solo en seco.</b> Sentado o acostado, en un lugar seguro. Nunca en el agua
    ni solo cerca del agua: el desmayo por falta de aire llega sin aviso.
    Si te mareas o sientes hormigueo, para y respira normal.
  </div>`;

let overlay = null;
let runner = null;
// Al guardar: refrescar la tarjeta de Entrenar y Progreso › Apnea.
function onChange() {
  renderApneaHomeCard(document.getElementById('homeApnea'));
  const prog = document.getElementById('progress');
  if (prog?.classList.contains('active') && state.settings.progressMode === 'apnea') {
    renderApneaProgress(document.getElementById('progressBody'));
  }
}

// =========================================================
// Tarjeta en Entrenar
// =========================================================
export function renderApneaHomeCard(container) {
  if (!container) return;
  const data = getApnea();
  const rec = currentRecord(data);
  const last = data.sessions[data.sessions.length - 1];
  const sub = rec
    ? `Récord ${fmtTime(rec.sec)}${last ? ` · última: ${TYPE_LABEL[last.type] || 'sesión'} ${agoText(last.date)}` : ''}`
    : 'Mide tu récord y te armo las tablas CO2 y O2.';
  container.innerHTML = `
    <button type="button" class="apnea-home-card" id="apneaHomeOpen">
      <span class="apnea-home-ico" aria-hidden="true">${lungsSvg(26)}</span>
      <span class="apnea-home-text">
        <span class="today-eyebrow">APNEA</span>
        <span class="apnea-home-title">Entrenar apnea</span>
        <span class="apnea-home-sub muted">${esc(sub)}</span>
      </span>
      <span class="apnea-home-chev" aria-hidden="true">›</span>
    </button>`;
  container.querySelector('#apneaHomeOpen').onclick = () => openApnea();
}

// =========================================================
// Pantalla de apnea (overlay)
// =========================================================
export function openApnea(view = 'menu') {
  ensureOverlay();
  overlay.classList.remove('hidden');
  if (view === 'record') renderRecordIntro();
  else renderMenu();
}

function closeApnea() {
  if (runner && !runner.done) {
    if (!confirm('¿Terminar la sesión de apnea?')) return;
    finishRunner(true);
  }
  stopRunner();
  overlay?.classList.add('hidden');
  onChange();
}

function ensureOverlay() {
  if (overlay) return;
  overlay = document.createElement('div');
  overlay.id = 'apneaOverlay';
  overlay.className = 'apnea-overlay hidden';
  overlay.innerHTML = `
    <div class="apnea-panel" role="dialog" aria-modal="true" aria-labelledby="apneaTitle">
      <div class="apnea-head">
        <button type="button" class="apnea-back hidden" id="apneaBack" aria-label="Volver">‹</button>
        <div class="apnea-head-text">
          <div class="today-eyebrow">APNEA</div>
          <div class="apnea-title" id="apneaTitle">Entrenar apnea</div>
        </div>
        <button type="button" class="close" id="apneaClose" aria-label="Cerrar">×</button>
      </div>
      <div class="apnea-body" id="apneaBody"></div>
    </div>`;
  document.body.appendChild(overlay);
  overlay.querySelector('#apneaClose').onclick = closeApnea;
}

function setHead(title, back) {
  overlay.querySelector('#apneaTitle').textContent = title;
  const b = overlay.querySelector('#apneaBack');
  b.classList.toggle('hidden', !back);
  b.onclick = back || null;
}

function body() { return overlay.querySelector('#apneaBody'); }

// ---------------------------------------------------------
// Menú principal
// ---------------------------------------------------------
function renderMenu() {
  stopRunner();
  setHead('Entrenar apnea', null);
  const data = getApnea();
  const rec = currentRecord(data);
  const best = bestRecord(data);
  const p = data.prefs;
  const co2 = rec ? buildTable('co2', rec.sec, p) : [];
  const o2 = rec ? buildTable('o2', rec.sec, p) : [];

  body().innerHTML = `
    ${SAFETY_HTML}

    <div class="apnea-record">
      <div>
        <span class="muted">Tu récord</span>
        <b>${rec ? fmtTime(rec.sec) : '—'}</b>
        <small class="muted">${rec
          ? `${fmtDate(rec.date)}${best && best.id !== rec.id ? ` · mejor de siempre ${fmtTime(best.sec)}` : ''}`
          : 'Aún no tienes récord'}</small>
      </div>
      <div class="apnea-record-actions">
        <button type="button" class="primary" data-a="record">Prueba de récord</button>
        <button type="button" class="textbtn" data-a="manual">Anotar récord</button>
      </div>
    </div>

    <div class="apnea-tables">
      ${tableTile('co2', co2, rec, `Aguantas siempre ${co2[0] ? fmtTime(co2[0].hold) : '—'} y respiras cada vez menos.`)}
      ${tableTile('o2', o2, rec, `Respiras ${fmtTime(p.o2Breath)} y aguantas cada vez más, hasta ${o2.length ? fmtTime(o2[o2.length - 1].hold) : '—'}.`)}
    </div>

    <details class="apnea-prefs">
      <summary>Ajustar tablas</summary>
      <div class="apnea-prefs-grid">
        ${prefInput('rounds', 'Rondas', p.rounds, '')}
        ${prefInput('co2Pct', 'CO2: apnea fija', p.co2Pct, '% del récord')}
        ${prefInput('o2StartPct', 'O2: primera apnea', p.o2StartPct, '% del récord')}
        ${prefInput('o2MaxPct', 'O2: última apnea', p.o2MaxPct, '% del récord (máx. 85)')}
        ${prefInput('prepSec', 'Respirar antes del récord', p.prepSec, 'segundos')}
        <label class="apnea-check"><input type="checkbox" data-pref="voice" ${p.voice ? 'checked' : ''}> Avisos de voz</label>
      </div>
      <div class="apnea-prefs-actions">
        <button type="button" class="secondary" data-a="reset-prefs">Valores normales</button>
        <button type="button" class="primary" data-a="save-prefs">Guardar</button>
      </div>
    </details>

    <button type="button" class="ghost-btn apnea-history-link" data-a="history">Ver historial y progreso ›</button>
  `;

  body().onclick = async (e) => {
    const btn = e.target.closest('[data-a]');
    if (!btn) return;
    const a = btn.dataset.a;
    if (a === 'record') renderRecordIntro();
    else if (a === 'manual') openManualRecord();
    else if (a === 'table' && !btn.disabled) renderTablePreview(btn.dataset.type);
    else if (a === 'save-prefs' || a === 'reset-prefs') {
      const next = {};
      if (a === 'reset-prefs') Object.assign(next, DEFAULT_PREFS);
      else {
        body().querySelectorAll('[data-pref]').forEach(inp => {
          next[inp.dataset.pref] = inp.type === 'checkbox' ? inp.checked : inp.value;
        });
      }
      await savePrefs(next);
      renderMenu();
    } else if (a === 'history') {
      overlay.classList.add('hidden');
      const { nav } = await import('../../core/nav.js');
      state.settings.progressMode = 'apnea';
      nav('progress');
    }
  };
}

function tableTile(type, rounds, rec, desc) {
  const disabled = !rec;
  return `
    <button type="button" class="apnea-tile" data-a="table" data-type="${type}" ${disabled ? 'disabled' : ''}>
      <span class="apnea-tile-name">${TYPE_LABEL[type]}</span>
      <span class="apnea-tile-desc muted">${disabled ? 'Primero haz la prueba de récord.' : esc(desc)}</span>
      <span class="apnea-tile-meta">${disabled ? '' : `${rounds.length} rondas · ${fmtTime(tableTotal(rounds))}`}</span>
    </button>`;
}

function prefInput(key, label, value, hint) {
  return `
    <label class="apnea-pref">
      <span>${esc(label)}</span>
      <input class="input" type="number" inputmode="numeric" data-pref="${key}" value="${esc(value)}">
      ${hint ? `<small class="muted">${esc(hint)}</small>` : ''}
    </label>`;
}

function openManualRecord() {
  setHead('Anotar récord', renderMenu);
  body().innerHTML = `
    <p class="muted">Si ya sabes tu apnea máxima en seco, escríbela en minutos y segundos (por ejemplo 2:45).</p>
    <div class="form">
      <input id="apneaManual" class="input" inputmode="text" placeholder="m:ss" autocomplete="off">
      <p id="apneaManualMsg" class="muted" style="min-height:16px;margin:0"></p>
      <button type="button" class="primary" id="apneaManualSave">Guardar récord</button>
    </div>`;
  body().onclick = null;
  body().querySelector('#apneaManualSave').onclick = async () => {
    const sec = parseTime(body().querySelector('#apneaManual').value);
    if (!sec || sec < 10 || sec > 900) {
      body().querySelector('#apneaManualMsg').textContent = 'Escribe un tiempo entre 0:10 y 15:00.';
      return;
    }
    await addRecord({ sec, manual: true });
    onChange();
    renderMenu();
  };
}

// ---------------------------------------------------------
// Vista previa de una tabla
// ---------------------------------------------------------
function renderTablePreview(type) {
  const data = getApnea();
  const rec = currentRecord(data);
  if (!rec) return renderMenu();
  const rounds = buildTable(type, rec.sec, data.prefs);
  setHead(TYPE_LABEL[type], renderMenu);
  body().innerHTML = `
    <p class="muted apnea-lead">Basada en tu récord de <b>${fmtTime(rec.sec)}</b>. Total ${fmtTime(tableTotal(rounds))}.
      ${type === 'co2'
        ? 'La respiración entre apneas se va acortando.'
        : 'Cada apnea es un poco más larga que la anterior.'}</p>
    <div class="apnea-round-list">
      <div class="apnea-round head"><span>Ronda</span><span>Respira</span><span>Aguanta</span></div>
      ${rounds.map((r, i) => `
        <div class="apnea-round"><span>${i + 1}</span><span>${fmtTime(r.breathe)}</span><span><b>${fmtTime(r.hold)}</b></span></div>`).join('')}
    </div>
    ${SAFETY_HTML}
    <button type="button" class="primary apnea-start" id="apneaStart">Empezar</button>`;
  body().onclick = null;
  body().querySelector('#apneaStart').onclick = () => startTable(type, rec.sec, rounds);
}

// ---------------------------------------------------------
// Prueba de récord: intro
// ---------------------------------------------------------
function renderRecordIntro() {
  const p = getApnea().prefs;
  setHead('Prueba de récord', renderMenu);
  body().innerHTML = `
    <ol class="apnea-steps">
      <li>Siéntate o acuéstate cómodo. Nada de agua.</li>
      <li>Respira tranquilo ${fmtTime(p.prepSec)} (puedes saltarlo).</li>
      <li>Toma aire y aguanta. Marca la primera contracción si quieres.</li>
      <li>Toca <b>Respiré</b> en cuanto respires.</li>
    </ol>
    ${SAFETY_HTML}
    <button type="button" class="primary apnea-start" id="apneaStart">Empezar</button>`;
  body().onclick = null;
  body().querySelector('#apneaStart').onclick = () => startRecord(p.prepSec);
}

// =========================================================
// Motor de la sesión (tabla o récord)
// Todo se calcula con la hora real, así que si la pantalla se
// bloquea y vuelve, la sesión sigue en la fase que toca.
// =========================================================
function startTable(type, pb, rounds) {
  const phases = tablePhases(rounds);
  beginRunner({
    type, pb, rounds, phases,
    title: TYPE_LABEL[type],
    results: rounds.map(r => ({ breathe: r.breathe, hold: r.hold, held: 0, full: false }))
  });
}

function startRecord(prepSec) {
  beginRunner({
    type: 'record',
    phases: [{ kind: 'prep', sec: prepSec }, { kind: 'open', sec: 0 }],
    title: TYPE_LABEL.record,
    contraction: null
  });
}

function beginRunner(cfg) {
  stopRunner();
  runner = {
    ...cfg,
    idx: 0,
    phaseStart: Date.now(),
    pausedAt: null,
    done: false,
    voice: getApnea().prefs.voice,
    spokenTen: false,
    timer: null,
    wake: null
  };
  setHead(cfg.title, null);
  renderRunner();
  runner.timer = setInterval(tick, 200);
  document.addEventListener('visibilitychange', onVisible);
  requestWake();
  startSessionAudio(remainingPhases(), { title: `Apnea · ${cfg.title}` });
  announcePhase();
  tick();
}

function stopRunner() {
  if (!runner) return;
  clearInterval(runner.timer);
  document.removeEventListener('visibilitychange', onVisible);
  releaseWake();
  stopSessionAudio();
  runner = null;
}

function remainingPhases() {
  return runner.phases.slice(runner.idx);
}

function phaseElapsed() {
  const now = runner.pausedAt || Date.now();
  return (now - runner.phaseStart) / 1000;
}

function onVisible() {
  if (!document.hidden && runner) { requestWake(); tick(); }
}

function tick() {
  if (!runner || runner.done || runner.pausedAt) return;
  let ph = runner.phases[runner.idx];
  // Avanzar todas las fases que hayan terminado (por si la página dormía).
  while (ph && ph.kind !== 'open' && phaseElapsed() >= ph.sec) {
    completePhase(ph, ph.sec);
    runner.phaseStart += ph.sec * 1000;
    runner.idx++;
    ph = runner.phases[runner.idx];
    runner.spokenTen = false;
    if (!ph) { finishRunner(false); return; }
    announcePhase();
  }
  if (ph && (ph.kind === 'breathe' || ph.kind === 'prep') && !runner.spokenTen && ph.sec - phaseElapsed() <= 10 && ph.sec >= 20) {
    runner.spokenTen = true;
    if (runner.voice) speak(ph.kind === 'prep' ? 'Diez segundos. Prepárate' : 'Diez segundos');
  }
  updateRunnerView();
}

function completePhase(ph, held) {
  if (runner.type !== 'record' && ph.kind === 'hold') {
    const r = runner.results[ph.round];
    r.held = Math.round(held);
    r.full = held >= ph.sec - 0.5;
  }
}

function announcePhase() {
  const ph = runner.phases[runner.idx];
  if (!ph) return;
  if (navigator.vibrate) try { navigator.vibrate(ph.kind === 'hold' || ph.kind === 'open' ? [300] : [120, 80, 120]); } catch {}
  if (!runner.voice) return;
  if (ph.kind === 'hold' || ph.kind === 'open') speak('Aguanta');
  else if (ph.kind === 'prep') speak('Respira tranquilo');
  else if (runner.type !== 'record' && ph.round === runner.rounds.length - 1) speak('Respira. Última ronda');
  else speak('Respira');
}

// "Respiré": termina la apnea actual antes de tiempo.
function breathedNow() {
  if (!runner || runner.pausedAt) return;
  const ph = runner.phases[runner.idx];
  if (!ph) return;
  const held = phaseElapsed();
  if (ph.kind === 'open') {
    runner.recordSec = held;
    finishRunner(false);
    return;
  }
  if (ph.kind !== 'hold' && ph.kind !== 'prep') return;
  completePhase(ph, held);
  // Siguiente fase desde ahora; rearmar el audio para que cuadre.
  runner.idx++;
  runner.phaseStart = Date.now();
  runner.spokenTen = false;
  if (!runner.phases[runner.idx]) { finishRunner(false); return; }
  startSessionAudio(remainingPhases(), { title: `Apnea · ${runner.title}` });
  announcePhase();
  tick();
}

function togglePause() {
  if (!runner || runner.done) return;
  if (runner.pausedAt) {
    runner.phaseStart += Date.now() - runner.pausedAt;
    runner.pausedAt = null;
    startSessionAudio(remainingPhases(), { startOffset: phaseElapsed(), title: `Apnea · ${runner.title}` });
    tick();
  } else {
    runner.pausedAt = Date.now();
    stopSessionAudio();
  }
  updateRunnerView();
}

function markContraction() {
  if (!runner || runner.type !== 'record') return;
  const ph = runner.phases[runner.idx];
  if (ph?.kind !== 'open' || runner.contraction != null) return;
  runner.contraction = phaseElapsed();
  if (navigator.vibrate) try { navigator.vibrate(60); } catch {}
  updateRunnerView();
}

async function finishRunner(stopped) {
  if (!runner || runner.done) return;
  runner.done = true;
  clearInterval(runner.timer);
  releaseWake();
  const r = runner;
  if (r.type === 'record') {
    stopSessionAudio();
    const sec = r.recordSec ?? (r.phases[r.idx]?.kind === 'open' ? phaseElapsed() : 0);
    if (stopped || !(sec >= 5)) { renderMenu(); return; }
    const prevBest = bestRecord();
    const rec = await addRecord({ sec, contraction: r.contraction });
    if (r.voice) speak(`${Math.floor(sec / 60)} minutos ${Math.round(sec % 60)} segundos`);
    renderRecordResult(rec, prevBest);
  } else {
    const ph = r.phases[r.idx];
    if (stopped && ph?.kind === 'hold') completePhase(ph, phaseElapsed());
    if (!stopped && r.voice) speak('Terminaste. Respira normal');
    if (stopped) stopSessionAudio();
    const doneRounds = r.results.filter(x => x.held > 0);
    let saved = null;
    if (doneRounds.length) {
      saved = await addSession({
        type: r.type, pb: Math.round(r.pb),
        rounds: r.results,
        completed: r.results.every(x => x.full),
        stopped: !!stopped
      });
    }
    if (stopped && !saved) { renderMenu(); return; }
    renderTableResult(saved);
  }
  onChange();
}

// ---------------------------------------------------------
// Vista de la sesión
// ---------------------------------------------------------
function renderRunner() {
  body().onclick = null;
  body().innerHTML = `
    <div class="apnea-run">
      <div class="apnea-run-round" id="arRound"></div>
      <div class="apnea-ring">
        <svg viewBox="0 0 120 120" aria-hidden="true">
          <circle cx="60" cy="60" r="54" class="apnea-ring-bg"/>
          <circle cx="60" cy="60" r="54" class="apnea-ring-fg" id="arRing"
            stroke-dasharray="339.3" stroke-dashoffset="0" transform="rotate(-90 60 60)"/>
        </svg>
        <div class="apnea-ring-text">
          <div class="apnea-phase" id="arPhase"></div>
          <div class="apnea-clock" id="arClock">0:00</div>
          <div class="apnea-next muted" id="arNext"></div>
        </div>
      </div>
      <div class="apnea-run-actions" id="arActions"></div>
      <p class="apnea-run-tip muted">Puedes bloquear la pantalla: los pitidos siguen sonando.</p>
    </div>`;
  body().querySelector('#arActions').onclick = (e) => {
    const b = e.target.closest('[data-r]');
    if (!b) return;
    const a = b.dataset.r;
    if (a === 'breathed') breathedNow();
    else if (a === 'skip') breathedNow();
    else if (a === 'pause') togglePause();
    else if (a === 'contraction') markContraction();
    else if (a === 'stop') {
      if (confirm('¿Terminar la sesión? Se guarda lo que llevas.')) finishRunner(true);
    }
  };
}

function updateRunnerView() {
  if (!runner || runner.done) return;
  const b = body();
  const ph = runner.phases[runner.idx];
  if (!ph || !b.querySelector('#arClock')) return;
  const el = phaseElapsed();
  const isHold = ph.kind === 'hold' || ph.kind === 'open';
  const left = ph.kind === 'open' ? el : Math.max(0, ph.sec - el);
  const frac = ph.kind === 'open' ? ((el % 60) / 60) : Math.min(1, el / Math.max(1, ph.sec));

  b.querySelector('.apnea-run').dataset.kind = isHold ? 'hold' : 'breathe';
  b.querySelector('.apnea-run').classList.toggle('paused', !!runner.pausedAt);
  b.querySelector('#arPhase').textContent = runner.pausedAt ? 'En pausa'
    : ph.kind === 'prep' ? 'Respira tranquilo'
    : isHold ? 'Aguanta' : 'Respira';
  b.querySelector('#arClock').textContent = fmtTime(ph.kind === 'open' ? Math.floor(left) : Math.ceil(left));
  b.querySelector('#arRing').setAttribute('stroke-dashoffset', (339.3 * frac).toFixed(1));

  let round = '', next = '';
  if (runner.type === 'record') {
    round = ph.kind === 'prep' ? 'Preparación' : 'Apnea máxima';
    next = ph.kind === 'prep' ? 'Luego: aguantar al máximo'
      : runner.contraction != null ? `1.ª contracción: ${fmtTime(runner.contraction)}` : 'Toca Respiré cuando respires';
  } else {
    round = `Ronda ${ph.round + 1} de ${runner.rounds.length}`;
    const nx = runner.phases[runner.idx + 1];
    next = nx ? `Luego: ${nx.kind === 'hold' ? 'aguantar' : 'respirar'} ${fmtTime(nx.sec)}` : 'Última apnea';
  }
  b.querySelector('#arRound').textContent = round;
  b.querySelector('#arNext').textContent = next;

  const key = `${ph.kind}|${!!runner.pausedAt}|${runner.contraction != null}`;
  const actions = b.querySelector('#arActions');
  if (actions.dataset.key === key) return;
  actions.dataset.key = key;
  const pauseBtn = runner.type === 'record' ? '' :
    `<button type="button" class="secondary" data-r="pause">${runner.pausedAt ? icon('play', 16) + ' Reanudar' : 'Pausa'}</button>`;
  let main = '';
  if (ph.kind === 'open') main = `<button type="button" class="primary apnea-big" data-r="breathed">Respiré</button>
      ${runner.contraction == null ? '<button type="button" class="secondary" data-r="contraction">Contracción</button>' : ''}`;
  else if (ph.kind === 'hold') main = `<button type="button" class="secondary apnea-big" data-r="breathed" ${runner.pausedAt ? 'disabled' : ''}>Tuve que respirar</button>`;
  else if (ph.kind === 'prep') main = `<button type="button" class="secondary" data-r="skip">Saltar y aguantar ya</button>`;
  actions.innerHTML = `${main}
    <div class="apnea-run-row">${pauseBtn}<button type="button" class="danger" data-r="stop">Terminar</button></div>`;
}

// ---------------------------------------------------------
// Resultados
// ---------------------------------------------------------
function renderRecordResult(rec, prevBest) {
  setHead('Prueba de récord', renderMenu);
  const isBest = !prevBest || rec.sec > prevBest.sec;
  body().onclick = null;
  body().innerHTML = `
    <div class="apnea-result">
      <span class="muted">${isBest ? '¡Nuevo récord!' : 'Tu apnea'}</span>
      <b class="apnea-result-time">${fmtTime(rec.sec)}</b>
      ${rec.contraction != null ? `<span class="muted">Primera contracción: ${fmtTime(rec.contraction)}</span>` : ''}
      ${!isBest ? `<span class="muted">Mejor de siempre: ${fmtTime(prevBest.sec)}</span>` : ''}
      <p class="muted">Tus tablas ya usan este tiempo. Descansa unos minutos antes de entrenar.</p>
      <div class="apnea-result-actions">
        <button type="button" class="secondary" id="apneaUndo">No guardar</button>
        <button type="button" class="primary" id="apneaDone">Listo</button>
      </div>
    </div>`;
  body().querySelector('#apneaDone').onclick = renderMenu;
  body().querySelector('#apneaUndo').onclick = async () => {
    await deleteItem(rec.id);
    onChange();
    renderMenu();
  };
}

function renderTableResult(s) {
  setHead(TYPE_LABEL[s.type], renderMenu);
  const done = s.rounds.filter(r => r.full).length;
  body().onclick = null;
  body().innerHTML = `
    <div class="apnea-result">
      <span class="muted">${s.completed ? '¡Tabla completa!' : s.stopped ? 'Sesión terminada' : 'Tabla terminada'}</span>
      <b class="apnea-result-time">${done}/${s.rounds.length}</b>
      <span class="muted">rondas completas · apnea más larga ${fmtTime(Math.max(...s.rounds.map(r => r.held)))}</span>
    </div>
    <div class="apnea-round-list">
      <div class="apnea-round head"><span>Ronda</span><span>Meta</span><span>Aguantaste</span></div>
      ${s.rounds.map((r, i) => `
        <div class="apnea-round ${r.held && !r.full ? 'short' : ''}"><span>${i + 1}</span><span>${fmtTime(r.hold)}</span>
          <span><b>${r.held ? fmtTime(r.held) : '—'}</b></span></div>`).join('')}
    </div>
    <button type="button" class="primary apnea-start" id="apneaDone">Listo</button>`;
  body().querySelector('#apneaDone').onclick = renderMenu;
}

// ---------------------------------------------------------
// Pantalla encendida durante la sesión
// ---------------------------------------------------------
async function requestWake() {
  try {
    if (!runner || runner.wake || !('wakeLock' in navigator) || document.hidden) return;
    runner.wake = await navigator.wakeLock.request('screen');
    runner.wake.addEventListener('release', () => { if (runner) runner.wake = null; });
  } catch {}
}
function releaseWake() {
  try { runner?.wake?.release(); } catch {}
  if (runner) runner.wake = null;
}

// =========================================================
// Progreso › Apnea
// =========================================================
export function renderApneaProgress(container) {
  if (!container) return;
  const data = getApnea();
  const rec = currentRecord(data);
  const best = bestRecord(data);
  const monthAgo = Date.now() - 30 * 86400000;
  const recent = data.sessions.filter(s => new Date(s.date).getTime() >= monthAgo);
  const lastC = [...data.records].reverse().find(r => r.contraction != null);
  const recPoints = data.records.map(r => ({ x: r.date, y: r.sec }));
  const chart = recPoints.length >= 2
    ? drawLineChart(recPoints, { height: 240, valueFormat: v => fmtTime(v) }) : '';
  const items = [
    ...data.records.map(r => ({ ...r, kind: 'record' })),
    ...data.sessions.map(s => ({ ...s, kind: 'session' }))
  ].sort((a, b) => new Date(b.date) - new Date(a.date));

  container.innerHTML = `
    <button type="button" class="primary apnea-open-btn" id="apneaProgOpen">${lungsSvg(18)} Entrenar apnea</button>

    <div class="metrics-grid">
      <div class="metric"><span>Récord actual</span><b>${rec ? fmtTime(rec.sec) : '—'}</b><small class="metric-hint">el que usan tus tablas</small></div>
      <div class="metric"><span>Mejor de siempre</span><b>${best ? fmtTime(best.sec) : '—'}</b><small class="metric-hint">${best ? fmtDate(best.date) : 'sin pruebas'}</small></div>
      <div class="metric"><span>Tablas (30 días)</span><b>${recent.length}</b><small class="metric-hint">${recent.filter(s => s.type === 'co2').length} CO2 · ${recent.filter(s => s.type === 'o2').length} O2</small></div>
      <div class="metric"><span>1.ª contracción</span><b>${lastC ? fmtTime(lastC.contraction) : '—'}</b><small class="metric-hint">última prueba que la marcó</small></div>
    </div>

    <div class="panel-head" style="margin-top:6px"><h2 style="font-size:15px">Récord en el tiempo</h2></div>
    ${chart ? `<div class="chart-wrap">${chart}</div>`
      : `<p class="muted apnea-empty">${data.records.length ? 'Con dos pruebas o más verás la gráfica.' : 'Haz la prueba de récord para empezar.'}</p>`}

    <div class="panel-head" style="margin-top:18px"><h2 style="font-size:15px">Historial de apnea</h2></div>
    <div class="apnea-hist">
      ${items.length ? items.map(histRow).join('') : '<p class="muted apnea-empty">Todavía no hay sesiones.</p>'}
    </div>
    ${SAFETY_HTML}`;

  container.onclick = async (e) => {
    if (e.target.closest('#apneaProgOpen')) { openApnea(); return; }
    const del = e.target.closest('[data-del]');
    if (del && confirm('¿Borrar este registro de apnea?')) {
      await deleteItem(del.dataset.del);
      renderApneaProgress(container);
    }
  };
}

function histRow(it) {
  let title, detail;
  if (it.kind === 'record') {
    title = `Récord ${fmtTime(it.sec)}`;
    detail = it.manual ? 'anotado a mano'
      : it.contraction != null ? `1.ª contracción ${fmtTime(it.contraction)}` : 'prueba de récord';
  } else {
    const full = (it.rounds || []).filter(r => r.full).length;
    const longest = Math.max(0, ...(it.rounds || []).map(r => r.held || 0));
    title = `${TYPE_LABEL[it.type] || 'Tabla'} · ${full}/${(it.rounds || []).length}`;
    detail = `apnea más larga ${fmtTime(longest)} · récord ${fmtTime(it.pb)}`;
  }
  const badge = it.kind === 'record' ? '<span class="tag">récord</span>'
    : it.completed ? '<span class="tag">completa</span>' : '';
  return `
    <div class="row apnea-hist-row">
      <div>
        <b>${esc(title)}</b>${badge}
        <div class="statline">${esc(fmtDate(it.date))} · ${esc(detail)}</div>
      </div>
      <button type="button" class="close" data-del="${esc(it.id)}" aria-label="Borrar">×</button>
    </div>`;
}

// ---------------------------------------------------------
function agoText(date) {
  const days = Math.floor((Date.now() - new Date(date).getTime()) / 86400000);
  if (days <= 0) return 'hoy';
  if (days === 1) return 'ayer';
  return `hace ${days} días`;
}

function lungsSvg(size) {
  return `<svg viewBox="0 0 24 24" width="${size}" height="${size}" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
    <path d="M12 3v8"/><path d="M12 11c-1.5 0-2.5-1-3-2.5"/><path d="M12 11c1.5 0 2.5-1 3-2.5"/>
    <path d="M8.5 7C6 7.5 4 11 4 15.5 4 18.5 5 20 7 20c2 0 3-1.5 3-4v-5"/>
    <path d="M15.5 7C18 7.5 20 11 20 15.5c0 3-1 4.5-3 4.5-2 0-3-1.5-3-4v-5"/>
  </svg>`;
}
