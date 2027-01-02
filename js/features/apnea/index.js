// =========================================================
// js/features/apnea/index.js
// Apnea: tarjeta en Entrenar, pantalla con tablas CO2/O2 guiadas,
// prueba de récord, y la sección "Apnea" de Progreso.
// =========================================================
import { icon } from '../../core/icons.js';
import { esc, fmtDate } from '../../core/utils.js';
import { state, DAY_LABELS } from '../../core/state.js';
import { drawLineChart } from '../../charts/line.js';
import {
  DEFAULT_PREFS, MAX_MARKS, buildTable, tablePhases, tableTotal, recordPhases, cueTimes, spokenTime, fmtTime, parseTime
} from './tables.js';
import {
  getApnea, addRecord, addSession, deleteItem, savePrefs, savePlanDays, currentRecord, bestRecord
} from './data.js';
import { WEEK_DAYS, spreadDays, planStatus, nextTable } from './plan.js';
import { voiceOn, setVoice, voiceButton, bindVoiceButton } from '../../core/voice.js';
import { startSessionAudio, stopSessionAudio, speak, previewCue, lockMode } from './audio.js';

const TYPE_LABEL = { co2: 'Tabla CO2', o2: 'Tabla O2', record: 'Prueba de récord' };

const TRAINS = {
  co2: 'Entrena aguantar las ganas de respirar.',
  o2: 'Entrena aguantar con menos oxígeno.'
};

// La explicación de las tablas y el aviso de seguridad van detrás del botón (i)
// (Santiago, 30 dic: menos texto en cada pantalla).
const SAFETY_HTML = `
  <div class="apnea-safety">
    <b>Solo en seco.</b> Sentado o acostado, en un lugar seguro. Nunca en el agua
    ni solo cerca del agua: el desmayo por falta de aire llega sin aviso.
    Si te mareas o sientes hormigueo, para y respira normal.
  </div>`;

const WARM_HOW = `Las apneas suaves no llenan el cuerpo de oxígeno: respirando normal ya está casi lleno.
  Te acostumbran al CO2 y te ayudan a relajarte. Nunca respires rápido ni profundo antes: quita las ganas
  de respirar y puedes desmayarte sin aviso. Una prueba por semana como máximo.`;

const INFO_SVG = `<svg class="ln-ico" viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M12 11v5.5M12 7.6v.1"/></svg>`;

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
  const plan = rec ? planText(data, rec) : null;
  if (plan) {
    // Con días elegidos: la tabla de hoy (o la próxima). Tocarla solo abre su
    // vista previa; el ícono abre Apnea completa.
    container.innerHTML = `
      <div class="apnea-home-card has-plan">
        <button type="button" class="apnea-home-ico" id="apneaHomeOpen" aria-label="Abrir Apnea">${lungsSvg(26)}</button>
        <button type="button" class="apnea-home-go" id="apneaHomePlan">
          <span class="apnea-home-text">
            <span class="today-eyebrow">APNEA</span>
            <span class="apnea-home-title">${plan.title}</span>
            <span class="apnea-home-sub muted">${plan.sub}</span>
          </span>
          <span class="apnea-home-chev" aria-hidden="true">›</span>
        </button>
      </div>`;
    container.querySelector('#apneaHomeOpen').onclick = () => openApnea();
    container.querySelector('#apneaHomePlan').onclick = () => openApnea('plan');
    return;
  }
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

// Texto corto de lo que toca: hoy, hecha, o la próxima.
function planText(data, rec) {
  const st = planStatus(data);
  if (!st) return null;
  const when = st.next.inDays === 1 ? 'mañana' : DAY_LABELS[st.next.day].toLowerCase();
  const next = `Próxima: ${when} · ${TYPE_LABEL[st.next.type]}`;
  if (st.done) {
    return { state: 'done', type: st.done, title: `${icon('check', 18)} Hecha hoy: ${TYPE_LABEL[st.done]}`, sub: next };
  }
  const type = st.today || st.next.type;
  const rounds = buildTable(type, rec.sec, data.prefs);
  const meta = `${rounds.length} rondas · ${fmtTime(tableTotal(rounds, data.prefs.relaxSec))}`;
  if (st.today) return { state: 'today', type, title: `Hoy toca: ${TYPE_LABEL[type]}`, sub: meta };
  return { state: 'next', type, title: `Próxima: ${TYPE_LABEL[type]}`, sub: `${when} · ${meta}`, when };
}

// Al volver a la app otro día, "Hoy toca" se pone al día solo.
let paintedDay = new Date().toDateString();
document.addEventListener('visibilitychange', () => {
  const day = new Date().toDateString();
  if (document.hidden || day === paintedDay) return;
  paintedDay = day;
  renderApneaHomeCard(document.getElementById('homeApnea'));
  if (overlay && !overlay.classList.contains('hidden') && body().querySelector('#apneaToday')) paintToday();
});

// =========================================================
// Pantalla de apnea (overlay)
// =========================================================
export function openApnea(view = 'menu') {
  ensureOverlay();
  overlay.classList.remove('hidden');
  if (view === 'record') renderRecordIntro();
  else if (view === 'plan') openPlanned();
  else renderMenu();
}

// La vista previa de la tabla que toca (nunca la empieza). Si la de hoy ya
// está hecha, la pantalla de Tablas.
function openPlanned() {
  const data = getApnea();
  const plan = currentRecord(data) ? planText(data, currentRecord(data)) : null;
  stopRunner();
  if (plan && plan.state !== 'done') renderTablePreview(plan.type);
  else renderTables();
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
        <button type="button" class="apnea-info-btn" id="apneaInfo" aria-label="Seguridad y cómo funcionan las tablas">${INFO_SVG}</button>
        <button type="button" class="close" id="apneaClose" aria-label="Cerrar">×</button>
      </div>
      <div class="apnea-body" id="apneaBody"></div>
    </div>`;
  document.body.appendChild(overlay);
  overlay.querySelector('#apneaClose').onclick = closeApnea;
  overlay.querySelector('#apneaInfo').onclick = openInfo;
}

// ---------------------------------------------------------
// Botón (i): aviso de seguridad y qué hace cada tabla
// ---------------------------------------------------------
function openInfo() {
  document.getElementById('apneaInfoSheet')?.remove();
  const data = getApnea();
  const rec = currentRecord(data);
  const back = document.activeElement;
  const el = document.createElement('div');
  el.id = 'apneaInfoSheet';
  el.className = 'apnea-info-sheet';
  el.innerHTML = `
    <div class="apnea-info-box" role="dialog" aria-modal="true" aria-label="Sobre la apnea">
      ${SAFETY_HTML}
      ${['co2', 'o2'].map(t => `
        <div class="apnea-info-item"><b>${TYPE_LABEL[t]}</b><p>${TRAINS[t]} ${tableHow(t, rec, data.prefs)}</p></div>`).join('')}
      <div class="apnea-info-item"><b>Preparación del récord</b><p>${WARM_HOW}</p></div>
      <button type="button" class="primary" id="apneaInfoOk">Entendido</button>
    </div>`;
  const close = () => { el.remove(); document.removeEventListener('keydown', onKey); back?.focus?.({ preventScroll: true }); };
  const onKey = (e) => { if (e.key === 'Escape') close(); };
  document.addEventListener('keydown', onKey);
  el.onclick = (e) => { if (e.target === el || e.target.closest('#apneaInfoOk')) close(); };
  document.body.appendChild(el);
  el.querySelector('#apneaInfoOk').focus({ preventScroll: true });
}

// De dónde salen los tiempos, con los ajustes y el récord reales.
function tableHow(type, rec, prefs) {
  const p = prefs;
  const ofRec = rec ? `de tu récord de ${fmtTime(rec.sec)}` : 'de tu récord';
  const rounds = rec ? buildTable(type, rec.sec, p) : [];
  const first = rounds[0], last = rounds[rounds.length - 1];
  // Sin récord todavía: "del 40 % al 80 % de tu récord"
  const range = rec
    ? `de ${fmtTime(first?.hold)} (${p.o2StartPct} %) a ${fmtTime(last?.hold)} (${p.o2MaxPct} %)`
    : `del ${p.o2StartPct} % al ${p.o2MaxPct} %`;
  if (type === 'co2') {
    const hold = rec ? `${fmtTime(first.hold)}, el ${p.co2Pct} % ${ofRec},` : `el ${p.co2Pct} % ${ofRec}`;
    // La respiración no depende del récord: sirve cualquier número para leerla.
    const br = buildTable('co2', rec?.sec || 60, p).map(r => r.breathe);
    const from = br[0], to = br[br.length - 1];
    return from === to
      ? `Aguantas siempre ${hold} y respiras ${fmtTime(from)} entre apneas.`
      : `Aguantas siempre ${hold} y respiras cada vez menos: de ${fmtTime(from)} a ${fmtTime(to)}.`;
  }
  return p.o2StartPct === p.o2MaxPct
    ? `Respiras siempre ${fmtTime(p.o2Breath)} y aguantas ${rec ? `${fmtTime(first?.hold)}, ` : ''}el ${p.o2MaxPct} % ${ofRec}.`
    : `Respiras siempre ${fmtTime(p.o2Breath)} y aguantas cada vez más: ${range} ${ofRec}.`;
}

function setHead(title, back) {
  overlay.querySelector('#apneaTitle').textContent = title;
  const b = overlay.querySelector('#apneaBack');
  b.classList.toggle('hidden', !back);
  b.onclick = back || null;
  // Durante una sesión no se muestra: taparía el reloj.
  overlay.querySelector('#apneaInfo').classList.toggle('hidden', !!runner && !runner.done);
}

function body() { return overlay.querySelector('#apneaBody'); }

// ---------------------------------------------------------
// Inicio de Apnea: el récord y dos botones grandes
// ---------------------------------------------------------
function renderMenu() {
  stopRunner();
  setHead('Entrenar apnea', null);
  const data = getApnea();
  const rec = currentRecord(data);
  const best = bestRecord(data);
  const st = rec ? planStatus(data) : null;
  const tablesSub = st?.today ? `Hoy: ${st.today.toUpperCase()}` : st?.done ? 'Hecha hoy' : 'CO2 y O2';

  body().innerHTML = `
    <div class="apnea-hero">
      <span class="muted">Tu récord</span>
      <b>${rec ? fmtTime(rec.sec) : '—'}</b>
      <small class="muted">${rec
        ? `${fmtDate(rec.date)}${best && best.id !== rec.id ? ` · mejor de siempre ${fmtTime(best.sec)}` : ''}`
        : 'Aún no tienes récord'}</small>
    </div>

    <div class="apnea-main">
      <button type="button" class="glass apnea-main-btn" data-a="record">
        ${icon('trophy', 34)}<b>Prueba de récord</b><small class="muted">Tu máximo</small>
      </button>
      <button type="button" class="glass apnea-main-btn" data-a="tables">
        ${icon('list', 34)}<b>Tablas</b><small class="muted">${tablesSub}</small>
      </button>
    </div>

    <button type="button" class="glass apnea-hist-btn" data-a="history">${icon('history', 22)}<b>Historial</b></button>
    <button type="button" class="textbtn apnea-info-link" data-a="manual">Anotar récord</button>`;

  body().onclick = (e) => {
    const a = e.target.closest('[data-a]')?.dataset.a;
    if (a === 'record') renderRecordIntro();
    else if (a === 'tables') renderTables();
    else if (a === 'manual') openManualRecord();
    else if (a === 'history') renderHistory();
  };
}

// ---------------------------------------------------------
// Historial dentro de Apnea (Santiago, 30 dic: "it's more important to view
// the history"). Las gráficas siguen en Progreso.
// ---------------------------------------------------------
function renderHistory() {
  setHead('Historial', renderMenu);
  body().innerHTML = `
    <div class="apnea-hist">${historyHtml(getApnea())}</div>
    <button type="button" class="textbtn apnea-info-link" id="apneaToProgress">${icon('trend', 20)} Ver gráficas en Progreso</button>`;
  body().onclick = async (e) => {
    if (e.target.closest('#apneaToProgress')) return goToProgress();
    if (await deleteFromList(e)) { renderHistory(); onChange(); }
  };
}

// En el teléfono el panel de Progreso puede estar abajo: subirlo, si no parece
// que el botón no hizo nada.
async function goToProgress() {
  const { nav } = await import('../../core/nav.js');
  overlay.classList.add('hidden');
  state.settings.progressMode = 'apnea';
  nav('progress');
  document.dispatchEvent(new CustomEvent('gymtrack:reveal', { detail: { el: document.querySelector('#progress .progress-head') } }));
}

function historyHtml(data) {
  const items = [
    ...data.records.map(r => ({ ...r, kind: 'record' })),
    ...data.sessions.map(s => ({ ...s, kind: 'session' }))
  ].sort((a, b) => new Date(b.date) - new Date(a.date));
  return items.length ? items.map(histRow).join('') : '<p class="muted apnea-empty">Todavía no hay sesiones.</p>';
}

// true si se borró un registro con su ×
async function deleteFromList(e) {
  const del = e.target.closest('[data-del]');
  if (!del || !confirm('¿Borrar este registro de apnea?')) return false;
  await deleteItem(del.dataset.del);
  return true;
}

// ---------------------------------------------------------
// Tablas: la de hoy, CO2 y O2, los días y los ajustes
// ---------------------------------------------------------
function renderTables() {
  stopRunner();
  setHead('Tablas', renderMenu);
  const data = getApnea();
  const rec = currentRecord(data);
  const p = data.prefs;

  body().innerHTML = `
    <div id="apneaToday"></div>

    <div class="apnea-tables">
      ${tableTile('co2', rec, p)}
      ${tableTile('o2', rec, p)}
    </div>

    <div class="glass apnea-plan" id="apneaPlan"></div>

    <details class="apnea-prefs">
      <summary>Ajustar tablas</summary>
      <div class="apnea-prefs-grid">
        ${prefInput('rounds', 'Rondas', p.rounds, '')}
        ${prefInput('co2Pct', 'CO2: apnea fija', p.co2Pct, '% del récord')}
        ${prefInput('o2StartPct', 'O2: primera apnea', p.o2StartPct, '% del récord')}
        ${prefInput('o2MaxPct', 'O2: última apnea', p.o2MaxPct, '% del récord (máx. 85)')}
      </div>
      <div class="apnea-prefs-actions">
        <button type="button" class="secondary" data-a="reset-prefs">Valores normales</button>
        <button type="button" class="primary" data-a="save-prefs">Guardar</button>
      </div>
    </details>
  `;
  paintToday();
  paintPlan();

  body().onclick = async (e) => {
    const btn = e.target.closest('[data-a]');
    if (!btn) return;
    const a = btn.dataset.a;
    // Sin récord no hay tiempos: tocar una tabla lleva a medirlo.
    if (a === 'record' || (a === 'table' && !currentRecord())) renderRecordIntro(renderTables);
    else if (a === 'manual') openManualRecord(renderTables);
    else if (a === 'table') renderTablePreview(btn.dataset.type);
    else if (a === 'times') setPlanDays(spreadDays(+btn.dataset.n));
    else if (a === 'no-plan') setPlanDays([]);
    else if (a === 'day') {
      const days = getApnea().plan.days, d = btn.dataset.day;
      setPlanDays(days.includes(d) ? days.filter(x => x !== d) : [...days, d]);
    } else if (a === 'save-prefs' || a === 'reset-prefs') {
      // Solo los números de esta caja: la relajación y los avisos no se tocan.
      const next = {};
      body().querySelectorAll('[data-pref]').forEach(inp => {
        const k = inp.dataset.pref;
        next[k] = a === 'reset-prefs' ? DEFAULT_PREFS[k] : inp.value;
      });
      savePrefs(next);   // sin esperar a la nube: si no, al volver taparía lo que haya abierto
      onChange();
      renderTables();
    }
  };
}

// Se ve al instante; la nube se guarda por detrás. Solo se repintan estas dos
// partes para no perder lo que esté escribiendo en Ajustar tablas.
function setPlanDays(days) {
  savePlanDays(days);
  paintToday();
  paintPlan();
  onChange();
}

// Arriba de Tablas siempre hay un botón grande para hacer una tabla (Santiago,
// 30 dic: "it's very hidden, there is no button to make a table"). Abre la
// vista previa; ahí solo el botón Empezar la arranca.
function paintToday() {
  const data = getApnea();
  const rec = currentRecord(data);
  const box = body().querySelector('#apneaToday');
  if (!rec) {
    box.innerHTML = `${doButton('data-a="record"', 'Hacer la prueba de récord', 'Tus tablas salen de tu récord')}
      <button type="button" class="textbtn apnea-info-link" data-a="manual">Ya sé mi récord</button>`;
    return;
  }
  const plan = planText(data, rec);
  if (plan?.state === 'done') {
    box.innerHTML = `<div class="glass apnea-today is-done"><span class="apnea-home-text"><b class="apnea-home-title">${plan.title}</b><span class="apnea-home-sub muted">${plan.sub}</span></span></div>`;
    return;
  }
  const type = plan?.type || nextTable(data);
  const rounds = buildTable(type, rec.sec, data.prefs);
  const sub = `${TYPE_LABEL[type]} · ${rounds.length} rondas · ${fmtTime(tableTotal(rounds, data.prefs.relaxSec))}`;
  box.innerHTML = doButton(`data-a="table" data-type="${type}"`,
    plan?.state === 'today' ? 'Hacer la tabla de hoy' : 'Hacer una tabla', sub)
    + (plan?.state === 'next' ? `<small class="muted apnea-next-day">Tu próximo día: ${plan.when}</small>` : '');
}

function doButton(attrs, label, sub) {
  return `<button type="button" class="primary apnea-do" ${attrs}><b>${icon('play', 20)} ${label}</b><small>${sub}</small></button>`;
}

const DAY_SHORT = { monday: 'L', tuesday: 'M', wednesday: 'X', thursday: 'J', friday: 'V', saturday: 'S', sunday: 'D' };

function paintPlan() {
  const days = getApnea().plan.days;
  const n = days.length;
  body().querySelector('#apneaPlan').innerHTML = `
    <div class="apnea-plan-head"><b>Veces por semana</b>${n ? '<button type="button" class="textbtn" data-a="no-plan">Quitar</button>' : ''}</div>
    <div class="apnea-seven">
      ${[1, 2, 3, 4, 5, 6, 7].map(i => `<button type="button" data-a="times" data-n="${i}" class="${i === n ? 'on' : ''}" aria-pressed="${i === n}" aria-label="${i} ${i === 1 ? 'vez' : 'veces'} por semana">${i}</button>`).join('')}
    </div>
    ${n ? `
      <div class="apnea-plan-head"><b>Días</b></div>
      <div class="apnea-seven">
        ${WEEK_DAYS.map(d => `<button type="button" data-a="day" data-day="${d}" class="${days.includes(d) ? 'on' : ''}" aria-pressed="${days.includes(d)}" aria-label="${DAY_LABELS[d]}">${DAY_SHORT[d]}</button>`).join('')}
      </div>
      <small class="muted">Una tabla por día, alternando CO2 y O2.</small>` : ''}`;
}

// La diferencia entre las dos, en una línea. Sale de las rondas reales: con
// otros ajustes los tiempos pueden no cambiar de una ronda a otra.
function tableDiff(type, rec, prefs) {
  const rounds = buildTable(type, rec?.sec || 180, prefs);
  const a = rounds[0], z = rounds[rounds.length - 1];
  if (type === 'co2' && z.breathe < a.breathe) return 'Aguantas igual, descansas menos.';
  if (type === 'o2' && z.hold > a.hold) return 'Descansas igual, aguantas más.';
  return 'Aguantas y descansas igual.';
}

function tableTile(type, rec, prefs) {
  const rounds = rec ? buildTable(type, rec.sec, prefs) : [];
  return `
    <button type="button" class="glass apnea-tile" data-a="table" data-type="${type}">
      <span class="apnea-tile-name">${TYPE_LABEL[type]}</span>
      <span class="apnea-tile-diff">${tableDiff(type, rec, prefs)}</span>
      <span class="apnea-tile-desc muted">${type === 'co2' ? 'Para las ganas de respirar.' : 'Para aguantar con menos oxígeno.'}</span>
      <span class="apnea-tile-meta">${rec ? `${rounds.length} rondas · ${fmtTime(tableTotal(rounds, prefs.relaxSec))}` : 'Falta tu récord'}</span>
      <span class="apnea-tile-go">${rec ? 'Hacer' : 'Medir récord'}</span>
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

function openManualRecord(back = renderMenu) {
  setHead('Anotar récord', back);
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
    back();
  };
}

// ---------------------------------------------------------
// Vista previa de una tabla
// ---------------------------------------------------------
function renderTablePreview(type) {
  const data = getApnea();
  const rec = currentRecord(data);
  if (!rec) return renderTables();
  const rounds = buildTable(type, rec.sec, data.prefs);
  setHead(TYPE_LABEL[type], renderTables);
  const relax = data.prefs.relaxSec;
  body().innerHTML = `
    <p class="muted apnea-lead">${TRAINS[type]} ${tableHow(type, rec, data.prefs)}</p>
    <div class="glass apnea-plan">
      <div class="apnea-plan-head"><b>Relajarte antes</b></div>
      ${chips('relaxSec', RELAX, relax, relaxLabel)}
    </div>
    ${cuesButton(data.prefs)}
    <div class="apnea-round-list">
      <div class="apnea-round head"><span>Ronda</span><span>Respira</span><span>Aguanta</span></div>
      ${relax ? `<div class="apnea-round"><span>${lungsSvg(16)}</span><span>${fmtTime(relax)}</span><span class="muted">relájate</span></div>` : ''}
      ${rounds.map((r, i) => `
        <div class="apnea-round"><span>${i + 1}</span><span>${fmtTime(r.breathe)}</span><span><b>${fmtTime(r.hold)}</b></span></div>`).join('')}
    </div>
    <div class="apnea-foot"><button type="button" class="primary apnea-start" id="apneaStart">Empezar · ${fmtTime(tableTotal(rounds, relax))}</button></div>`;
  body().onclick = (e) => {
    if (e.target.closest('#apneaStart')) startTable(type, rec.sec, rounds);
    else if (e.target.closest('#apneaCues')) showCues(() => renderTablePreview(type));
    else if (tapChip(e)) keepScroll(() => renderTablePreview(type));
  };
}

// ---------------------------------------------------------
// Botones para elegir un valor: se guarda al tocar, sin botón Guardar.
// ---------------------------------------------------------
const RELAX = [0, 60, 120, 180, 300];
const relaxLabel = s => (s ? minLabel(s) : 'No');
const secLabel = s => (s ? `${s} s` : 'No');

// Un valor guardado en otra parte que no está en la lista también se muestra.
function chips(key, options, value, label) {
  const list = options.includes(value) ? options : [...options, value].sort((a, b) => a - b);
  return `<div class="apnea-seven apnea-chips" style="--n:${list.length}">
    ${list.map(v => `<button type="button" data-chip="${key}" data-v="${v}" class="${v === value ? 'on' : ''}" aria-pressed="${v === value}">${label(v)}</button>`).join('')}
  </div>`;
}

function tapChip(e) {
  const b = e.target.closest('[data-chip]');
  if (!b) return false;
  // Se ve al instante; la nube se guarda por detrás.
  savePrefs({ [b.dataset.chip]: +b.dataset.v });
  onChange();
  return true;
}

function keepScroll(paint) {
  const y = body().scrollTop;
  paint();
  body().scrollTop = y;
}

// ---------------------------------------------------------
// Avisos: qué suena y cuándo
// ---------------------------------------------------------
function cuesButton(p) {
  const on = [];
  if (p.cueBefore) on.push(`${p.cueBefore} s antes`);
  if (p.cueHalf) on.push('a la mitad');
  if (p.cueLeft) on.push(`${p.cueLeft} s al final`);
  if (p.cueMarks.length) on.push(p.cueMarks.map(fmtTime).join(', '));
  return `
    <button type="button" class="glass apnea-today" id="apneaCues">
      ${icon('bell', 24)}
      <span class="apnea-home-text"><b class="apnea-home-title">Avisos</b><span class="apnea-home-sub muted">${on.length ? on.join(' · ') : 'Solo al cambiar de fase'}</span></span>
      <span class="apnea-home-chev" aria-hidden="true">›</span>
    </button>`;
}

const LOCK_NOTE = {
  track: 'Con la pantalla bloqueada también suenan, pero tu música se pausa.',
  push: 'Con la pantalla bloqueada llegan como notificación.',
  none: 'Suenan con la pantalla encendida. Bloqueada, la web no puede sonar.'
};

function showCues(back) {
  openCues(back);
  body().scrollTop = 0;
}

function openCues(back) {
  const p = getApnea().prefs;
  const row = (title, key, options, label = secLabel) => `
    <div class="apnea-cue"><b>${title}</b>${chips(key, options, p[key], label)}</div>`;
  const toggle = (key, title) => `
    <label class="apnea-check"><input type="checkbox" data-cue="${key}" ${p[key] ? 'checked' : ''}> ${title}</label>`;
  setHead('Avisos', back);
  body().innerHTML = `
    <div class="glass apnea-plan">
      ${row('Antes de aguantar', 'cueBefore', [0, 5, 10, 15, 30])}
      ${toggle('cueHalf', 'A la mitad de la apnea')}
      ${row('Antes de respirar', 'cueLeft', [0, 10, 15, 30])}
      ${row('En las tablas, cada', 'cueEvery', [0, 15, 30, 60])}
      ${toggle('cueTicks', 'Últimos 3 segundos')}
    </div>
    <div class="glass apnea-plan">
      <div class="apnea-plan-head"><b>Prueba de récord</b></div>
      ${toggle('cueMinute', 'Cada minuto')}
      ${toggle('cueBest', 'Al pasar tu récord')}
    </div>
    <div class="glass apnea-plan">
      <div class="apnea-plan-head"><b>Tus avisos</b><small class="muted">desde que aguantas</small></div>
      ${p.cueMarks.length ? `<div class="apnea-marks">${p.cueMarks.map(m => `<button type="button" data-mark="${m}" aria-label="Quitar el aviso de ${fmtTime(m)}">${fmtTime(m)} <span aria-hidden="true">×</span></button>`).join('')}</div>` : ''}
      ${p.cueMarks.length < MAX_MARKS ? `
      <div class="apnea-mark-add">
        <input class="input" id="apneaMark" inputmode="text" placeholder="0:45" autocomplete="off" aria-label="Minutos y segundos">
        <button type="button" class="secondary" id="apneaMarkAdd">Agregar</button>
      </div>
      <small class="muted" id="apneaMarkMsg"></small>` : ''}
    </div>
    <div class="glass apnea-plan"><label class="apnea-check"><input type="checkbox" id="apneaVoice" ${voiceHere() ? 'checked' : ''}> Avisos de voz</label></div>
    <p class="muted apnea-run-tip">${LOCK_NOTE[lockMode()]}</p>`;
  const again = () => keepScroll(() => openCues(back));
  // Al encender un aviso se oye cómo suena.
  const SOUND = { cueBefore: 'before', cueHalf: 'half', cueLeft: 'left', cueEvery: 'every', cueTicks: 'tick', cueMinute: 'every', cueBest: 'best' };
  const addMark = () => {
    const sec = parseTime(body().querySelector('#apneaMark').value);
    if (!sec || sec < 5 || sec > 900) {
      body().querySelector('#apneaMarkMsg').textContent = 'Escribe un tiempo entre 0:05 y 15:00.';
      return;
    }
    savePrefs({ cueMarks: [...getApnea().prefs.cueMarks, sec] });
    previewCue('mark');
    again();
  };
  body().onclick = (e) => {
    const chip = e.target.closest('[data-chip]');
    const mark = e.target.closest('[data-mark]');
    if (chip) {
      if (+chip.dataset.v) previewCue(SOUND[chip.dataset.chip]);
      tapChip(e);
      again();
    } else if (mark) {
      savePrefs({ cueMarks: getApnea().prefs.cueMarks.filter(m => m !== +mark.dataset.mark) });
      again();
    } else if (e.target.closest('#apneaMarkAdd')) addMark();
  };
  body().querySelectorAll('[data-cue]').forEach(inp => {
    inp.onchange = () => {
      if (inp.checked && SOUND[inp.dataset.cue]) previewCue(SOUND[inp.dataset.cue]);
      savePrefs({ [inp.dataset.cue]: inp.checked });
    };
  });
  body().querySelector('#apneaVoice').onchange = e => { if (e.target.checked) setVoiceHere(true); else savePrefs({ voice: false }); };
  const input = body().querySelector('#apneaMark');
  if (input) input.onkeydown = (e) => { if (e.key === 'Enter') addMark(); };
}

// ---------------------------------------------------------
// Prueba de récord: la preparación, paso por paso, y Empezar
// ---------------------------------------------------------
function renderRecordIntro(back = renderMenu) {
  const data = getApnea();
  const p = data.prefs;
  const rec = currentRecord(data);
  const phases = recordPhases(rec?.sec, p);
  const before = phases.reduce((a, ph) => a + ph.sec, 0);
  const again = () => keepScroll(() => renderRecordIntro(back));
  // Nada de una prueba máxima todos los días.
  const last = [...data.records].reverse().find(r => !r.manual);
  const recent = last && Date.now() - new Date(last.date).getTime() < 5 * 86400000;
  setHead('Prueba de récord', back);
  body().innerHTML = `
    <div class="apnea-safety"><b>En seco, acostado y con alguien cerca.</b> Respira normal, nunca rápido ni profundo.</div>
    ${recent ? `<p class="muted apnea-lead">Tu última prueba fue ${agoText(last.date)}. Es mejor una por semana.</p>` : ''}
    <div class="apnea-round-list apnea-prep">
      ${phases.map(ph => `
        <div class="apnea-round ${ph.kind === 'open' ? 'is-max' : ''}"><span>${ph.kind === 'prep' ? 'Respira tranquilo' : ph.kind === 'hold' ? 'Apnea suave' : 'Apnea máxima'}</span>
          <span>${ph.kind === 'open' ? 'a tu ritmo' : ph.kind === 'hold' ? `<b>${fmtTime(ph.sec)}</b>` : fmtTime(ph.sec)}</span></div>`).join('')}
    </div>
    <div class="glass apnea-plan">
      <div class="apnea-plan-head"><b>Apneas suaves</b></div>
      ${chips('warmHolds', [0, 1, 2, 3], p.warmHolds, n => (n ? n : 'No'))}
      <div class="apnea-plan-head"><b>Relajarte primero</b></div>
      ${chips('prepSec', RELAX.slice(1), p.prepSec, minLabel)}
      ${p.warmHolds ? `<div class="apnea-plan-head"><b>Descanso final</b></div>
      ${chips('finalSec', [120, 180, 240, 300], p.finalSec, minLabel)}` : ''}
    </div>
    ${cuesButton(p)}
    <div class="apnea-foot"><button type="button" class="primary apnea-start" id="apneaStart">Empezar · ${fmtTime(before)} de preparación</button></div>`;
  body().onclick = (e) => {
    if (e.target.closest('#apneaStart')) startRecord(rec?.sec || 0, phases);
    else if (e.target.closest('#apneaCues')) showCues(() => renderRecordIntro(back));
    else if (tapChip(e)) again();
  };
}
const minLabel = s => (s % 60 ? fmtTime(s) : `${s / 60} min`);

// =========================================================
// Motor de la sesión (tabla o récord)
// Todo se calcula con la hora real, así que si la pantalla se
// bloquea y vuelve, la sesión sigue en la fase que toca.
// =========================================================
function startTable(type, pb, rounds) {
  const phases = tablePhases(rounds, getApnea().prefs.relaxSec);
  beginRunner({
    type, pb, rounds, phases,
    title: TYPE_LABEL[type],
    results: rounds.map(r => ({ breathe: r.breathe, hold: r.hold, held: 0, full: false }))
  });
}

function startRecord(pb, phases) {
  beginRunner({
    type: 'record',
    pb, phases,
    warm: phases.filter(ph => ph.kind === 'hold').length,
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
    prefs: getApnea().prefs,
    say: [],
    timer: null,
    wake: null
  };
  setHead(cfg.title, null);
  renderRunner();
  runner.timer = setInterval(tick, 200);
  document.addEventListener('visibilitychange', onVisible);
  requestWake();
  armCues();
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

// Pitidos y frases desde este momento. startOffset: lo que ya pasó de la fase.
function armCues(startOffset = 0) {
  const left = runner.phases.slice(runner.idx);
  startSessionAudio(left, { startOffset, title: `Apnea · ${runner.title}`, prefs: runner.prefs, record: runner.pb });
  const now = Date.now();
  runner.say = cueTimes(left, startOffset, runner.prefs, runner.pb).cues
    .filter(c => ['before', 'half', 'left', 'mark', 'best'].includes(c.type))
    .map(c => ({ at: now + c.at * 1000, type: c.type }));
}

// La voz suena si está encendida en la app y en los avisos de apnea. El
// parlante de la sesión la calla en toda la app; al volverla, habla acá.
const voiceHere = () => voiceOn() && getApnea().prefs.voice;
function setVoiceHere(on) {
  setVoice(on);
  if (on && !getApnea().prefs.voice) savePrefs({ voice: true });
}

// La frase de cada aviso, si la voz está encendida.
function sayCues() {
  while (runner.say.length && runner.say[0].at <= Date.now()) {
    const c = runner.say.shift();
    if (!voiceHere() || Date.now() - c.at > 1500) continue;
    const ph = runner.phases[runner.idx], p = runner.prefs;
    speak(c.type === 'before' ? `${p.cueBefore} segundos${ph?.kind === 'prep' ? '. Prepárate' : ''}`
      : c.type === 'half' ? (ph?.kind === 'open' ? 'Mitad de tu récord' : 'Mitad')
      : c.type === 'left' ? `Faltan ${p.cueLeft} segundos`
      : c.type === 'best' ? 'Pasaste tu récord'
      : spokenTime(phaseElapsed()));
  }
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
    if (!ph) { finishRunner(false); return; }
    announcePhase();
  }
  sayCues();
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
  if (!voiceHere()) return;
  if (ph.kind === 'open') speak(runner.warm ? 'Aguanta. Tu máximo' : 'Aguanta');
  else if (ph.kind === 'hold') speak(runner.type === 'record' ? 'Aguanta suave' : 'Aguanta');
  else if (ph.kind === 'prep') speak(runner.type === 'record' ? 'Respira tranquilo' : 'Relájate');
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
  if (!runner.phases[runner.idx]) { finishRunner(false); return; }
  armCues();
  announcePhase();
  tick();
}

function togglePause() {
  if (!runner || runner.done) return;
  if (runner.pausedAt) {
    runner.phaseStart += Date.now() - runner.pausedAt;
    runner.pausedAt = null;
    armCues(phaseElapsed());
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
    if (voiceHere()) speak(spokenTime(sec));
    renderRecordResult(rec, prevBest);
  } else {
    const ph = r.phases[r.idx];
    if (stopped && ph?.kind === 'hold') completePhase(ph, phaseElapsed());
    if (!stopped && voiceHere()) speak('Terminaste. Respira normal');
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
    if (stopped && !saved) { renderTables(); return; }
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
      <div class="apnea-run-head"><div class="apnea-run-round" id="arRound"></div>${voiceButton(voiceHere())}</div>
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
      <p class="apnea-run-tip muted">${RUN_TIP[lockMode()]}</p>
    </div>`;
  bindVoiceButton(body(), voiceHere, setVoiceHere);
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

const RUN_TIP = {
  track: 'Puedes bloquear la pantalla: los pitidos siguen sonando.',
  push: 'Puedes bloquear la pantalla: te llega una notificación en cada aviso.',
  none: 'Deja la pantalla encendida: bloqueada no suena.'
};

// Relajación: inhalar 4 s y soltar en 6, sin forzar. Solo una guía en pantalla.
function breathGuide(sec) {
  return sec % 10 < 4 ? 'Inhala suave' : 'Suelta despacio';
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
    : ph.kind === 'prep' ? breathGuide(el)
    : isHold ? 'Aguanta' : 'Respira';
  b.querySelector('#arClock').textContent = fmtTime(ph.kind === 'open' ? Math.floor(left) : Math.ceil(left));
  b.querySelector('#arRing').setAttribute('stroke-dashoffset', (339.3 * frac).toFixed(1));

  let round = '', next = '';
  const nx = runner.phases[runner.idx + 1];
  const relaxing = ph.kind === 'prep' && runner.type !== 'record';
  if (runner.type === 'record') {
    round = ph.kind === 'open' ? 'Apnea máxima'
      : ph.kind === 'hold' ? `Apnea suave ${ph.round + 1} de ${runner.warm}` : 'Preparación';
    next = ph.kind === 'open'
      ? (runner.contraction != null ? `1.ª contracción: ${fmtTime(runner.contraction)}` : 'Toca Respiré cuando respires')
      : nx.kind === 'open' ? 'Luego: aguantar al máximo'
      : nx.kind === 'hold' ? `Luego: apnea suave ${fmtTime(nx.sec)}` : `Luego: respirar ${fmtTime(nx.sec)}`;
  } else {
    round = relaxing ? 'Relajación' : `Ronda ${ph.round + 1} de ${runner.rounds.length}`;
    next = relaxing ? 'Luego: la tabla' : nx ? `Luego: ${nx.kind === 'hold' ? 'aguantar' : 'respirar'} ${fmtTime(nx.sec)}` : 'Última apnea';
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
  else if (ph.kind === 'hold') main = `<button type="button" class="secondary apnea-big" data-r="breathed" ${runner.pausedAt ? 'disabled' : ''}>${runner.type === 'record' ? 'Respirar ya' : 'Tuve que respirar'}</button>`;
  else if (ph.kind === 'prep') main = `<button type="button" class="secondary" data-r="skip">${relaxing ? 'Empezar la tabla ya' : 'Saltar y aguantar ya'}</button>`;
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
  setHead(TYPE_LABEL[s.type], renderTables);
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
    <div class="apnea-foot"><button type="button" class="primary apnea-start" id="apneaDone">Listo</button></div>`;
  body().querySelector('#apneaDone').onclick = renderTables;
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
      ${historyHtml(data)}
    </div>
    <button type="button" class="textbtn apnea-info-link" id="apneaProgInfo">${INFO_SVG} Seguridad y tablas</button>`;

  container.onclick = async (e) => {
    if (e.target.closest('#apneaProgInfo')) { openInfo(); return; }
    if (e.target.closest('#apneaProgOpen')) { openApnea(); return; }
    if (await deleteFromList(e)) onChange();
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
