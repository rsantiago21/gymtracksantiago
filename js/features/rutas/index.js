// =========================================================
// js/features/rutas/index.js
// Rutas: un modo aparte dentro de GymTrack (como otra app adentro).
// Pantallas: Mis rutas · Grabar · Ver ruta. Importar y exportar GPX.
// En la web es una vista previa de las pantallas y de la parte de Supabase;
// la grabación de verdad va en la app de iPhone (ver el plan de Rutas).
// =========================================================
import { esc } from '../../core/utils.js';
import { SPORTS, sportOf, routeStats, bounds, fmtKm, fmtDuration, fmtPaceOrSpeed, fmtM, distM } from './geo.js';
import { parseGpx, buildGpx, WPT_TYPES, wptType } from './gpx.js';
import { listRoutes, getRoute, saveRoute, deleteRoute, loadDraft } from './store.js';
import { pushRoute, pullRoutes, deleteRemote, loadFull, syncState } from './sync.js';
import { createMap, showRoutes, showRoute, setWaypoints, setMe, fit } from './map.js';
import { createRecorder, MAX_ACC } from './recorder.js';

let root = null;
let map = null;
let rec = null;
let routes = [];
let screen = 'home';
let follow = true;

const ICON = {
  back: '<path d="M15 18l-6-6 6-6"/>',
  upload: '<path d="M12 16V4M12 4l-5 5M12 4l5 5"/><path d="M4 16v3a1 1 0 001 1h14a1 1 0 001-1v-3"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
  pin: '<path d="M12 21s-7-6.2-7-11.5a7 7 0 0114 0C19 14.8 12 21 12 21z"/><circle cx="12" cy="9.5" r="2.5"/>',
  pause: '<path d="M9 5v14M15 5v14"/>',
  play: '<path d="M7 5l12 7-12 7z"/>',
  stop: '<rect x="6" y="6" width="12" height="12" rx="2"/>',
  share: '<path d="M12 3v12M12 3l-4 4M12 3l4 4"/><path d="M5 12v7a1 1 0 001 1h12a1 1 0 001-1v-7"/>',
  trash: '<path d="M4 7h16M10 11v6M14 11v6M6 7l1 13h10l1-13M9 7V4h6v3"/>',
  target: '<circle cx="12" cy="12" r="7"/><circle cx="12" cy="12" r="2"/><path d="M12 2v3M12 19v3M2 12h3M19 12h3"/>',
};
const ico = (n, s = 20) => `<svg viewBox="0 0 24 24" width="${s}" height="${s}" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${ICON[n]}</svg>`;

// ---------- Abrir y cerrar el modo ----------
export async function openRutas() {
  ensureCss();
  if (!root) {
    root = document.createElement('div');
    root.id = 'rutasMode';
    root.className = 'rt';
    document.body.appendChild(root);
  }
  root.classList.remove('hidden');
  document.documentElement.classList.add('rt-open');
  history.pushState({ rutas: true }, '');
  // Si quedó una grabación a medias, volver a ella.
  const draft = await loadDraft().catch(() => null);
  if (!rec && draft && draft.segments?.flat().length) {
    rec = createRecorder({ sport: draft.sport, onUpdate: renderLive });
    rec.restore(draft);
    rec.watch();
    return showRecord();
  }
  if (rec) return showRecord();
  showHome();
}

export function closeRutas() {
  if (!root) return;
  root.classList.add('hidden');
  document.documentElement.classList.remove('rt-open');
  destroyMap();
}

window.addEventListener('popstate', () => {
  if (root && !root.classList.contains('hidden')) {
    if (screen === 'detail') showHome(); else closeRutas();
  }
});

function ensureCss() {
  if (document.querySelector('link[data-rutas-css]')) return;
  const l = document.createElement('link');
  l.rel = 'stylesheet';
  l.href = new URL('./rutas.css', import.meta.url).href;
  l.dataset.rutasCss = '1';
  document.head.appendChild(l);
}

function destroyMap() { try { map?.remove(); } catch {} map = null; }

async function mountMap(el, opts) {
  destroyMap();
  try {
    map = await createMap(el, opts);
    return map;
  } catch {
    el.innerHTML = '<div class="rt-nomap">El mapa no cargó (¿sin señal?). La ruta y los números siguen funcionando.</div>';
    return null;
  }
}

function header(title, { back = 'gym' } = {}) {
  const label = back === 'gym' ? 'GymTrack' : 'Rutas';
  return `<header class="rt-head">
    <button type="button" class="rt-back" data-back="${back}">${ico('back')}<span>${label}</span></button>
    <h1>${esc(title)}</h1>
    <span class="rt-head-sp"></span>
  </header>`;
}
function bindBack() {
  // Las dos vuelven con el historial (también funciona el gesto de atrás).
  root.querySelectorAll('[data-back]').forEach(b => b.onclick = () => history.back());
}

// ---------- Mis rutas ----------
async function showHome() {
  screen = 'home';
  routes = await listRoutes().catch(() => []);
  root.innerHTML = `
    ${header('Rutas')}
    <div class="rt-map rt-map-home" id="rtMap"></div>
    <div class="rt-body">
      <div class="rt-actions">
        <button type="button" class="secondary" id="rtImport">${ico('upload')} Importar GPX</button>
        <button type="button" class="primary" id="rtNew">${ico('plus')} Nueva ruta</button>
      </div>
      <input type="file" id="rtFile" accept=".gpx,application/gpx+xml,application/xml,text/xml" hidden>
      <div class="rt-sync" id="rtSync" hidden></div>
      <div class="rt-filter" id="rtFilter">
        <button type="button" class="on" data-sport="">Todas</button>
        ${Object.entries(SPORTS).map(([k, s]) => `<button type="button" data-sport="${k}">${s.label}</button>`).join('')}
      </div>
      <div class="rt-list" id="rtList"></div>
      <p class="rt-note">Vista previa web: sirve para ver las pantallas y probar guardar en tu cuenta. La grabación con pantalla apagada y los mapas sin señal van en la app de iPhone.</p>
    </div>`;
  bindBack();
  root.querySelector('#rtImport').onclick = () => root.querySelector('#rtFile').click();
  root.querySelector('#rtFile').onchange = e => importFiles(e.target.files);
  root.querySelector('#rtNew').onclick = () => startNew();
  let filter = '';
  root.querySelectorAll('#rtFilter button').forEach(b => b.onclick = () => {
    filter = b.dataset.sport;
    root.querySelectorAll('#rtFilter button').forEach(x => x.classList.toggle('on', x === b));
    paintList(filter);
  });
  paintList('');
  paintSync();

  const m = await mountMap(root.querySelector('#rtMap'));
  if (m && screen === 'home') {
    paintHomeMap(filter);
  }
  // Rutas de la cuenta que no están en este teléfono
  const added = await pullRoutes(new Set(routes.map(r => r.id)));
  // Subir las que quedaron pendientes
  for (const r of routes.filter(r => !r.synced && !r.light)) await pushRoute(r);
  if (screen !== 'home') return;
  if (added.length) routes = await listRoutes().catch(() => routes);
  paintList(filter);
  paintSync();
  if (map) paintHomeMap(filter);
}

function paintHomeMap(filter) {
  if (!map) return;
  const shown = routes.filter(r => !filter || r.sport === filter);
  showRoutes(map, shown, id => openDetail(id));
  let bb = null;
  shown.forEach(r => {
    const b = bounds(r.segments, r.waypoints);
    if (!b) return;
    bb = bb ? [[Math.min(bb[0][0], b[0][0]), Math.min(bb[0][1], b[0][1])], [Math.max(bb[1][0], b[1][0]), Math.max(bb[1][1], b[1][1])]] : b;
  });
  if (bb) fit(map, bb, { padding: 30, maxZoom: 14 });
}

function paintSync() {
  const el = root.querySelector('#rtSync');
  if (!el) return;
  const show = ['missing', 'offline', 'error'].includes(syncState.status);
  el.hidden = !show;
  el.textContent = show ? syncState.message : '';
  el.className = 'rt-sync ' + syncState.status;
}

function paintList(filter) {
  const list = root.querySelector('#rtList');
  if (!list) return;
  const shown = routes.filter(r => !filter || r.sport === filter);
  if (!shown.length) {
    list.innerHTML = `<div class="rt-empty">${routes.length ? 'No hay rutas de este deporte.' : 'Todavía no hay rutas. Importá un GPX de Wikiloc, Strava o Garmin, o grabá una nueva.'}</div>`;
    return;
  }
  list.innerHTML = shown.map(r => {
    const st = r.stats || routeStats(r.segments);
    const date = r.startedAt || r.createdAt;
    return `<button type="button" class="rt-card" data-id="${esc(r.id)}">
      <div class="rt-card-top">
        <b>${esc(r.name || 'Ruta')}</b>
        <span class="rt-chip">${esc(sportOf(r.sport).label)}</span>
      </div>
      <div class="rt-card-sub">${date ? new Date(date).toLocaleDateString('es-CR', { day: 'numeric', month: 'short', year: 'numeric' }) : ''}${r.source === 'imported' ? ' · importada' : ''}${r.synced ? '' : ' · solo en este teléfono'}</div>
      <div class="rt-card-stats">
        <span><b>${fmtKm(st.distance)}</b></span>
        <span>${st.movingTime ? fmtDuration(st.movingTime) : '–'}</span>
        <span>↑ ${fmtM(st.gain)}</span>
        ${(r.waypoints || []).length ? `<span>${r.waypoints.length} puntos</span>` : ''}
      </div>
    </button>`;
  }).join('');
  list.querySelectorAll('.rt-card').forEach(c => c.onclick = () => openDetail(c.dataset.id));
}

// ---------- Importar GPX ----------
async function importFiles(files) {
  let last = null;
  for (const f of files || []) {
    try {
      const text = await f.text();
      const g = parseGpx(text);
      const flat = g.segments.flat();
      const hint = (g.typeHint || '').toLowerCase();
      const sport = /run|correr|trail_run/.test(hint) ? 'correr'
        : /bik|cycl|bici|ride/.test(hint) ? 'bici'
        : /walk|camin/.test(hint) ? 'caminata' : 'senderismo';
      const route = {
        id: crypto.randomUUID(),
        name: g.name || f.name.replace(/\.gpx$/i, ''),
        sport, source: 'imported',
        startedAt: flat.find(p => p[3] != null)?.[3] || null,
        createdAt: Date.now(),
        segments: g.segments,
        waypoints: g.waypoints,
        synced: false,
      };
      route.stats = routeStats(route.segments);
      await saveRoute(route);
      await pushRoute(route);
      last = route;
    } catch (e) {
      alertSheet('No se pudo importar', `${esc(f.name)}: ${esc(e.message || e)}`);
    }
  }
  if (last) openDetail(last.id);
}

// ---------- Ver una ruta ----------
async function openDetail(id) {
  let route = await getRoute(id);
  if (!route) return showHome();
  if (screen !== 'detail') history.pushState({ rutas: 'detail' }, '');
  screen = 'detail';
  if (route.light) route = await loadFull(route);
  const st = route.stats || routeStats(route.segments);
  root.innerHTML = `
    ${header(route.name || 'Ruta', { back: 'home' })}
    <div class="rt-map rt-map-detail" id="rtMap"></div>
    <div class="rt-body">
      <div class="rt-title-row">
        <button type="button" class="rt-name" id="rtRename">${esc(route.name || 'Ruta')} <small>editar</small></button>
        <span class="rt-chip">${esc(sportOf(route.sport).label)}</span>
      </div>
      <div class="rt-stats">
        <div><small>Distancia</small><b>${fmtKm(st.distance)}</b></div>
        <div><small>En movimiento</small><b>${st.movingTime ? fmtDuration(st.movingTime) : '–'}</b></div>
        <div><small>${sportOf(route.sport).pace ? 'Ritmo' : 'Velocidad'}</small><b>${st.movingTime ? fmtPaceOrSpeed(st.distance, st.movingTime, route.sport) : '–'}</b></div>
        <div><small>Subida</small><b>${fmtM(st.gain)}</b></div>
        <div><small>Bajada</small><b>${fmtM(st.loss)}</b></div>
        <div><small>Altura máx.</small><b>${fmtM(st.maxEle)}</b></div>
      </div>
      ${profileSvg(route)}
      ${(route.waypoints || []).length ? `<h3 class="rt-h3">Puntos</h3><div class="rt-wlist">${route.waypoints.map(w => {
        const t = wptType(w.type);
        return `<div class="rt-witem"><span class="rt-wdot" style="--c:${t.color}">${t.letter}</span><div><b>${esc(w.name || t.label)}</b>${w.desc ? `<small>${esc(w.desc)}</small>` : ''}</div></div>`;
      }).join('')}</div>` : ''}
      <div class="rt-actions">
        <button type="button" class="secondary" id="rtExport">${ico('share')} Exportar GPX</button>
        <button type="button" class="secondary rt-danger" id="rtDelete">${ico('trash')} Borrar</button>
      </div>
      <p class="rt-note">${route.synced ? 'Guardada en tu cuenta.' : 'Solo en este teléfono por ahora.'}${route.light ? ' Línea simplificada: no se pudo bajar el archivo completo.' : ''}</p>
    </div>`;
  bindBack();
  root.querySelector('#rtRename').onclick = () => renameSheet(route);
  root.querySelector('#rtExport').onclick = () => exportSheet(route);
  root.querySelector('#rtDelete').onclick = () => confirmSheet('¿Borrar esta ruta?', 'Se borra de este teléfono y de tu cuenta.', 'Borrar', async () => {
    await deleteRoute(route.id);
    await deleteRemote(route);
    history.back();
  });
  const m = await mountMap(root.querySelector('#rtMap'));
  if (m && screen === 'detail') {
    showRoute(m, route);
    fit(m, bounds(route.segments, route.waypoints));
  }
}

// Perfil de altura (SVG simple)
function profileSvg(route) {
  const pts = route.segments.flat().filter(p => p[2] != null);
  if (pts.length < 2) return '';
  let d = 0;
  const xy = [[0, pts[0][2]]];
  for (let i = 1; i < pts.length; i++) { d += distM(pts[i - 1], pts[i]); xy.push([d, pts[i][2]]); }
  const W = 320, H = 90;
  const minE = Math.min(...xy.map(p => p[1])), maxE = Math.max(...xy.map(p => p[1]));
  const span = Math.max(10, maxE - minE);
  const step = Math.max(1, Math.floor(xy.length / 300));
  const pathPts = xy.filter((_, i) => i % step === 0 || i === xy.length - 1)
    .map(([x, e]) => `${(x / (d || 1) * W).toFixed(1)},${(H - 6 - (e - minE) / span * (H - 16)).toFixed(1)}`);
  return `<div class="rt-profile">
    <div class="rt-profile-lbl"><span>${Math.round(maxE)} m</span><span>${fmtKm(d)}</span></div>
    <svg viewBox="0 0 ${W} ${H}" preserveAspectRatio="none" aria-label="Perfil de altura">
      <path d="M0,${H} L${pathPts.join(' L')} L${W},${H} Z" class="rt-profile-fill"/>
      <path d="M${pathPts.join(' L')}" class="rt-profile-line"/>
    </svg>
    <div class="rt-profile-lbl"><span>${Math.round(minE)} m</span><span></span></div>
  </div>`;
}

// ---------- Grabar ----------
function startNew() {
  sheet(`<h3>Nueva ruta</h3>
    <p class="rt-muted">Elegí el deporte. Esperá a que diga "GPS listo" antes de empezar.</p>
    <div class="rt-sports">${Object.entries(SPORTS).map(([k, s]) => `<button type="button" data-sport="${k}">${s.label}</button>`).join('')}</div>
    <button type="button" class="secondary rt-wide" data-close>Cancelar</button>`, el => {
    el.querySelectorAll('[data-sport]').forEach(b => b.onclick = () => {
      closeSheet();
      rec = createRecorder({ sport: b.dataset.sport, onUpdate: renderLive });
      rec.watch();
      showRecord();
    });
  });
}

async function showRecord() {
  screen = 'record';
  root.innerHTML = `
    <div class="rt-map rt-map-full" id="rtMap"></div>
    <button type="button" class="rt-back rt-back-float" data-back="gym">${ico('back')}<span>GymTrack</span></button>
    <button type="button" class="rt-follow on" id="rtFollow" aria-label="Seguir mi posición">${ico('target')}</button>
    <div class="rt-live">
      <div class="rt-live-top">
        <span class="rt-acc" id="rtAcc">Buscando GPS…</span>
        <span class="rt-chip">${esc(sportOf(rec.sport).label)}</span>
        <span class="rt-state" id="rtState"></span>
      </div>
      <div class="rt-live-grid">
        <div><small>Tiempo</small><b id="rtTime">0:00</b></div>
        <div><small>Distancia</small><b id="rtDist">0 m</b></div>
        <div><small id="rtPaceLbl">${sportOf(rec.sport).pace ? 'Ritmo' : 'Velocidad'}</small><b id="rtPace">–</b></div>
        <div><small>Subida</small><b id="rtGain">0 m</b></div>
      </div>
      <div class="rt-live-btns" id="rtBtns"></div>
      <p class="rt-err" id="rtErr" hidden></p>
    </div>`;
  bindBack();
  root.querySelector('#rtFollow').onclick = e => { follow = !follow; e.currentTarget.classList.toggle('on', follow); renderLive(rec); };
  paintButtons();
  renderLive(rec);
  renderLive._nW = -1;
  const m = await mountMap(root.querySelector('#rtMap'), { zoom: 15, ...(rec.last ? { center: [rec.last.lon, rec.last.lat] } : {}) });
  if (m && screen === 'record') {
    m.on('dragstart', () => { follow = false; root.querySelector('#rtFollow')?.classList.remove('on'); });
    renderLive(rec);
  }
  clearInterval(showRecord._t);
  showRecord._t = setInterval(() => { if (screen === 'record') renderClock(); }, 1000);
}

function paintButtons() {
  const el = root.querySelector('#rtBtns');
  if (!el) return;
  if (rec.state === 'idle') {
    el.innerHTML = `<button type="button" class="primary rt-big" id="rtStart">${ico('play')} Empezar</button>
      <button type="button" class="secondary" id="rtCancel">Cancelar</button>`;
    el.querySelector('#rtStart').onclick = () => { rec.start(); paintButtons(); };
    el.querySelector('#rtCancel').onclick = () => { rec.stop(); rec = null; showHome(); };
    return;
  }
  const paused = rec.state === 'paused';
  el.innerHTML = `
    <button type="button" class="secondary" id="rtPoint">${ico('pin')} Punto</button>
    <button type="button" class="primary rt-big" id="rtPause">${paused ? ico('play') + ' Seguir' : ico('pause') + ' Pausar'}</button>
    <button type="button" class="secondary" id="rtStop">${ico('stop')} Terminar</button>`;
  el.querySelector('#rtPause').onclick = () => { paused ? rec.resume() : rec.pause(); paintButtons(); };
  el.querySelector('#rtPoint').onclick = () => waypointSheet();
  el.querySelector('#rtStop').onclick = () => finishSheet();
}

function renderClock() {
  if (!rec || !root) return;
  const t = root.querySelector('#rtTime');
  if (t) t.textContent = fmtDuration(rec.stats.movingTime);
}

function renderLive(r) {
  if (!r || screen !== 'record' || !root) return;
  const st = r.stats;
  const set = (id, v) => { const el = root.querySelector('#' + id); if (el) el.textContent = v; };
  set('rtDist', fmtKm(st.distance));
  set('rtPace', st.movingTime > 5 ? fmtPaceOrSpeed(st.distance, st.movingTime, r.sport) : '–');
  set('rtGain', fmtM(st.gain));
  renderClock();
  const acc = root.querySelector('#rtAcc');
  if (acc) {
    if (r.last) {
      const a = Math.round(r.last.acc);
      acc.textContent = a <= MAX_ACC ? `GPS listo ±${a} m` : `GPS débil ±${a} m`;
      acc.className = 'rt-acc ' + (a < 10 ? 'good' : a <= MAX_ACC ? 'ok' : 'bad');
    } else acc.textContent = 'Buscando GPS…';
  }
  set('rtState', r.state === 'paused' ? 'En pausa' : r.autoPaused ? 'Auto-pausa' : r.state === 'recording' ? 'Grabando' : '');
  const err = root.querySelector('#rtErr');
  if (err) { err.hidden = !r.error; err.textContent = r.error || ''; }
  if (map) {
    const nW = r.waypoints.length;
    showRoute(map, { segments: r.segments.filter(s => s.length), waypoints: r.waypoints }, { color: '#ff9f4a', waypoints: nW !== renderLive._nW });
    renderLive._nW = nW;
    if (r.last) {
      setMe(map, r.last);
      if (follow) map.easeTo({ center: [r.last.lon, r.last.lat], duration: 400 });
    }
  }
}

function waypointSheet() {
  if (!rec.last) { alertSheet('Sin GPS', 'Todavía no hay posición para marcar el punto.'); return; }
  let type = 'otro';
  sheet(`<h3>Nuevo punto</h3>
    <p class="rt-muted">Se marca donde estás ahora (±${Math.round(rec.last.acc)} m).</p>
    <div class="rt-types">${Object.entries(WPT_TYPES).map(([k, t]) => `<button type="button" data-type="${k}" style="--c:${t.color}"><span class="rt-wdot">${t.letter}</span>${t.label}</button>`).join('')}</div>
    <input class="input" id="rtWName" maxlength="60" placeholder="Nombre (ej. árbol grande)" autocomplete="off">
    <textarea class="input" id="rtWDesc" maxlength="300" rows="2" placeholder="Nota (opcional)"></textarea>
    <div class="rt-actions"><button type="button" class="secondary" data-close>Cancelar</button><button type="button" class="primary" id="rtWSave">Guardar punto</button></div>`, el => {
    const btns = el.querySelectorAll('[data-type]');
    const pick = k => { type = k; btns.forEach(b => b.classList.toggle('on', b.dataset.type === k)); };
    btns.forEach(b => b.onclick = () => pick(b.dataset.type));
    pick('otro');
    el.querySelector('#rtWSave').onclick = () => {
      rec.addWaypoint({ type, name: el.querySelector('#rtWName').value.trim(), desc: el.querySelector('#rtWDesc').value.trim() });
      closeSheet();
    };
  });
}

function finishSheet() {
  const wasRecording = rec.state === 'recording';
  if (wasRecording) { rec.pause(); paintButtons(); }
  const def = `${sportOf(rec.sport).label} ${new Date(rec.startedAt || Date.now()).toLocaleDateString('es-CR', { day: 'numeric', month: 'short' })}`;
  sheet(`<h3>Terminar ruta</h3>
    <p class="rt-muted">${fmtKm(rec.stats.distance)} · ${fmtDuration(rec.stats.movingTime)} · ↑ ${fmtM(rec.stats.gain)}</p>
    <input class="input" id="rtName" maxlength="120" value="${esc(def)}" autocomplete="off">
    <div class="rt-actions">
      <button type="button" class="secondary" id="rtBackRec">Seguir grabando</button>
      <button type="button" class="primary" id="rtSave">Guardar</button>
    </div>
    <button type="button" class="textbtn rt-wide rt-danger" id="rtDiscard">Descartar ruta</button>`, el => {
    el.querySelector('#rtBackRec').onclick = () => { closeSheet(); if (wasRecording) { rec.resume(); paintButtons(); } };
    el.querySelector('#rtSave').onclick = async () => {
      rec.stop();
      const route = {
        id: rec.id, name: el.querySelector('#rtName').value.trim() || def, sport: rec.sport, source: 'recorded',
        startedAt: rec.startedAt, createdAt: Date.now(), segments: rec.segments, waypoints: rec.waypoints,
        stats: rec.stats, synced: false,
      };
      rec = null;
      closeSheet();
      if (!route.segments.length && !route.waypoints.length) { showHome(); return; }
      await saveRoute(route);
      pushRoute(route);
      screen = 'home';
      openDetail(route.id);
    };
    el.querySelector('#rtDiscard').onclick = () => confirmSheet('¿Descartar la ruta?', 'No se guarda nada de esta grabación.', 'Descartar', () => {
      rec.stop(); rec = null; showHome();
    });
  });
}

// ---------- Exportar ----------
function exportSheet(route) {
  sheet(`<h3>Exportar GPX</h3>
    <p class="rt-muted">El archivo se abre en Wikiloc (Subir ruta), Strava o Garmin.</p>
    <label class="rt-check"><input type="checkbox" id="rtTrim"> Ocultar inicio y fin (200 m)</label>
    <div class="rt-actions"><button type="button" class="secondary" data-close>Cancelar</button><button type="button" class="primary" id="rtDoExport">${ico('share')} Exportar</button></div>`, el => {
    el.querySelector('#rtDoExport').onclick = async () => {
      const gpx = buildGpx(route, { trimEndsM: el.querySelector('#rtTrim').checked ? 200 : 0 });
      const name = (route.name || 'ruta').replace(/[^\p{L}\p{N} _-]+/gu, '').trim().replace(/\s+/g, '-') || 'ruta';
      const file = new File([gpx], `${name}.gpx`, { type: 'application/gpx+xml' });
      closeSheet();
      try {
        if (navigator.canShare?.({ files: [file] })) { await navigator.share({ files: [file], title: route.name }); return; }
      } catch (e) { if (e?.name === 'AbortError') return; }
      const a = document.createElement('a');
      a.href = URL.createObjectURL(file);
      a.download = file.name;
      document.body.appendChild(a);
      a.click();
      setTimeout(() => { URL.revokeObjectURL(a.href); a.remove(); }, 2000);
    };
  });
}

function renameSheet(route) {
  sheet(`<h3>Nombre de la ruta</h3>
    <input class="input" id="rtNewName" maxlength="120" value="${esc(route.name || '')}" autocomplete="off">
    <div class="rt-sports">${Object.entries(SPORTS).map(([k, s]) => `<button type="button" data-sport="${k}" class="${route.sport === k ? 'on' : ''}">${s.label}</button>`).join('')}</div>
    <div class="rt-actions"><button type="button" class="secondary" data-close>Cancelar</button><button type="button" class="primary" id="rtRenameOk">Guardar</button></div>`, el => {
    let sport = route.sport;
    el.querySelectorAll('[data-sport]').forEach(b => b.onclick = () => {
      sport = b.dataset.sport;
      el.querySelectorAll('[data-sport]').forEach(x => x.classList.toggle('on', x === b));
    });
    el.querySelector('#rtRenameOk').onclick = async () => {
      route.name = el.querySelector('#rtNewName').value.trim() || route.name;
      route.sport = sport;
      route.synced = false;
      await saveRoute(route);
      closeSheet();
      pushRoute(route);
      screen = 'detail';
      openDetail(route.id);
    };
  });
}

// ---------- Hojas (ventanitas) propias del modo ----------
function sheet(html, bind) {
  closeSheet();
  const el = document.createElement('div');
  el.className = 'rt-sheet';
  el.innerHTML = `<div class="rt-sheet-bg" data-close></div><div class="rt-sheet-panel">${html}</div>`;
  root.appendChild(el);
  el.querySelectorAll('[data-close]').forEach(b => b.onclick = closeSheet);
  bind && bind(el);
}
function closeSheet() { root?.querySelectorAll('.rt-sheet').forEach(s => s.remove()); }
function alertSheet(title, body) {
  sheet(`<h3>${esc(title)}</h3><p class="rt-muted">${body}</p><button type="button" class="primary rt-wide" data-close>Ok</button>`);
}
function confirmSheet(title, body, okLabel, onOk) {
  sheet(`<h3>${esc(title)}</h3><p class="rt-muted">${esc(body)}</p>
    <div class="rt-actions"><button type="button" class="secondary" data-close>Cancelar</button><button type="button" class="primary rt-danger-bg" id="rtOk">${esc(okLabel)}</button></div>`, el => {
    el.querySelector('#rtOk').onclick = () => { closeSheet(); onOk(); };
  });
}
