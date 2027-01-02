// =========================================================
// js/features/rutas/run-ui.js
// Correr en Rutas: elegir la carrera, correr en pista sin mapa, los avisos y
// las vueltas de una carrera guardada. Las cuentas están en run.js.
// En la web los avisos suenan solo con la pantalla prendida; con el teléfono
// bloqueado, la app de iPhone.
// =========================================================
import { esc } from '../../core/utils.js';
import { state } from '../../core/state.js';
import { playTones, speak, unlockCues } from '../../core/cue-audio.js';
import { voiceOn, setVoice, voiceButton, bindVoiceButton } from '../../core/voice.js';
import { distM, fmtDuration, fmtKm, fmtPaceOrSpeed, usesPace } from './geo.js';
import {
  READY_RUNS, MAX_REPS, NAME_MAX, ownRuns, findRun, putRun, dropRun, runDetail, autoName, goalText, isOpen, fmtMeters, saySecs, stepSay, stepTitle,
  createRunEngine, createLapWatch, lapTitle, runFast, runDistance, runMoving,
} from './run.js';

// ---------- Gustos (en este teléfono) ----------
const KEY = 'gymtrack_correr';
const BASE = { id: '', track: false, lap: 400, auto: true, voice: true, km: true };
export function prefs() { try { return { ...BASE, ...JSON.parse(localStorage.getItem(KEY) || '{}') }; } catch { return { ...BASE }; } }
function setPrefs(o) { try { localStorage.setItem(KEY, JSON.stringify({ ...prefs(), ...o })); } catch {} }
// Habla si la voz está encendida en la app y al correr (js/core/voice.js).
const voiceHere = () => voiceOn() && prefs().voice;
const setVoiceHere = on => { setVoice(on); if (on) setPrefs({ voice: true }); };
export const voiceHtml = () => voiceButton(voiceHere());
const chosen = () => { const id = prefs().id; return id ? findRun(id, state.settings) : null; };
async function saveOwn() {
  const { saveSettings } = await import('../../core/theme.js');
  await saveSettings();
}

// ---------- "Listo para empezar" ----------
// Tocar acá nunca empieza nada.
export function optionsHtml(guided) {
  const w = chosen(), p = prefs();
  return `<button type="button" class="rt-run-pick" id="rtRunPick"><span><b>${esc(w ? w.name : 'Carrera libre')}</b>${w ? `<small>${esc(runDetail(w))}</small>` : ''}</span><i>Cambiar</i></button>
    ${guided ? '' : `<div class="rt-run-track"><label class="rt-check"><input type="checkbox" id="rtRunTrack" ${p.track ? 'checked' : ''}> Pista, sin mapa</label>
      ${p.track ? `<button type="button" class="textbtn" id="rtRunLap" aria-label="Vuelta de ${p.lap} metros. Cambiar">${p.lap} m</button>` : ''}</div>`}`;
}
export function bindOptions(el, sheets, repaint) {
  el.querySelector('#rtRunPick').onclick = () => pickSheet(sheets, repaint);
  const t = el.querySelector('#rtRunTrack');
  if (t) t.onchange = () => { setPrefs({ track: t.checked }); repaint(); };
  const l = el.querySelector('#rtRunLap');
  if (l) l.onclick = () => lapSheet(sheets, repaint);
}

function lapSheet({ sheet, closeSheet }, done) {
  const p = prefs();
  sheet(`<h3>Pista</h3>
    <label class="rt-field">Una vuelta mide <input class="input" id="rtLapM" type="number" inputmode="numeric" min="50" max="2000" value="${p.lap}"> m</label>
    <div class="rt-filter">${[200, 300, 400].map(m => `<button type="button" data-lap="${m}" class="${m === p.lap ? 'on' : ''}">${m} m</button>`).join('')}</div>
    <label class="rt-check"><input type="checkbox" id="rtLapAuto" ${p.auto ? 'checked' : ''}> Contar las vueltas solas</label>
    <p class="rt-muted">Con el GPS, cada vez que pasás por donde empezaste. El botón Vuelta siempre funciona y es más exacto. La distancia sale de las vueltas, no del GPS.</p>
    <button type="button" class="primary rt-wide" id="rtLapOk">Listo</button>`, el => {
    const input = el.querySelector('#rtLapM');
    const mark = () => el.querySelectorAll('[data-lap]').forEach(b => b.classList.toggle('on', b.dataset.lap === input.value));
    el.querySelectorAll('[data-lap]').forEach(b => b.onclick = () => { input.value = b.dataset.lap; mark(); });
    input.oninput = mark;
    el.querySelector('#rtLapOk').onclick = () => {
      setPrefs({ lap: Math.min(2000, Math.max(50, Math.round(+input.value) || 400)), auto: el.querySelector('#rtLapAuto').checked });
      closeSheet(); done();
    };
  });
}

function pickSheet(sheets, done) {
  const { sheet, closeSheet } = sheets, p = prefs(), own = ownRuns(state.settings);
  const row = (w, mine) => `<div class="rt-run-row${(w?.id || '') === p.id ? ' on' : ''}">
    <button type="button" data-run="${esc(w?.id || '')}"><b>${esc(w ? w.name : 'Carrera libre')}</b>${w && w.name.endsWith(runDetail(w)) ? '' : `<small>${esc(w ? runDetail(w) : 'Sin meta')}</small>`}</button>
    ${w ? `<button type="button" class="textbtn" data-edit="${esc(w.id)}" aria-label="${mine ? 'Cambiar' : 'Hacer una como'} ${esc(w.name)}">${mine ? 'Cambiar' : 'Copiar'}</button>` : ''}</div>`;
  sheet(`<h3>Tipo de carrera</h3>
    ${row(null)}
    ${own.length ? `<h4 class="rt-h4">Mías</h4>${own.map(w => row(w, true)).join('')}` : ''}
    <button type="button" class="secondary rt-wide" id="rtRunNew">Crear una</button>
    <h4 class="rt-h4">Listas para usar</h4>${READY_RUNS.map(w => row(w)).join('')}
    <label class="rt-check"><input type="checkbox" id="rtRunVoice" ${voiceHere() ? 'checked' : ''}> Voz al correr</label>
    <label class="rt-check"><input type="checkbox" id="rtRunKm" ${p.km ? 'checked' : ''}> Avisar cada kilómetro</label>
    <button type="button" class="secondary rt-wide" data-close>Cerrar</button>`, el => {
    el.querySelectorAll('[data-run]').forEach(b => b.onclick = () => { setPrefs({ id: b.dataset.run }); closeSheet(); done(); });
    el.querySelectorAll('[data-edit]').forEach(b => b.onclick = () => {
      const w = findRun(b.dataset.edit, state.settings), mine = own.some(o => o.id === w.id);
      editSheet(sheets, mine ? w : { ...w, id: '', name: '' }, done);
    });
    el.querySelector('#rtRunNew').onclick = () => editSheet(sheets, { id: '', name: '', warm: { s: 600 }, reps: 6, work: { m: 400 }, rest: { s: 90 }, cool: { s: 300 } }, done);
    el.querySelector('#rtRunVoice').onchange = e => { if (e.target.checked) setVoiceHere(true); else setPrefs({ voice: false }); };
    el.querySelector('#rtRunKm').onchange = e => setPrefs({ km: e.target.checked });
  });
}

// ---------- Crear y cambiar ----------
const SECS = [10, 15, 20, 30, 40, 45, 60, 75, 90, 105, 120, 150, 180, 210, 240, 300, 360, 420, 480, 600, 720, 900, 1200, 1500, 1800, 2400, 2700, 3000, 3600, 4500, 5400, 7200, 10800];
const METS = [50, 60, 80, 100, 150, 200, 250, 300, 400, 500, 600, 800, 1000, 1200, 1500, 1600, 2000, 2500, 3000, 4000, 5000, 6000, 8000, 10000, 12000, 15000, 18000, 21097, 25000, 30000, 42195];
const modeOf = g => !g ? 'none' : g.s != null ? 's' : g.m != null ? 'm' : 'open';
const START = { work: { s: 60, m: 400 }, rest: { s: 90, m: 200 }, warm: { s: 600, m: 1000 }, cool: { s: 300, m: 1000 } };
function editSheet({ sheet, closeSheet, confirmSheet }, from, done) {
  const w = structuredClone(from), known = !!w.id;
  const goalRow = (k, label) => {
    const g = w[k], m = modeOf(g), opts = [...(k === 'work' ? [] : [['none', 'Sin']]), ['s', 'Tiempo'], ['m', 'Distancia'], ...(k === 'work' ? [] : [['open', 'Libre']])];
    return `<div class="rt-goal"><div><b>${label}</b>${m === 's' || m === 'm' ? `<span><button type="button" data-move="${k}" data-by="-1" aria-label="${label}, menos">−</button><em>${goalText(g)}</em><button type="button" data-move="${k}" data-by="1" aria-label="${label}, más">+</button></span>` : ''}</div>
      <div class="rt-filter">${opts.map(([v, t]) => `<button type="button" data-goal="${k}" data-mode="${v}" class="${v === m ? 'on' : ''}">${t}</button>`).join('')}</div></div>`;
  };
  sheet('<div id="rtRunEdit"></div>', el => {
    const box = el.querySelector('#rtRunEdit');
    const paint = () => {
      box.innerHTML = `<h3>${known ? 'Cambiar carrera' : 'Crear carrera'}</h3>
        <p class="rt-run-sum">${esc(runDetail(w))}</p>
        <input class="input" id="rtRunName" maxlength="${NAME_MAX}" value="${esc(w.name)}" placeholder="Nombre (${esc(autoName(w))})" autocomplete="off">
        <div class="rt-goal"><div><b>Repeticiones</b><span><button type="button" data-reps="-1" aria-label="Menos repeticiones">−</button><em>${w.reps}</em><button type="button" data-reps="1" aria-label="Más repeticiones">+</button></span></div></div>
        ${goalRow('work', w.reps > 1 ? 'Rápido' : 'Correr')}${w.reps > 1 ? goalRow('rest', 'Descanso') : ''}${goalRow('warm', 'Calentar')}${goalRow('cool', 'Enfriar')}
        <p class="rt-muted">«Libre» dura hasta que toqués Siguiente.</p>
        <div class="rt-actions"><button type="button" class="secondary" data-no>Cancelar</button><button type="button" class="primary" data-ok>Guardar y usar</button></div>
        ${known ? '<button type="button" class="textbtn rt-wide rt-danger" data-del>Borrar</button>' : ''}`;
      box.querySelector('#rtRunName').oninput = e => { w.name = e.target.value; };
      box.querySelectorAll('[data-reps]').forEach(b => b.onclick = () => { w.reps = Math.min(MAX_REPS, Math.max(1, w.reps + +b.dataset.reps)); paint(); });
      box.querySelectorAll('[data-move]').forEach(b => b.onclick = () => {
        const k = b.dataset.move, u = modeOf(w[k]), v = w[k][u], list = u === 's' ? SECS : METS;
        const to = b.dataset.by > 0 ? list.find(x => x > v) : list.findLast(x => x < v);
        if (to) { w[k] = { [u]: to }; paint(); }
      });
      box.querySelectorAll('[data-goal]').forEach(b => b.onclick = () => {
        const k = b.dataset.goal, m = b.dataset.mode;
        if (m === modeOf(w[k])) return;
        if (m === 'none') delete w[k]; else w[k] = m === 'open' ? {} : { [m]: START[k][m] };
        paint();
      });
      box.querySelector('[data-no]').onclick = closeSheet;
      box.querySelector('[data-ok]').onclick = () => {
        const out = { ...w, id: w.id || `c-${crypto.randomUUID()}`, name: w.name.trim() || autoName(w) };
        if (out.reps < 2) delete out.rest;
        putRun(out, state.settings); saveOwn();
        setPrefs({ id: out.id }); closeSheet(); done();
      };
      const del = box.querySelector('[data-del]');
      if (del) del.onclick = () => confirmSheet('¿Borrar esta carrera?', 'Las que ya corriste no cambian.', 'Borrar', () => { dropRun(w.id, state.settings); saveOwn(); setPrefs({ id: '' }); done(); });
    };
    paint();
  });
}

// ---------- Mientras corre ----------
const KIND_COLOR = { work: 'var(--orange)', rest: 'var(--green)', warm: 'var(--blue)', cool: 'var(--blue)' };
export const runDist = rec => rec.engine?.track ? rec.engine.distance : rec.stats.distance;
const recent = rec => rec.last && Date.now() - rec.last.time < 3000 ? rec.last : null;

// Al tocar Empezar.
export function beginRun(rec, guided) {
  rec.engine = null;
  if (rec.sport !== 'correr') return;
  const p = prefs();
  unlockCues();
  rec.engine = createRunEngine({ workout: chosen(), track: p.track && !guided ? p.lap : null });
  // En las series se descansa parado: ahí la auto-pausa confunde.
  if (rec.engine.workout || rec.engine.track) rec.autoPause = false;
  attach(rec);
  rec.lapWatch.reset(recent(rec));
  tell(rec.engine.start());
}
export function restoreRun(rec, saved) { if (saved) { rec.engine = createRunEngine({ saved }); attach(rec); } }
function attach(rec) {
  rec.lapWatch = createLapWatch(distM);
  // Volvió a pasar por donde marcó la última vuelta.
  rec.onFix = r => {
    const e = rec.engine;
    if (!e?.track || rec.state !== 'recording' || !prefs().auto || (e.step?.goal.m != null && e.stepLapsTotal == null)) return;
    const at = rec.lapWatch.feed(r, e.sinceMark, e.track);
    if (at != null) after(rec, e.lap(rec.elapsed() - Math.max(0, Date.now() - at) / 1000));
  };
}
export const canRunWithoutGps = guided => prefs().track && !guided;
export function runTick(rec) {
  if (!rec?.engine || rec.state !== 'recording') return;
  after(rec, rec.engine.update(rec.elapsed(), rec.stats.distance));
}
function lap(rec) {
  if (rec.state !== 'recording') return;
  runTick(rec);
  const e = rec.engine.lap(rec.elapsed());
  if (e.length) { rec.lapWatch.reset(recent(rec)); tell(e); }
}
function skip(rec) {
  if (rec.state !== 'recording') return;
  runTick(rec);
  after(rec, rec.engine.skip(rec.elapsed()));
}
function after(rec, events) {
  if (!events.length) return;
  if (rec.engine.track && rec.engine.step?.goal.m != null && events.some(e => e.t === 'step')) rec.lapWatch.reset(recent(rec));
  tell(events);
}
// Si pasaron varias cosas juntas se dice solo la última.
function tell(events) {
  const e = events.findLast(x => x.t !== 'tick') || events.at(-1);
  if (!e) return;
  const p = prefs(), t = (d, f, len) => ({ d, f, len });
  if (e.t === 'km' && !p.km) return;
  const [tones, text] = {
    tick: () => [[t(0, 1250, 0.07)], ''],
    step: () => [e.step.kind === 'work' ? [t(0, 880, 0.16), t(0.22, 1320, 0.4)] : [t(0, 660, 0.4)], stepSay(e.step)],
    ten: () => [[t(0, 880, 0.12)], 'Diez segundos'],
    hundred: () => [[t(0, 880, 0.12)], 'Faltan cien metros'],
    lap: () => [[t(0, 990, 0.16)], `Vuelta ${e.n}. ${saySecs(e.s)}`],
    km: () => [[t(0, 990, 0.16)], `Kilómetro ${e.n}. ${saySecs(e.s)}`],
    done: () => [[t(0, 880, 0.18), t(0.25, 880, 0.18), t(0.5, 1320, 0.18)], 'Terminaste la carrera'],
  }[e.t]();
  playTones(tones, 0.5);
  if (e.t !== 'tick') navigator.vibrate?.(e.t === 'step' ? [120, 60, 120] : 80);
  if (text && voiceHere()) speak(text);
}

// El paso de ahora, cuánto falta y qué sigue.
export const stepHtml = () => '<div class="rt-step" id="rtStep"><div><b id="rtStepT"></b><button type="button" id="rtStepSkip">Siguiente</button></div><strong id="rtStepLeft"></strong><span class="rt-step-bar"><i id="rtStepBar"></i></span><small id="rtStepNext"></small></div>';
// Toda la pantalla en pista: números grandes y el botón Vuelta.
export function trackHtml(rec, back) {
  const cell = (label, id, v = '–') => `<div><small>${label}</small><b id="${id}">${v}</b></div>`;
  return `<div class="rt-pista">
    <div class="rt-pista-top">${back}<span class="rt-state" id="rtState"></span>${voiceHtml()}</div>
    ${rec.engine.workout ? stepHtml() : '<div class="rt-pista-lap"><small>Esta vuelta</small><strong id="rtLapNow">0:00</strong></div>'}
    <div class="rt-pista-grid">${cell('Vueltas', 'rtLaps', '0')}${cell('Última vuelta', 'rtLapLast')}${cell('Distancia', 'rtDist', '0 m')}
      <div id="rtPaceBox"><small id="rtPaceLbl">${usesPace('correr') ? 'Ritmo' : 'Velocidad'}</small><b id="rtPace">–</b></div>${cell('Tiempo total', 'rtTime', '0:00')}</div>
    <button type="button" class="rt-lap-btn" id="rtLap"><b id="rtLapT">Vuelta</b><span id="rtLapM"></span></button>
    <div class="rt-live-btns" id="rtBtns"></div>
    <p class="rt-err" id="rtErr" hidden></p>
  </div>`;
}
export function bindRun(root, rec, { confirmSheet }) {
  bindVoiceButton(root, voiceHere, setVoiceHere);
  const s = root.querySelector('#rtStepSkip');
  if (s) s.onclick = () => {
    if (rec.state !== 'recording' || !rec.engine.step) return;
    if (isOpen(rec.engine.step.goal)) { skip(rec); paintRun(root, rec); } else confirmSheet('¿Pasar a lo que sigue?', 'Este paso queda por la mitad.', 'Pasar', () => { skip(rec); paintRun(root, rec); });
  };
  const l = root.querySelector('#rtLap');
  if (l) l.onclick = () => { navigator.vibrate?.(30); lap(rec); paintRun(root, rec); };
}
export function paintRun(root, rec) {
  const r = rec.engine;
  if (!r) return;
  const e = rec.elapsed(), $ = id => root.querySelector('#' + id), set = (id, v) => { const x = $(id); if (x && x.textContent !== v) x.textContent = v; };
  if ($('rtStep')) {
    const s = r.step, left = r.left(e), box = $('rtStep');
    box.style.setProperty('--c', s ? KIND_COLOR[s.kind] : 'var(--accent)');
    box.classList.toggle('open', !!s && isOpen(s.goal));
    set('rtStepT', s ? stepTitle(s) : 'Carrera terminada');
    $('rtStepSkip').hidden = !s; $('rtStepSkip').disabled = rec.state !== 'recording';
    $('rtStepLeft').hidden = !s;
    set('rtStepLeft', !s ? '' : left?.s != null ? fmtDuration(Math.ceil(left.s)) : left?.m != null
      ? (r.track ? (left.m > 5 ? `≈ ${fmtMeters(Math.round(left.m / 10) * 10)}` : 'Marcá la vuelta') : fmtMeters(left.m)) : fmtDuration(Math.floor(r.stepTime(e))));
    $('rtStepBar').parentElement.hidden = !s || isOpen(s.goal);
    $('rtStepBar').style.width = `${r.progress(e) * 100}%`;
    set('rtStepNext', !s ? 'Tocá Terminar para guardarla, o seguí corriendo.' : r.next ? `Sigue: ${stepTitle(r.next)}${isOpen(r.next.goal) ? '' : ', ' + goalText(r.next.goal)}` : 'Es lo último');
  }
  if (r.track) {
    set('rtLapNow', fmtDuration(Math.floor(r.lapTime(e))));
    set('rtLaps', String(r.lapCount));
    set('rtLapLast', r.lastLap != null ? fmtDuration(r.lastLap) : '–');
    set('rtDist', fmtKm(r.distance));
    set('rtPace', fmtPaceOrSpeed(r.distance, e, 'correr'));
    set('rtLapT', r.lapLabel); set('rtLapM', `+${fmtMeters(r.lapLength)}`);
    if ($('rtLap')) $('rtLap').disabled = rec.state !== 'recording';
  }
}

// ---------- Guardar ----------
// record: lo que devolvió engine.finish(). En pista valen las vueltas, no la línea
// del GPS: queda solo el lugar (si se supo). null si no hay nada para guardar.
export function withRun(route, rec, name, record, total) {
  setPrefs({ id: '' });                                      // la próxima empieza de cero
  if (!record) return route;
  if (!record.lapM) { if (route && record.laps.length) route.run = record; return route; }
  const at = route?.segments?.flat()[0] || (rec.last ? [rec.last.lat, rec.last.lon] : null), now = Date.now(), distance = runDistance(record);
  const waypoints = route?.waypoints || rec.waypoints || [];
  if (distance < 20 && total < 60 && !waypoints.length) return null;
  const startedAt = route?.startedAt || rec.startedAt;
  return {
    id: rec.id, name, sport: 'correr', source: 'recorded', startedAt, createdAt: now, waypoints, synced: false, run: record,
    segments: at ? [[[at[0], at[1], null, startedAt], [at[0], at[1], null, now]]] : [],
    stats: { distance, movingTime: Math.min(total, runMoving(record)) || total, totalTime: total, gain: 0, loss: 0, maxEle: null, minEle: null },
  };
}

// ---------- Guardada ----------
export function lapsHtml(route) {
  const run = route.run;
  if (!run?.laps?.length) return '';
  const speed = l => l.s > 0 ? l.m / l.s : 0, top = Math.max(...run.laps.map(speed)) || 1, series = run.laps.some(l => l.kind === 'work'), f = runFast(run);
  const pace = (m, s) => { const x = Math.round(s / (m / 1000)); return m >= 50 && x < 6000 ? `${Math.floor(x / 60)}:${String(x % 60).padStart(2, '0')} /km` : '–'; };
  return `<section><div class="rt-sec-head"><h3 class="rt-h3">${series ? esc(run.name || 'Series') : run.lapM ? 'Vueltas' : 'Kilómetros'}</h3>${run.lapM ? `<small class="rt-muted">Pista de ${fmtMeters(run.lapM)}</small>` : ''}</div>
    ${f ? `<p class="rt-run-sum">Las ${f.count} rápidas: ${fmtDuration(f.s)} de promedio, a ${pace(f.m, f.s)}</p>` : ''}
    <div class="rt-laps">${run.laps.map(l => `<div class="${l.kind === 'work' || !series ? 'on' : ''}" style="--c:${KIND_COLOR[l.kind] || 'var(--accent)'}"><span>${lapTitle(l)}</span><i><u style="width:${(speed(l) / top * 100).toFixed(1)}%"></u></i><small>${fmtMeters(l.m)}</small><b>${fmtDuration(l.s)}</b></div>`).join('')}</div></section>`;
}
