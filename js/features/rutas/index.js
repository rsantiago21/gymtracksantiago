// =========================================================
// js/features/rutas/index.js
// Rutas: un modo aparte dentro de GymTrack (como otra app adentro).
// Pantallas: Mis rutas · Grabar · Ver ruta · Mapas sin señal.
// Importa GPX, KML y FIT; exporta GPX.
// En la web es una vista previa de las pantallas y de la parte de Supabase;
// la grabación de verdad va en la app de iPhone (ver el plan de Rutas).
// =========================================================
import { esc } from '../../core/utils.js';
import { IS_NATIVE, nativeCall } from '../../core/native.js';
import { SPORTS, sportOf, routeStats, bounds, simplify, fmtKm, fmtDuration, fmtPaceOrSpeed, fmtM, distM, usesPace, togglePace } from './geo.js';
import { buildGpx, WPT_TYPES, wptType } from './gpx.js';
import { parseRouteFile, parseRouteBuffer, ACCEPT } from './import.js';
import { listRoutes, getRoute, saveRoute, deleteRoute, loadDraft, savePhoto, getPhoto, deletePhoto, shrinkPhoto } from './store.js';
import { pushRoute, pullRoutes, deleteRemote, loadFull, loadPhoto, syncState } from './sync.js';
import { createMap, showRoutes, showRoute, showGuide, setMe, fit, addLayerToggle, hasElevation, slopeSummary, SLOPE_CLASSES, clearScreen } from './map.js';
import { DEMO_ID, demoRoute, demoVisible, setDemoVisible } from './demo.js';
import { createRecorder, nativeRecordingState, MAX_ACC } from './recorder.js';

let root = null;
let map = null;
let rec = null;
let routes = [];
let screen = 'home';
let follow = true;
let guide = null;          // ruta que se está siguiendo: { route, thresholdM, seconds }
const photoIds = new Set(); // puntos de la grabación actual que tienen foto

const ICON = {
  back: '<path d="M15 18l-6-6 6-6"/>',
  upload: '<path d="M12 16V4M12 4l-5 5M12 4l5 5"/><path d="M4 16v3a1 1 0 001 1h14a1 1 0 001-1v-3"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
  list: '<path d="M8 6h12M8 12h12M8 18h12"/><path d="M4 6h.01M4 12h.01M4 18h.01"/>',
  pin: '<path d="M12 21s-7-6.2-7-11.5a7 7 0 0114 0C19 14.8 12 21 12 21z"/><circle cx="12" cy="9.5" r="2.5"/>',
  pause: '<path d="M9 5v14M15 5v14"/>',
  play: '<path d="M7 5l12 7-12 7z"/>',
  stop: '<rect x="6" y="6" width="12" height="12" rx="2"/>',
  share: '<path d="M12 3v12M12 3l-4 4M12 3l4 4"/><path d="M5 12v7a1 1 0 001 1h12a1 1 0 001-1v-7"/>',
  trash: '<path d="M4 7h16M10 11v6M14 11v6M6 7l1 13h10l1-13M9 7V4h6v3"/>',
  target: '<circle cx="12" cy="12" r="7"/><circle cx="12" cy="12" r="2"/><path d="M12 2v3M12 19v3M2 12h3M19 12h3"/>',
  download: '<path d="M12 4v12M12 16l-5-5M12 16l5-5"/><path d="M4 20h16"/>',
  camera: '<path d="M4 8h3l2-3h6l2 3h3v11H4z"/><circle cx="12" cy="13" r="3.5"/>',
  nav: '<path d="M12 2l7 19-7-4-7 4z"/>',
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
  paintAway();
  // Si quedó una grabación a medias, volver a ella.
  const nst = await nativeRecordingState();
  if (!rec && nst) {
    rec = createRecorder({ sport: nst.sport, onUpdate: renderLive, resume: true });
    rec.watch();
    return showRecord();
  }
  const draft = IS_NATIVE ? null : await loadDraft().catch(() => null);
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
  clearTimeout(freeTimer);
  freeTimer = setTimeout(destroyMap, FREE_AFTER_MS);
  // En la pantalla de "listo" no hay nada grabado: al salir se suelta el GPS.
  if (rec && rec.state === 'idle') { rec.discard(); stopGuide(); rec = null; }
  paintAway();
}

// ---------- Barra "Ruta en curso" fuera de Rutas ----------
// La misma barrita del entreno en curso (estilos de gym-dock en style.css).
// Se ve en cualquier sección mientras una ruta graba o está en pausa, y al
// tocarla vuelve a la pantalla de grabar.
let awayEl = null;
let awayTimer = null;
const recActive = () => !!rec && (rec.state === 'recording' || rec.state === 'paused');
export function isRecordingRoute() { return recActive(); }
// Para js/core/offline.js: no aplicar una versión nueva mientras graba una ruta.
window.gtRouteBusy = recActive;

function paintAway() {
  clearTimeout(awayTimer); awayTimer = null;
  const show = recActive() && (!root || root.classList.contains('hidden'));
  if (!show) {
    awayEl?.classList.add('hidden');
    document.body.classList.remove('rt-away-on');
    return;
  }
  ensureCss();
  if (!awayEl) {
    awayEl = document.createElement('div');
    awayEl.className = 'gym-dock away rt-away-dock';
    awayEl.innerHTML = `<button type="button" class="dock-away" aria-label="Ruta en curso: volver a Rutas">
      <span class="dock-away-dot" aria-hidden="true"></span>
      <span class="dock-away-text"><b></b><small class="dock-away-sub"></small></span>
      <span class="dock-away-clock"></span>
      <span class="dock-away-go" aria-hidden="true">›</span>
    </button>`;
    awayEl.querySelector('button').onclick = () => { if (navigator.vibrate) navigator.vibrate(8); openRutas(); };
    document.body.appendChild(awayEl);
  }
  const paused = rec.state === 'paused';
  awayEl.classList.remove('hidden');
  awayEl.classList.toggle('paused', paused);
  document.body.classList.add('rt-away-on');
  const setT = (sel, v) => { const el = awayEl.querySelector(sel); if (el.textContent !== v) el.textContent = v; };
  setT('b', `${sportOf(rec.sport).label} · ${paused ? 'Pausado' : 'Grabando'}`);
  setT('.dock-away-sub', fmtKm(rec.stats.distance));
  const secs = Math.floor(rec.elapsed ? rec.elapsed() : rec.stats.movingTime);
  setT('.dock-away-clock', fmtDuration(secs));
  // Con el entreno abierto a la vez: encima de su panel, o arriba si el panel ocupa la pantalla.
  const gd = document.getElementById('gymDock');
  const gdOn = gd && !gd.classList.contains('hidden');
  const full = document.body.classList.contains('dock-full');
  awayEl.classList.toggle('top', !!(gdOn && full));
  awayEl.style.setProperty('--rt-lift', gdOn && !full ? `${gd.offsetHeight + 8}px` : '0px');
  const ms = (rec.elapsed ? rec.elapsed() : 0) * 1000;
  awayTimer = setTimeout(paintAway, paused ? 1000 : 1000 - (ms % 1000) + 20);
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

// Un solo mapa para todas las pantallas de Rutas: su caja (mapHost) se pasa
// de una pantalla a otra en lugar de rehacer el mapa. Al salir de Rutas se
// suelta después de un rato (memoria del iPhone), salvo que vuelvas antes.
let mapHost = null;
let freeTimer = null;
const FREE_AFTER_MS = 3 * 60 * 1000;
let screenListeners = [];
function screenOn(m, type, fn) { m.on(type, fn); screenListeners.push([type, fn]); }
function clearScreenListeners() {
  if (map) screenListeners.forEach(([t, f]) => { try { map.off(t, f); } catch {} });
  screenListeners = [];
}
function destroyMap() {
  clearTimeout(freeTimer); freeTimer = null;
  clearScreenListeners();
  try { map?.remove(); } catch {}
  map = null;
  mapHost?.remove(); mapHost = null;
}

let mapCreating = null;
async function mountMap(el, opts = {}, { toggleTop = false } = {}) {
  if (!el) return null;
  clearTimeout(freeTimer); freeTimer = null;
  clearScreenListeners();
  // Si el mapa todavía se está creando (cambio rápido de pantalla), esperar y reusarlo.
  if (!map && mapCreating) { await mapCreating; clearScreenListeners(); }
  if (map && mapHost) {
    // Reusar: pasar la caja a esta pantalla y limpiar lo de la anterior.
    el.appendChild(mapHost);
    clearScreen(map);
    addLayerToggle(map, { top: toggleTop });
    if (opts.center || opts.zoom != null) {
      try { map.jumpTo({ ...(opts.center ? { center: opts.center } : {}), ...(opts.zoom != null ? { zoom: opts.zoom } : {}) }); } catch {}
    }
    map.resize();
    requestAnimationFrame(() => { try { map?.resize(); } catch {} });
    return map;
  }
  mapHost = document.createElement('div');
  mapHost.className = 'rt-map-host';
  el.appendChild(mapHost);
  try {
    mapCreating = createMap(mapHost, opts);
    map = await mapCreating;
    mapCreating = null;
    addLayerToggle(map, { top: toggleTop });
    // Si mientras cargaba se cambió de pantalla, la caja ya está en la nueva.
    if (mapHost.isConnected) map.resize();
    return map;
  } catch {
    mapCreating = null;
    destroyMap();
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
// Cuándo pide confirmar el botón GymTrack: 'recording' (solo grabando o en pausa,
// lo que eligió Santiago) o 'always'.
const CONFIRM_LEAVE = 'recording';
function bindBack() {
  // Las dos vuelven con el historial (también funciona el gesto de atrás).
  root.querySelectorAll('[data-back]').forEach(b => b.onclick = () => {
    // Salir de Rutas con una ruta grabando o en pausa pide confirmar.
    if (b.dataset.back === 'gym' && (CONFIRM_LEAVE === 'always' || recActive())) {
      confirmSheet('¿Volver a GymTrack?', recActive()
        ? 'La ruta sigue grabando. La ves en la barra de abajo y con un toque volvés.'
        : 'Salís de Rutas.', 'Volver', () => history.back());
      return;
    }
    history.back();
  });
}

// ---------- Mis rutas ----------
// Pantalla de inicio de Rutas: el mapa ocupa toda la pantalla y los botones
// van alrededor, como en GymTrack (Órbita), con aspecto de vidrio.
let homeFilter = '';
async function showHome() {
  screen = 'home';
  routes = await listRoutes().catch(() => []);
  root.innerHTML = `
    <div class="rt-home">
      <div class="rt-map rt-map-full" id="rtMap"></div>
      <button type="button" class="rt-back rt-back-float" data-back="gym">${ico('back')}<span>GymTrack</span></button>
      <button type="button" class="rt-glass rt-info-btn" id="rtInfo" aria-label="Información de Rutas">i</button>
      <div class="rt-sync rt-sync-float" id="rtSync" hidden></div>
      <div class="rt-orbit rt-orbit-l">
        ${IS_NATIVE ? `<button type="button" class="rt-orb" id="rtZones"><span class="rt-glass rt-orb-ico">${ico('download', 22)}</span><span class="rt-orb-lbl">Sin señal</span></button>` : ''}
      </div>
      <div class="rt-bottom-row">
        <button type="button" class="rt-glass rt-pill" id="rtSaved">${ico('list', 22)}<span>Abrir ruta</span><i class="rt-orb-badge" id="rtSavedN" hidden></i></button>
        <button type="button" class="rt-glass rt-pill" id="rtNew">${ico('play', 22)}<span>Nueva ruta</span></button>
      </div>
      <input type="file" id="rtFile" accept="${ACCEPT}" multiple hidden>
    </div>`;
  bindBack();
  root.querySelector('#rtFile').onchange = e => importFiles(e.target.files);
  root.querySelector('#rtNew').onclick = () => startNew();
  root.querySelector('#rtSaved').onclick = () => savedSheet();
  root.querySelector('#rtInfo').onclick = () => infoSheet();
  const zonesBtn = root.querySelector('#rtZones');
  if (zonesBtn) zonesBtn.onclick = () => zonesSheet();
  paintSavedCount();
  paintSync();

  const m = await mountMap(root.querySelector('#rtMap'), {}, { toggleTop: true });
  if (m && screen === 'home') {
    paintHomeMap(homeFilter);
  }
  // Rutas grabadas en el iPhone que la web todavía no guardó
  const fromNative = await takeNativeRoutes();
  if (fromNative && screen === 'home') { routes = await listRoutes().catch(() => routes); paintList(homeFilter); paintSavedCount(); }
  // Rutas de la cuenta que no están en este teléfono
  const added = await pullRoutes(new Set(routes.map(r => r.id)));
  // Subir las que quedaron pendientes
  for (const r of routes.filter(r => !r.synced && !r.light)) await pushRoute(r);
  if (screen !== 'home') return;
  if (added.length) routes = await listRoutes().catch(() => routes);
  paintList(homeFilter);
  paintSavedCount();
  paintSync();
  if (map) paintHomeMap(homeFilter);
}

function paintSavedCount() {
  const b = root?.querySelector('#rtSavedN');
  if (!b) return;
  b.hidden = !routes.length;
  b.textContent = routes.length > 99 ? '99+' : String(routes.length);
}

// "Abrir ruta": importar una nueva o abrir una reciente o guardada
function savedSheet() {
  sheet(`<h3>Abrir ruta</h3>
    <button type="button" class="secondary rt-wide rt-import-btn" id="rtImport">${ico('upload')} Importar ruta (GPX, KML o FIT)</button>
    <div class="rt-filter" id="rtFilter">
      <button type="button" data-sport="">Todas</button>
      ${Object.entries(SPORTS).map(([k, s]) => `<button type="button" data-sport="${k}">${s.label}</button>`).join('')}
    </div>
    <div class="rt-list" id="rtList"></div>
    <button type="button" class="secondary rt-wide" data-close>Cerrar</button>`, el => {
    const mark = () => el.querySelectorAll('#rtFilter button').forEach(x => x.classList.toggle('on', x.dataset.sport === homeFilter));
    el.querySelectorAll('#rtFilter button').forEach(b => b.onclick = () => {
      homeFilter = b.dataset.sport;
      mark();
      paintList(homeFilter);
      paintHomeMap(homeFilter);
    });
    mark();
    paintList(homeFilter);
    el.querySelector('#rtImport').onclick = () => { closeSheet(); root.querySelector('#rtFile')?.click(); };
  });
}

// El texto que antes ocupaba media pantalla, ahora detrás del botón "i"
function infoSheet() {
  sheet(`<h3>Rutas</h3>
    <p class="rt-muted">Grabá tus caminatas, senderos, carreras y vueltas en bici, o importá un GPX, KML o FIT de Wikiloc, Strava o Garmin.</p>
    <p class="rt-muted">${IS_NATIVE ? 'Graba con la pantalla apagada y usa el barómetro del iPhone.' : 'Vista previa web: sirve para ver las pantallas y probar guardar en tu cuenta. La grabación con pantalla apagada y los mapas sin señal van en la app de iPhone.'}</p>
    <p class="rt-muted">El botón Satélite / Mapa cambia entre la foto satelital y el mapa de senderos con curvas de nivel.</p>
    ${!demoVisible() ? '<button type="button" class="secondary rt-wide" id="rtShowDemo">Mostrar la ruta de prueba</button>' : ''}
    <button type="button" class="secondary rt-wide" data-close>Cerrar</button>`, el => {
    const d = el.querySelector('#rtShowDemo');
    if (d) d.onclick = () => { setDemoVisible(true); closeSheet(); savedSheet(); };
  });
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
  if (bb) fit(map, bb, { padding: { top: 120, bottom: 140, left: 90, right: 40 }, maxZoom: 14 });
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
  const demo = demoVisible() && (!filter || filter === 'senderismo') ? demoCard() : '';
  if (!shown.length) {
    list.innerHTML = demo + `<div class="rt-empty">${routes.length ? 'No hay rutas de este deporte.' : 'Todavía no hay rutas. Importá un GPX de Wikiloc, Strava o Garmin, o grabá una nueva.'}</div>`;
    bindCards(list);   // la ruta de prueba se puede abrir aunque no haya rutas guardadas
    return;
  }
  list.innerHTML = demo + shown.map(r => {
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
  bindCards(list);
}
function bindCards(list) {
  list.querySelectorAll('.rt-card').forEach(c => c.onclick = () => { closeSheet(); openDetail(c.dataset.id); });
}

// Tarjeta de la ruta de prueba (no se guarda ni cuenta en estadísticas)
function demoCard() {
  const st = routeStats(demoRoute().segments);
  return `<button type="button" class="rt-card rt-card-demo" data-id="${DEMO_ID}">
    <div class="rt-card-top">
      <b>Ruta de prueba (colores)</b>
      <span class="rt-chip">Prueba</span>
    </div>
    <div class="rt-card-sub">Hecha para ver los colores por pendiente. No es un sendero grabado.</div>
    <div class="rt-card-stats">
      <span class="rt-slope-mini">${SLOPE_CLASSES.map(k => `<i style="--c:${k.color}"></i>`).join('')}</span>
      <span><b>${fmtKm(st.distance)}</b></span>
      <span>↑ ${fmtM(st.gain)}</span>
    </div>
  </button>`;
}

// ---------- Importar GPX ----------
async function importFiles(files) {
  let last = null;
  for (const f of files || []) {
    try {
      const g = await parseRouteFile(f);
      last = await saveImported(g, f.name);
    } catch (e) {
      alertSheet('No se pudo importar', `${esc(f.name)}: ${esc(e.message || e)}`);
    }
  }
  if (last) openDetail(last.id, { offerMaps: IS_NATIVE });
}

async function saveImported(g, fileName = '') {
  const flat = g.segments.flat();
  const hint = (g.typeHint || '').toLowerCase();
  const sport = /run|correr|trail_run/.test(hint) ? 'correr'
    : /bik|cycl|bici|ride/.test(hint) ? 'bici'
    : /walk|camin/.test(hint) ? 'caminata' : 'senderismo';
  const route = {
    id: crypto.randomUUID(),
    name: g.name || fileName.replace(/\.(gpx|kml|fit)$/i, '') || 'Ruta importada',
    sport, source: 'imported',
    startedAt: flat.find(p => p[3] != null)?.[3] || null,
    createdAt: Date.now(),
    segments: g.segments,
    waypoints: g.waypoints,
    synced: false,
  };
  route.stats = routeStats(route.segments);
  await saveRoute(route);
  pushRoute(route);
  return route;
}

// "Abrir con GymTrack" en el iPhone (GPX, KML o FIT desde Archivos o WhatsApp)
export async function openFromNative() {
  if (!IS_NATIVE) return;
  const r = await nativeCall('openedFiles').catch(() => null);
  const files = r?.files || [];
  if (!files.length) return;
  await openRutas();
  let last = null;
  for (const f of files) {
    try {
      const bin = Uint8Array.from(atob(f.base64), c => c.charCodeAt(0));
      last = await saveImported(parseRouteBuffer(bin.buffer, f.ext), f.name);
    } catch (e) {
      alertSheet('No se pudo importar', `${esc(f.name)}: ${esc(e.message || e)}`);
    }
  }
  if (last) openDetail(last.id, { offerMaps: true });
}

// Rutas que grabó el iPhone y esperan: se guardan acá y se copian a la cuenta.
async function takeNativeRoutes() {
  if (!IS_NATIVE) return 0;
  const r = await nativeCall('routePending').catch(() => null);
  let n = 0;
  for (const route of r?.routes || []) {
    const have = await getRoute(route.id).catch(() => null);
    if (!have) {
      const full = { ...route, name: route.name || defaultName(route), synced: false };
      full.stats = { ...routeStats(full.segments), ...(route.stats || {}) };
      await saveRoute(full);
      pushRoute(full);
      n++;
    }
    nativeCall('routeAck', { id: route.id }).catch(() => {});
  }
  return n;
}

function defaultName(r) {
  return `${sportOf(r.sport).label} ${new Date(r.startedAt || Date.now()).toLocaleDateString('es-CR', { day: 'numeric', month: 'short' })}`;
}

// ---------- Ver una ruta ----------
async function openDetail(id, { offerMaps = false } = {}) {
  let route = id === DEMO_ID ? demoRoute() : await getRoute(id);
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
        ${route.demo ? `<b class="rt-name">${esc(route.name)}</b>` : `<button type="button" class="rt-name" id="rtRename">${esc(route.name || 'Ruta')} <small>editar</small></button>`}
        <span class="rt-chip">${esc(sportOf(route.sport).label)}</span>
      </div>
      ${route.demo ? '<p class="rt-demo-note">Ruta de prueba hecha para ver los colores: una línea en las faldas del Irazú con la altura real del terreno. No es un sendero grabado y no se guarda ni cuenta en tus estadísticas.</p>' : ''}
      ${slopeLegend(route)}
      <div class="rt-stats">
        <div><small>Distancia</small><b>${fmtKm(st.distance)}</b></div>
        <div><small>En movimiento</small><b>${st.movingTime ? fmtDuration(st.movingTime) : '–'}</b></div>
        <button type="button" id="rtUnits" title="Cambiar ritmo o velocidad"><small>${usesPace(route.sport) ? 'Ritmo' : 'Velocidad'} ⇄</small><b>${st.movingTime ? fmtPaceOrSpeed(st.distance, st.movingTime, route.sport) : '–'}</b></button>
        <div><small>Subida</small><b>${fmtM(st.gain)}</b></div>
        <div><small>Bajada</small><b>${fmtM(st.loss)}</b></div>
        <div><small>Altura máx.</small><b>${fmtM(st.maxEle)}</b></div>
      </div>
      ${profileSvg(route)}
      ${(route.waypoints || []).length ? `<h3 class="rt-h3">Puntos</h3><div class="rt-wlist">${route.waypoints.map(w => {
        const t = wptType(w.type);
        return `<div class="rt-witem"><span class="rt-wdot" style="--c:${t.color}">${t.letter}</span><div><b>${esc(w.name || t.label)}</b>${w.desc ? `<small>${esc(w.desc)}</small>` : ''}</div>${w.photo ? `<img class="rt-wphoto" data-photo="${esc(w.id)}" alt="">` : ''}</div>`;
      }).join('')}</div>` : ''}
      ${route.demo ? `<button type="button" class="secondary rt-wide rt-danger" id="rtHideDemo">${ico('trash')} Quitar ruta de prueba</button>` : `${IS_NATIVE ? `<div class="rt-actions">
        <button type="button" class="primary" id="rtFollowRoute">${ico('nav')} Seguir</button>
        <button type="button" class="secondary" id="rtRouteMap">${ico('download')} Mapa sin señal</button>
      </div>` : ''}
      <div class="rt-actions">
        <button type="button" class="secondary" id="rtExport">${ico('share')} Exportar GPX</button>
        <button type="button" class="secondary rt-danger" id="rtDelete">${ico('trash')} Borrar</button>
      </div>
      <p class="rt-note">${route.synced ? 'Guardada en tu cuenta.' : 'Solo en este teléfono por ahora.'}${route.light ? ' Línea simplificada: no se pudo bajar el archivo completo.' : ''}</p>`}
    </div>`;
  bindBack();
  const hideBtn = root.querySelector('#rtHideDemo');
  if (hideBtn) hideBtn.onclick = () => confirmSheet('¿Quitar la ruta de prueba?', 'Deja de aparecer en Mis rutas. Solo era para ver los colores.', 'Quitar', () => {
    setDemoVisible(false);
    history.back();
  });
  const renBtn = root.querySelector('#rtRename');
  if (renBtn) renBtn.onclick = () => renameSheet(route);
  const expBtn = root.querySelector('#rtExport');
  if (expBtn) expBtn.onclick = () => exportGpx(route);
  root.querySelector('#rtUnits').onclick = () => { togglePace(route.sport); screen = 'detail'; openDetail(route.id); };
  const fBtn = root.querySelector('#rtFollowRoute');
  if (fBtn) fBtn.onclick = () => followSheet(route);
  const mBtn = root.querySelector('#rtRouteMap');
  if (mBtn) mBtn.onclick = () => routeMapSheet(route);
  root.querySelectorAll('img[data-photo]').forEach(async img => {
    const w = (route.waypoints || []).find(x => x.id === img.dataset.photo);
    const blob = w ? await loadPhoto(route, w) : null;
    if (blob) { img.src = URL.createObjectURL(blob); img.onclick = () => photoSheet(img.src, w); }
    else img.remove();
  });
  const delBtn = root.querySelector('#rtDelete');
  if (delBtn) delBtn.onclick = () => confirmSheet('¿Borrar esta ruta?', 'Se borra de este teléfono y de tu cuenta.', 'Borrar', async () => {
    await deleteRoute(route.id);
    await deleteRemote(route);
    for (const w of route.waypoints || []) if (w.photo) deletePhoto(w.id).catch(() => {});
    history.back();
  });
  const m = await mountMap(root.querySelector('#rtMap'));
  if (m && screen === 'detail') {
    showRoute(m, route);
    fit(m, bounds(route.segments, route.waypoints));
  }
  if (offerMaps && screen === 'detail') routeMapSheet(route);
}

// Leyenda de colores por pendiente, con los km de cada uno
function slopeLegend(route) {
  if (!hasElevation(route.segments)) return '';
  const m = slopeSummary(route.segments);
  return `<div class="rt-slope">${SLOPE_CLASSES.map((k, i) => `<div><i style="--c:${k.color}"></i><span><b>${k.label}</b><small>${k.range} · ${fmtKm(m[i])}</small></span></div>`).join('')}</div>`;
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
// "Nueva ruta" ya no graba al tocarla: abre una pantalla de "listo" con tu
// posición en el mapa y el deporte; grabar empieza solo con el botón grande
// Empezar (Santiago, 30 dic). Volver no pide confirmar porque no hay nada grabado.
const SPORT_KEY = 'gymtrack_rutas_deporte';
function startNew(onPick) {
  let sport = 'senderismo';
  try { const v = localStorage.getItem(SPORT_KEY); if (SPORTS[v]) sport = v; } catch {}
  rec = createRecorder({ sport, onUpdate: renderLive });
  rec.watch();
  photoIds.clear();
  if (onPick) onPick(); else guide = null;
  showRecord();
}

function setReadySport(sport) {
  if (!rec || rec.state !== 'idle' || !SPORTS[sport]) return;
  rec.sport = sport;
  rec.autoPause = sportOf(sport).autoPause;
  try { localStorage.setItem(SPORT_KEY, sport); } catch {}
  root.querySelectorAll('#rtReadySports button').forEach(b => b.classList.toggle('on', b.dataset.sport === sport));
}

function leaveReady() {
  rec?.discard(); stopGuide(); rec = null;
  showHome();
}

async function showReady() {
  screen = 'record';
  root.innerHTML = `
    <div class="rt-map rt-map-full" id="rtMap"></div>
    <button type="button" class="rt-back rt-back-float" id="rtReadyBack">${ico('back')}<span>Rutas</span></button>
    <button type="button" class="rt-follow on" id="rtFollow" aria-label="Seguir mi posición">${ico('target')}</button>
    <div class="rt-live rt-ready">
      <div class="rt-live-top">
        <b class="rt-ready-title">${guide ? 'Listo para seguir la ruta' : 'Listo para empezar'}</b>
        <span class="rt-acc" id="rtAcc">Buscando GPS…</span>
      </div>
      <div class="rt-filter rt-ready-sports" id="rtReadySports">${Object.entries(SPORTS).map(([k, sp]) => `<button type="button" data-sport="${k}" class="${k === rec.sport ? 'on' : ''}">${sp.label}</button>`).join('')}</div>
      <button type="button" class="primary rt-big rt-ready-go" id="rtStart">${ico('play', 24)} Empezar</button>
      <p class="rt-err" id="rtErr" hidden></p>
    </div>`;
  root.querySelector('#rtReadyBack').onclick = leaveReady;
  root.querySelector('#rtFollow').onclick = e => { follow = !follow; e.currentTarget.classList.toggle('on', follow); renderLive(rec); };
  root.querySelectorAll('#rtReadySports button').forEach(b => b.onclick = () => setReadySport(b.dataset.sport));
  root.querySelector('#rtStart').onclick = async () => {
    if (!rec || rec.state !== 'idle') return;
    await rec.start();
    if (rec.state === 'idle') { renderLive(rec); return; }   // no arrancó (por ejemplo, sin permiso)
    showRecord();
  };
  renderLive._nW = -1;
  const m = await mountMap(root.querySelector('#rtMap'), { zoom: 15, ...(rec.last ? { center: [rec.last.lon, rec.last.lat] } : {}) }, { toggleTop: true });
  if (m && screen === 'record' && rec) {
    screenOn(m, 'dragstart', () => { follow = false; root.querySelector('#rtFollow')?.classList.remove('on'); });
    if (guide) {
      showGuide(m, guide.route.segments);
      if (!rec.last) fit(m, bounds(guide.route.segments, guide.route.waypoints));
    }
    renderLive(rec);
  }
}

async function showRecord() {
  if (rec && rec.state === 'idle') return showReady();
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
        <div id="rtPaceBox"><small id="rtPaceLbl">${usesPace(rec.sport) ? 'Ritmo' : 'Velocidad'}</small><b id="rtPace">–</b></div>
        <div><small>Subida</small><b id="rtGain">0 m</b></div>
      </div>
      <div class="rt-follow-info" id="rtFollowInfo" hidden></div>
      <div class="rt-live-btns" id="rtBtns"></div>
      <p class="rt-err" id="rtErr" hidden></p>
    </div>`;
  bindBack();
  root.querySelector('#rtFollow').onclick = e => { follow = !follow; e.currentTarget.classList.toggle('on', follow); renderLive(rec); };
  root.querySelector('#rtPaceBox').onclick = () => {
    togglePace(rec.sport);
    root.querySelector('#rtPaceLbl').textContent = usesPace(rec.sport) ? 'Ritmo' : 'Velocidad';
    renderLive(rec);
  };
  paintButtons();
  renderLive(rec);
  renderLive._nW = -1;
  const m = await mountMap(root.querySelector('#rtMap'), { zoom: 15, ...(rec.last ? { center: [rec.last.lon, rec.last.lat] } : {}) }, { toggleTop: true });
  if (m && screen === 'record') {
    screenOn(m, 'dragstart', () => { follow = false; root.querySelector('#rtFollow')?.classList.remove('on'); });
    if (guide) {
      showGuide(m, guide.route.segments);
      if (!rec.last) fit(m, bounds(guide.route.segments, guide.route.waypoints));
    }
    renderLive(rec);
  }
  startClock();
}

function paintButtons() {
  const el = root.querySelector('#rtBtns');
  if (!el) return;
  if (rec.state === 'idle') {
    el.innerHTML = `<button type="button" class="primary rt-big" id="rtStart">${ico('play')} Empezar</button>
      <button type="button" class="secondary" id="rtCancel">Cancelar</button>`;
    el.querySelector('#rtStart').onclick = async () => { await rec.start(); paintButtons(); startClock(); };
    el.querySelector('#rtCancel').onclick = () => { rec.discard(); stopGuide(); rec = null; showHome(); };
    return;
  }
  const paused = rec.state === 'paused';
  el.innerHTML = `
    <button type="button" class="secondary" id="rtPoint">${ico('pin')} Punto</button>
    <button type="button" class="primary rt-big" id="rtPause">${paused ? ico('play') + ' Seguir' : ico('pause') + ' Pausar'}</button>
    <button type="button" class="secondary" id="rtStop">${ico('stop')} Terminar</button>`;
  el.querySelector('#rtPause').onclick = () => { paused ? rec.resume() : rec.pause(); paintButtons(); startClock(); };
  el.querySelector('#rtPoint').onclick = () => waypointSheet();
  el.querySelector('#rtStop').onclick = () => finishSheet();
}

// Reloj de Grabar. Antes se redondeaba y se dibujaba con un intervalo de
// 1 s desfasado del segundo real (y otra vez con cada lectura del GPS), así
// que a veces un segundo duraba más y otro menos. Ahora se muestra el
// segundo entero y el próximo dibujo se programa justo cuando cambia.
let clockTimer = null;
let clockShown = -1;
function startClock() {
  clearTimeout(clockTimer);
  clockShown = -1;
  const tick = () => {
    if (screen !== 'record' || !rec || !root) return;
    renderClock();
    const ms = (rec.elapsed ? rec.elapsed() : 0) * 1000;
    const wait = rec.state === 'recording' ? 1000 - (ms % 1000) + 20 : 500;
    clockTimer = setTimeout(tick, wait);
  };
  tick();
}
document.addEventListener('visibilitychange', () => { if (!document.hidden && screen === 'record') startClock(); });

function renderClock() {
  if (!rec || !root) return;
  const t = root.querySelector('#rtTime');
  if (!t) return;
  // Tiempo grabando (corre aunque estés quieto); el ritmo usa el tiempo en movimiento.
  const secs = Math.floor(rec.elapsed ? rec.elapsed() : rec.stats.movingTime);
  // Un ajuste chico del iPhone nunca hace que el reloj vuelva un segundo atrás.
  if (rec.state === 'recording' && secs < clockShown && clockShown - secs < 3) return;
  if (secs === clockShown) return;
  clockShown = secs;
  t.textContent = fmtDuration(secs);
}

function renderLive(r) {
  if (r && awayEl && !awayEl.classList.contains('hidden')) paintAway();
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
  const fi = root.querySelector('#rtFollowInfo');
  if (fi) {
    const f = r.follow;
    fi.hidden = !(guide && f?.active);
    if (f?.active) {
      fi.className = 'rt-follow-info' + (f.offRoute ? ' off' : '');
      fi.textContent = f.offRoute
        ? `Fuera de la ruta: a ${Math.round(f.distanceToLine)} m de la línea`
        : `Faltan ${fmtKm(f.remaining)} · a ${f.distanceToLine != null ? Math.round(f.distanceToLine) : '–'} m de la línea`;
    }
  }
  if (map) {
    const nW = r.waypoints.length;
    showRoute(map, { segments: r.segments.filter(s => s.length), waypoints: r.waypoints }, { color: '#ff9f4a', waypoints: nW !== renderLive._nW, slope: false });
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
    <label class="secondary rt-photo-btn">${ico('camera')} <span id="rtWPhotoLbl">Agregar foto</span><input type="file" id="rtWPhoto" accept="image/*" hidden></label>
    <div class="rt-actions"><button type="button" class="secondary" data-close>Cancelar</button><button type="button" class="primary" id="rtWSave">Guardar punto</button></div>`, el => {
    let photo = null;
    el.querySelector('#rtWPhoto').onchange = async e => {
      const f = e.target.files?.[0];
      if (!f) return;
      el.querySelector('#rtWPhotoLbl').textContent = 'Preparando foto…';
      photo = await shrinkPhoto(f);
      el.querySelector('#rtWPhotoLbl').textContent = 'Foto lista';
    };
    const btns = el.querySelectorAll('[data-type]');
    const pick = k => { type = k; btns.forEach(b => b.classList.toggle('on', b.dataset.type === k)); };
    btns.forEach(b => b.onclick = () => pick(b.dataset.type));
    pick('otro');
    el.querySelector('#rtWSave').onclick = async () => {
      const wp = await rec.addWaypoint({ type, name: el.querySelector('#rtWName').value.trim(), desc: el.querySelector('#rtWDesc').value.trim() });
      if (wp && photo) {
        await savePhoto(wp.id, photo).catch(() => {});
        photoIds.add(wp.id);
        wp.photo = true;
      }
      closeSheet();
      if (!wp) alertSheet('Sin GPS', 'No se pudo marcar el punto todavía.');
    };
  });
}

function finishSheet() {
  const wasRecording = rec.state === 'recording';
  if (wasRecording) { rec.pause(); paintButtons(); startClock(); }
  const def = `${sportOf(rec.sport).label} ${new Date(rec.startedAt || Date.now()).toLocaleDateString('es-CR', { day: 'numeric', month: 'short' })}`;
  sheet(`<h3>Terminar ruta</h3>
    <p class="rt-muted">${fmtKm(rec.stats.distance)} · ${fmtDuration(rec.stats.movingTime)} · ↑ ${fmtM(rec.stats.gain)}</p>
    <input class="input" id="rtName" maxlength="120" value="${esc(def)}" autocomplete="off">
    <div class="rt-actions">
      <button type="button" class="secondary" id="rtBackRec">Seguir grabando</button>
      <button type="button" class="primary" id="rtSave">Guardar</button>
    </div>
    <button type="button" class="textbtn rt-wide rt-danger" id="rtDiscard">Descartar ruta</button>`, el => {
    el.querySelector('#rtBackRec').onclick = () => { closeSheet(); if (wasRecording) { rec.resume(); paintButtons(); startClock(); } };
    el.querySelector('#rtSave').onclick = async e => {
      e.currentTarget.disabled = true;
      e.currentTarget.textContent = 'Guardando…';
      const route = await rec.finish(el.querySelector('#rtName').value.trim() || def);
      rec = null;
      stopGuide();
      closeSheet();
      if (!route || (!route.segments.length && !route.waypoints.length)) { showHome(); return; }
      route.name = route.name || def;
      route.waypoints = (route.waypoints || []).map(w => photoIds.has(w.id) ? { ...w, photo: true } : w);
      photoIds.clear();
      await saveRoute(route);
      if (IS_NATIVE) {
        nativeCall('routeAck', { id: route.id }).catch(() => {});
        nativeCall('healthRoute', { route }).catch(() => {});   // entrenamiento en Salud con su línea
      }
      pushRoute(route);
      screen = 'home';
      openDetail(route.id);
    };
    el.querySelector('#rtDiscard').onclick = () => confirmSheet('¿Descartar la ruta?', 'No se guarda nada de esta grabación.', 'Descartar', () => {
      rec.discard(); rec = null; stopGuide();
      for (const id of photoIds) deletePhoto(id).catch(() => {});
      photoIds.clear();
      showHome();
    });
  });
}

// ---------- Exportar ----------
// (Sin la opción de ocultar inicio y fin: decisión 18 del plan, las rutas no
// salen de la casa.)
async function exportGpx(route) {
  const gpx = buildGpx(route);
  const name = (route.name || 'ruta').replace(/[^\p{L}\p{N} _-]+/gu, '').trim().replace(/\s+/g, '-') || 'ruta';
  const file = new File([gpx], `${name}.gpx`, { type: 'application/gpx+xml' });
  try {
    if (navigator.canShare?.({ files: [file] })) { await navigator.share({ files: [file], title: route.name }); return; }
  } catch (e) { if (e?.name === 'AbortError') return; }
  const a = document.createElement('a');
  a.href = URL.createObjectURL(file);
  a.download = file.name;
  document.body.appendChild(a);
  a.click();
  setTimeout(() => { URL.revokeObjectURL(a.href); a.remove(); }, 2000);
}

// ---------- Seguir una ruta (iPhone) ----------
function followSheet(route) {
  sheet(`<h3>Seguir "${esc(route.name || 'Ruta')}"</h3>
    <p class="rt-muted">Avisa con sonido, vibración y en la pantalla bloqueada si te salís de la línea.</p>
    <label class="rt-field">Avisar a más de <input class="input" id="rtFM" type="number" inputmode="numeric" min="10" max="200" value="25"> m</label>
    <label class="rt-field">durante <input class="input" id="rtFS" type="number" inputmode="numeric" min="3" max="120" value="10"> segundos</label>
    <div class="rt-actions"><button type="button" class="secondary" data-close>Cancelar</button><button type="button" class="primary" id="rtFGo">Elegir deporte</button></div>`, el => {
    el.querySelector('#rtFGo').onclick = () => {
      const thresholdM = Math.min(200, Math.max(10, +el.querySelector('#rtFM').value || 25));
      const seconds = Math.min(120, Math.max(3, +el.querySelector('#rtFS').value || 10));
      closeSheet();
      startNew(() => {
        guide = { route, thresholdM, seconds };
        const line = route.segments.flatMap(s => simplify(s, 3)).map(p => [p[0], p[1]]);
        nativeCall('followStart', { line, thresholdM, seconds }).catch(() => {});
      });
    };
  });
}

function stopGuide() {
  if (guide && IS_NATIVE) nativeCall('followStop').catch(() => {});
  guide = null;
}

// ---------- Mapas sin señal (iPhone) ----------
const BANDS_KM = [0.5, 1, 2, 5];

function expandBbox(bb, km) {
  const dLat = km / 110.54;
  const midLat = (bb[0][1] + bb[1][1]) / 2;
  const dLon = km / (111.32 * Math.cos(midLat * Math.PI / 180));
  return [bb[0][0] - dLon, bb[0][1] - dLat, bb[1][0] + dLon, bb[1][1] + dLat];
}
const fmtMB = b => `${(b / 1048576).toFixed(b < 10485760 ? 1 : 0).replace('.', ',')} MB`;

function estimateText(e) {
  if (!e || e.error) return 'No se pudo calcular el tamaño.';
  const size = `Unos ${fmtMB(e.estimatedBytes)} (${e.vectorTiles + e.demTiles + (e.satTiles || 0)} pedazos${e.satTiles ? `, ${e.satTiles} de satélite` : ''}).`;
  return e.fits ? size : `${size} Es más de lo que cabe en una descarga (máximo ${e.maxTiles} pedazos o 50 MB): achicá la zona o el margen.`;
}

// Mapa alrededor de una ruta, con margen ajustable.
function routeMapSheet(route) {
  const bb = bounds(route.segments, route.waypoints);
  if (!bb) return;
  let km = 1;
  sheet(`<h3>Mapa sin señal para esta ruta</h3>
    <p class="rt-muted">Baja el mapa, los senderos y las curvas de nivel alrededor de la ruta.</p>
    <div class="rt-filter" id="rtBand">${BANDS_KM.map(k => `<button type="button" data-km="${k}" class="${k === km ? 'on' : ''}">${String(k).replace('.', ',')} km</button>`).join('')}</div>
    <label class="rt-check"><input type="checkbox" id="rtSat" checked> Incluir satélite</label>
    <p class="rt-muted" id="rtEst">Calculando…</p>
    <div class="rt-actions"><button type="button" class="secondary" data-close>Ahora no</button><button type="button" class="primary" id="rtDl">${ico('download')} Descargar</button></div>`, el => {
    let est = null;
    const satZoom = () => el.querySelector('#rtSat').checked ? 14 : 0;
    el.querySelector('#rtSat').onchange = () => calc();
    const calc = async () => {
      est = await nativeCall('mapsEstimate', { bbox: expandBbox(bb, km), minZoom: 0, maxZoom: 14, demZoom: 12, satZoom: satZoom() }).catch(() => null);
      el.querySelector('#rtEst').textContent = estimateText(est);
      el.querySelector('#rtDl').disabled = !est?.fits;
    };
    el.querySelectorAll('#rtBand button').forEach(b => b.onclick = () => {
      km = +b.dataset.km;
      el.querySelectorAll('#rtBand button').forEach(x => x.classList.toggle('on', x === b));
      calc();
    });
    el.querySelector('#rtDl').onclick = async () => {
      const r = await nativeCall('mapsDownload', {
        id: route.id, name: route.name || 'Ruta', bbox: expandBbox(bb, km), minZoom: 0, maxZoom: 14, demZoom: 12, satZoom: satZoom(),
      }).catch(e => ({ ok: false, error: String(e) }));
      if (!r.ok) { el.querySelector('#rtEst').textContent = r.error || 'No se pudo empezar.'; return; }
      zonesSheet();
    };
    calc();
  });
}

// Zonas bajadas + bajar lo que se ve en el mapa.
async function zonesSheet() {
  const view = map?.getBounds?.();
  const bbox = view ? [view.getWest(), view.getSouth(), view.getEast(), view.getNorth()] : null;
  sheet(`<h3>Mapas sin señal</h3>
    <p class="rt-muted">Acercá el mapa de Mis rutas a la zona que querés y bajala. Funciona sin señal en el iPhone.</p>
    <div class="rt-zone-new">
      <input class="input" id="rtZName" maxlength="80" placeholder="Nombre de la zona (ej. Corcovado)" autocomplete="off">
      <label class="rt-check"><input type="checkbox" id="rtZSat" checked> Incluir satélite</label>
      <p class="rt-muted" id="rtZEst">${bbox ? 'Calculando…' : 'Abrí Mis rutas con el mapa cargado para elegir la zona.'}</p>
      <button type="button" class="primary rt-wide" id="rtZDl" ${bbox ? '' : 'disabled'}>${ico('download')} Descargar lo que se ve</button>
    </div>
    <h3 class="rt-h3">Zonas bajadas</h3>
    <div class="rt-wlist" id="rtZList"><p class="rt-muted">Cargando…</p></div>
    <button type="button" class="secondary rt-wide" data-close>Cerrar</button>`, async el => {
    if (bbox) {
      const satZoom = () => el.querySelector('#rtZSat').checked ? 14 : 0;
      const calc = async () => {
        const est = await nativeCall('mapsEstimate', { bbox, minZoom: 0, maxZoom: 14, demZoom: 12, satZoom: satZoom() }).catch(() => null);
        el.querySelector('#rtZEst').textContent = estimateText(est);
        el.querySelector('#rtZDl').disabled = !est?.fits;
      };
      el.querySelector('#rtZSat').onchange = calc;
      await calc();
      el.querySelector('#rtZDl').onclick = async () => {
        const name = el.querySelector('#rtZName').value.trim() || 'Zona';
        const r = await nativeCall('mapsDownload', { id: crypto.randomUUID(), name, bbox, minZoom: 0, maxZoom: 14, demZoom: 12, satZoom: satZoom() })
          .catch(e => ({ ok: false, error: String(e) }));
        el.querySelector('#rtZEst').textContent = r.ok ? 'Bajando…' : (r.error || 'No se pudo empezar.');
      };
    }
    const paint = async () => {
      if (!el.isConnected) return;
      const r = await nativeCall('mapsList').catch(() => null);
      const list = el.querySelector('#rtZList');
      const areas = r?.areas || [];
      list.innerHTML = areas.length ? areas.map(a => {
        const pct = a.total ? Math.min(100, Math.round(((a.done || 0) + (a.failed || 0)) / a.total * 100)) : 0;
        const label = { downloading: `Bajando ${pct}%`, ready: 'Lista', paused: 'En pausa', partial: 'Incompleta', limit: 'Llegó al límite', error: 'Error' }[a.status] || a.status;
        return `<div class="rt-witem rt-zone"><div><b>${esc(a.name)}</b><small>${label} · ${fmtMB(a.bytes || 0)}${a.error ? ' · ' + esc(a.error) : ''}</small></div>
          <span class="rt-zone-btns">
            ${a.status === 'downloading' ? `<button type="button" class="textbtn" data-zcancel="${esc(a.id)}">Pausar</button>`
              : a.status !== 'ready' ? `<button type="button" class="textbtn" data-zresume="${esc(a.id)}">Seguir</button>` : ''}
            <button type="button" class="textbtn rt-danger" data-zdel="${esc(a.id)}">Borrar</button>
          </span></div>`;
      }).join('') : '<p class="rt-muted">Todavía no hay zonas bajadas.</p>';
      list.querySelectorAll('[data-zcancel]').forEach(b => b.onclick = () => nativeCall('mapsCancel', { id: b.dataset.zcancel }).then(paint));
      list.querySelectorAll('[data-zdel]').forEach(b => b.onclick = () => nativeCall('mapsDelete', { id: b.dataset.zdel }).then(paint));
      list.querySelectorAll('[data-zresume]').forEach(b => b.onclick = () => {
        const a = areas.find(x => x.id === b.dataset.zresume);
        if (a) nativeCall('mapsDownload', { id: a.id, name: a.name, bbox: a.bbox, minZoom: a.minZoom, maxZoom: a.maxZoom, demZoom: a.demZoom, satZoom: a.satZoom || 0 }).then(paint);
      });
      if (areas.some(a => a.status === 'downloading')) setTimeout(paint, 1500);
    };
    paint();
  });
}

function photoSheet(src, w) {
  sheet(`<h3>${esc(w.name || wptType(w.type).label)}</h3><img class="rt-photo-big" src="${src}" alt="">
    <button type="button" class="secondary rt-wide" data-close>Cerrar</button>`);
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
