// =========================================================
// js/features/rutas/map.js
// Mapa con MapLibre (libre, dentro de la app en assets/vendor/maplibre)
// y el mapa gratis de OpenFreeMap (datos de OpenStreetMap).
// =========================================================
import { wptType } from './gpx.js';
import { distM } from './geo.js';
import { IS_NATIVE } from '../../core/native.js';

const BASE = new URL('../../../assets/vendor/maplibre/', import.meta.url).href;
export const STYLE_URL = 'https://tiles.openfreemap.org/styles/liberty';
let _lib = null;

export function loadMapLib() {
  if (window.maplibregl) return Promise.resolve(window.maplibregl);
  if (_lib) return _lib;
  _lib = new Promise((resolve, reject) => {
    if (!document.querySelector('link[data-maplibre]')) {
      const css = document.createElement('link');
      css.rel = 'stylesheet';
      css.href = BASE + 'maplibre-gl.css';
      css.dataset.maplibre = '1';
      document.head.appendChild(css);
    }
    const s = document.createElement('script');
    s.src = BASE + 'maplibre-gl.js';
    s.onload = () => window.maplibregl ? resolve(window.maplibregl) : reject(new Error('Mapa no disponible'));
    s.onerror = () => { _lib = null; reject(new Error('No se pudo cargar el mapa')); };
    document.head.appendChild(s);
  });
  return _lib;
}

const ROUTE_COLORS = ['#ff9f4a', '#0ee8e1', '#c084fc', '#4ade80', '#ffd166', '#7cc4ff', '#ff6464'];

// Crea un mapa en el elemento. Resuelve cuando el estilo cargó (o falla).
// En la app de iPhone el mapa sale de gymtrack://app/offline/... : lo bajado
// para usar sin señal sale del teléfono y lo demás de internet
// (OfflineMaps.swift). Si eso falla, se usa el mapa de internet directo.
let _nativeStyle;
async function styleFor() {
  if (!IS_NATIVE) return STYLE_URL;
  if (_nativeStyle) return _nativeStyle;
  try {
    const r = await fetch('gymtrack://app/offline/style.json');
    if (r.ok) { _nativeStyle = await r.json(); return _nativeStyle; }
  } catch {}
  return STYLE_URL;
}

export async function createMap(el, { center = [-84.1, 9.9], zoom = 7 } = {}) {
  const ml = await loadMapLib();
  const map = new ml.Map({
    container: el,
    style: await styleFor(),
    center, zoom,
    attributionControl: { compact: true },
    pitchWithRotate: false,
    dragRotate: false,
  });
  map.touchZoomRotate.disableRotation();
  await new Promise((resolve) => {
    let done = false;
    const finish = () => { if (!done) { done = true; resolve(); } };
    map.once('load', finish);
    map.once('error', finish);   // sin señal: el mapa queda vacío pero se puede usar
    setTimeout(finish, 8000);
  });
  map.resize();
  watchProblems(map, el);
  return map;
}

// Si el estilo o los pedazos del mapa no cargan, se avisa en el mapa mismo.
// La grabación y los números siguen funcionando aunque no haya mapa.
function watchProblems(map, el) {
  let tilesOk = false, errors = 0;
  const show = (text) => {
    let box = el.querySelector('.rt-map-msg');
    if (!box) { box = document.createElement('div'); box.className = 'rt-map-msg'; el.appendChild(box); }
    box.textContent = text;
  };
  const hide = () => el.querySelector('.rt-map-msg')?.remove();
  map.on('sourcedata', e => { if (e.isSourceLoaded && e.sourceId === 'openmaptiles') { tilesOk = true; hide(); } });
  map.on('error', () => {
    errors++;
    if (!tilesOk && errors >= 2) show('El mapa no cargó (¿sin señal?). La grabación sigue funcionando.');
  });
  if (!map.isStyleLoaded()) show('El mapa todavía no carga (¿sin señal?). La grabación sigue funcionando.');
  map.once('load', hide);
  if (el.clientHeight < 10) show('El mapa no tiene espacio para dibujarse. La grabación sigue funcionando.');
}

// Un solo mapa para todas las pantallas de Rutas (Santiago, 30 dic: se veía
// en blanco un par de segundos en cada pantalla porque se rehacía). Al
// cambiar de pantalla se quita lo de la anterior y queda el mapa base.
const SCREEN_LAYERS = ['all-routes-case', 'all-routes', 'guide', 'route-case', 'route', 'route-ends', 'probe', 'me-acc', 'me'];
const SCREEN_SOURCES = ['all-routes', 'guide', 'route', 'route-ends', 'probe', 'me'];
export function clearScreen(map) {
  if (!map) return;
  try { map.stop(); } catch {}
  for (const id of SCREEN_LAYERS) { try { if (map.getLayer(id)) map.removeLayer(id); } catch {} }
  for (const id of SCREEN_SOURCES) { try { if (map.getSource(id)) map.removeSource(id); } catch {} }
  setWaypoints(map, []);
  map._gtOnPick = null;
  map.getCanvas().style.cursor = '';
}

// Cargar la librería y el estilo antes de abrir Rutas (desde Entrenar), sin
// crear el mapa: así la primera vez abre más rápido y no gasta datos de más.
let _preloaded = false;
export function preloadMap() {
  if (_preloaded) return;
  _preloaded = true;
  const conn = navigator.connection;
  if (conn && conn.saveData) return;
  loadMapLib().catch(() => { _preloaded = false; });
  if (!IS_NATIVE) fetch(STYLE_URL, { cache: 'force-cache' }).catch(() => {});
}

function addOrSet(map, id, data) {
  const src = map.getSource(id);
  if (src) { src.setData(data); return false; }
  map.addSource(id, { type: 'geojson', data });
  return true;
}

const lineFeature = (segments, props = {}) => ({
  type: 'Feature', properties: props,
  geometry: { type: 'MultiLineString', coordinates: segments.map(s => s.map(p => [p[1], p[0]])) },
});

// Todas las rutas en un mapa (pantalla "Mis rutas").
export function showRoutes(map, routes, onPick) {
  const data = {
    type: 'FeatureCollection',
    features: routes.map((r, i) => lineFeature(r.segments, { id: r.id, color: ROUTE_COLORS[i % ROUTE_COLORS.length] })),
  };
  if (addOrSet(map, 'all-routes', data)) {
    map.addLayer({ id: 'all-routes-case', type: 'line', source: 'all-routes',
      layout: { 'line-join': 'round', 'line-cap': 'round' },
      paint: { 'line-color': '#000', 'line-width': 6, 'line-opacity': 0.35 } });
    map.addLayer({ id: 'all-routes', type: 'line', source: 'all-routes',
      layout: { 'line-join': 'round', 'line-cap': 'round' },
      paint: { 'line-color': ['get', 'color'], 'line-width': 3.5 } });
  }
  // El mapa se reusa entre pantallas: los toques se enganchan una sola vez.
  map._gtOnPick = onPick || null;
  if (!map._gtPickBound) {
    map._gtPickBound = true;
    map.on('click', 'all-routes', e => { const id = e.features?.[0]?.properties?.id; if (id && map._gtOnPick) map._gtOnPick(id); });
    map.on('mouseenter', 'all-routes', () => { if (map._gtOnPick) map.getCanvas().style.cursor = 'pointer'; });
    map.on('mouseleave', 'all-routes', () => { map.getCanvas().style.cursor = ''; });
  }
}

// ---------- Colores por pendiente ----------
// Mi elección de límites (el rojo, más de 15 %, lo pidió Santiago).
// Cuenta igual subir que bajar: una bajada fuerte también cansa y cuesta.
export const SLOPE_CLASSES = [
  { max: 5, color: '#4ade80', label: 'Suave', range: 'menos de 5 %' },
  { max: 10, color: '#ffd166', label: 'Media', range: '5 a 10 %' },
  { max: 15, color: '#ff9f4a', label: 'Fuerte', range: '10 a 15 %' },
  { max: Infinity, color: '#ff5a5f', label: 'Muy empinada', range: 'más de 15 %' },
];
const SLOPE_WINDOW = 60;   // metros a cada lado: la pendiente se mide en ~120 m
const SLOPE_MIN_RUN = 40;  // tramos más cortos se juntan con el anterior (para que no parpadee)

const hasEle = p => p[2] != null && Number.isFinite(p[2]);
export function hasElevation(segments) {
  const flat = segments.flat();
  // Todo en 0 quiere decir que el archivo no trae alturas (pasa con KML).
  return flat.length > 1 && flat.filter(hasEle).length >= flat.length * 0.6 && flat.some(p => p[2]);
}

// Tramos del mismo color: [{ c: índice de SLOPE_CLASSES, len: metros, pts }]
export function slopeRuns(segments) {
  const out = [];
  for (const seg of segments) {
    const pts = seg.filter(hasEle);
    if (pts.length < 2) continue;
    const cum = [0];
    for (let i = 1; i < pts.length; i++) cum.push(cum[i - 1] + distM(pts[i - 1], pts[i]));
    let runs = [];
    let lo = 0, hi = 0;
    for (let i = 1; i < pts.length; i++) {
      const mid = (cum[i - 1] + cum[i]) / 2;
      while (lo < i - 1 && cum[lo + 1] <= mid - SLOPE_WINDOW) lo++;
      if (hi < i) hi = i;
      while (hi < pts.length - 1 && cum[hi] < mid + SLOPE_WINDOW) hi++;
      const d = cum[hi] - cum[lo];
      const g = d > 0 ? Math.abs(pts[hi][2] - pts[lo][2]) / d * 100 : 0;
      const c = SLOPE_CLASSES.findIndex(k => g < k.max);
      const len = cum[i] - cum[i - 1];
      const last = runs.at(-1);
      if (last && last.c === c) { last.e = i; last.len += len; }
      else runs.push({ c, s: i, e: i, len });
    }
    // Juntar tramos cortos con el vecino
    const merged = [];
    for (const r of runs) {
      const last = merged.at(-1);
      if (last && (r.len < SLOPE_MIN_RUN || last.c === r.c)) { last.e = r.e; last.len += r.len; }
      else merged.push({ ...r });
    }
    if (merged.length > 1 && merged[0].len < SLOPE_MIN_RUN) {
      merged[1].s = merged[0].s; merged[1].len += merged[0].len; merged.shift();
    }
    for (let k = merged.length - 2; k >= 0; k--) {
      if (merged[k].c === merged[k + 1].c) { merged[k].e = merged[k + 1].e; merged[k].len += merged[k + 1].len; merged.splice(k + 1, 1); }
    }
    for (const r of merged) out.push({ c: r.c, len: r.len, pts: pts.slice(r.s - 1, r.e + 1) });
  }
  return out;
}

// Metros de cada color, para la leyenda.
export function slopeSummary(segments) {
  const m = SLOPE_CLASSES.map(() => 0);
  slopeRuns(segments).forEach(r => { m[r.c] += r.len; });
  return m;
}

function slopeData(segments) {
  return {
    type: 'FeatureCollection',
    features: slopeRuns(segments).map(r => ({
      type: 'Feature', properties: { c: SLOPE_CLASSES[r.c].color },
      geometry: { type: 'LineString', coordinates: r.pts.map(p => [p[1], p[0]]) },
    })),
  };
}

// Una ruta con su línea y sus puntos.
// slope: pintar por pendiente si la ruta trae alturas (si no, un solo color).
export function showRoute(map, route, { color = '#ff9f4a', waypoints = true, slope = true } = {}) {
  const data = slope && hasElevation(route.segments) ? slopeData(route.segments) : lineFeature(route.segments, { c: color });
  if (addOrSet(map, 'route', data)) {
    map.addLayer({ id: 'route-case', type: 'line', source: 'route',
      layout: { 'line-join': 'round', 'line-cap': 'round' },
      paint: { 'line-color': '#0b0d10', 'line-width': 8, 'line-opacity': 0.6 } });
    map.addLayer({ id: 'route', type: 'line', source: 'route',
      layout: { 'line-join': 'round', 'line-cap': 'round' },
      paint: { 'line-color': ['coalesce', ['get', 'c'], color], 'line-width': 4.5 } });
  }
  const flat = route.segments.flat();
  const ends = { type: 'FeatureCollection', features: flat.length ? [
    { type: 'Feature', properties: { kind: 'start' }, geometry: { type: 'Point', coordinates: [flat[0][1], flat[0][0]] } },
    { type: 'Feature', properties: { kind: 'end' }, geometry: { type: 'Point', coordinates: [flat.at(-1)[1], flat.at(-1)[0]] } },
  ] : [] };
  if (addOrSet(map, 'route-ends', ends)) {
    map.addLayer({ id: 'route-ends', type: 'circle', source: 'route-ends',
      paint: { 'circle-radius': 6, 'circle-stroke-width': 2, 'circle-stroke-color': '#fff',
        'circle-color': ['match', ['get', 'kind'], 'start', '#4ade80', '#ff6464'] } });
  }
  if (waypoints) setWaypoints(map, route.waypoints || []);
}

let _markers = new WeakMap();
export function setWaypoints(map, waypoints, onTap) {
  const ml = window.maplibregl;
  (_markers.get(map) || []).forEach(m => m.remove());
  const list = waypoints.map(w => {
    const t = wptType(w.type);
    const el = document.createElement('button');
    el.type = 'button';
    el.className = 'rt-wpt';
    // Foto de la galería con su propio lugar: una camarita, y al tocarla se abre.
    if (w.gallery) {
      el.classList.add('photo');
      el.innerHTML = '<svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linejoin="round" aria-hidden="true"><path d="M4 8h3l2-3h6l2 3h3v11H4z"/><circle cx="12" cy="13" r="3.4"/></svg>';
      el.setAttribute('aria-label', 'Foto');
      el.addEventListener('click', () => onTap?.(w));
      return new ml.Marker({ element: el }).setLngLat([w.lon, w.lat]).addTo(map);
    }
    el.style.setProperty('--c', t.color);
    el.textContent = t.letter;
    el.setAttribute('aria-label', w.name || t.label);
    const box = document.createElement('div');
    const name = document.createElement('b');
    name.textContent = w.name || t.label;
    box.append(name);
    if (w.desc) { const d = document.createElement('span'); d.textContent = w.desc; box.append(d); }
    const pop = new ml.Popup({ offset: 18, closeButton: false, maxWidth: '240px', className: 'rt-pop' }).setDOMContent(box);
    const m = new ml.Marker({ element: el }).setLngLat([w.lon, w.lat]).setPopup(pop).addTo(map);
    if (onTap) el.addEventListener('click', () => onTap(w));
    return m;
  });
  _markers.set(map, list);
}

// Punto azul con el círculo de precisión.
export function setMe(map, pos) {
  if (!pos) return;
  const feat = { type: 'FeatureCollection', features: [{ type: 'Feature', properties: { acc: pos.acc || 0 },
    geometry: { type: 'Point', coordinates: [pos.lon, pos.lat] } }] };
  if (addOrSet(map, 'me', feat)) {
    map.addLayer({ id: 'me-acc', type: 'circle', source: 'me',
      paint: { 'circle-color': '#3b82f6', 'circle-opacity': 0.15,
        // radio en píxeles aproximado a los metros de precisión
        'circle-radius': ['interpolate', ['exponential', 2], ['zoom'],
          10, ['/', ['get', 'acc'], 150], 20, ['*', ['get', 'acc'], 6.6]] } });
    map.addLayer({ id: 'me', type: 'circle', source: 'me',
      paint: { 'circle-radius': 7, 'circle-color': '#3b82f6', 'circle-stroke-width': 3, 'circle-stroke-color': '#fff' } });
  }
}

// Los créditos del mapa arrancan abiertos y tapan la ruta: en la pantalla de
// una ruta quedan detrás de su "i" (el del satélite sigue a la vista).
export function collapseCredits(map) {
  const el = map?.getContainer().querySelector('.maplibregl-ctrl-attrib');
  el?.classList.remove('maplibregl-compact-show');
  el?.removeAttribute('open');
}

// El lugar de la ruta que se está tocando en el perfil de altura.
export function setProbe(map, p) {
  if (!map || !p) return;
  const at = [p.lon, p.lat];
  try {
    if (addOrSet(map, 'probe', { type: 'Feature', properties: {}, geometry: { type: 'Point', coordinates: at } })) {
      map.addLayer({ id: 'probe', type: 'circle', source: 'probe',
        paint: { 'circle-radius': 8, 'circle-color': '#fff', 'circle-stroke-width': 3, 'circle-stroke-color': '#0b0d10' } });
    }
    if (!map.getBounds().contains(at)) map.easeTo({ center: at, duration: 250 });
  } catch {}
}

export function fit(map, bbox, { padding = 40, maxZoom = 16 } = {}) {
  if (!bbox) return;
  try { map.fitBounds(bbox, { padding, maxZoom, duration: 0 }); } catch {}
}

// Ruta que se está siguiendo (gris, debajo de lo que vas grabando).
export function showGuide(map, segments) {
  const data = { type: 'Feature', properties: {},
    geometry: { type: 'MultiLineString', coordinates: segments.map(s => s.map(p => [p[1], p[0]])) } };
  if (addOrSet(map, 'guide', data)) {
    const before = map.getLayer('route-case') ? 'route-case' : undefined;
    map.addLayer({ id: 'guide', type: 'line', source: 'guide',
      layout: { 'line-join': 'round', 'line-cap': 'round' },
      paint: { 'line-color': '#a855f7', 'line-width': 6, 'line-opacity': 0.55 } }, before);
  }
}

// ---------- Vistas: Satélite (principal) y Mapa con curvas de nivel ----------
// Satélite: EOxCloudless (Sentinel-2), gratis para uso personal sin fines de
// lucro (CC BY-NC-SA 4.0), con el crédito a la vista. Unos 10 m de detalle:
// se ven bosque, ríos y claros, no los senderos chicos; la ruta va encima.
// Mapa: OpenFreeMap con senderos + relieve + curvas de nivel calculadas en
// el teléfono desde la elevación de AWS Terrain Tiles (como Wikiloc).
// En la app de iPhone todo sale de lo bajado para usar sin señal
// (OfflineMaps.swift) y, si no está bajado, de internet.
export const SAT_ATTRIBUTION = 'EOxCloudless https://cloudless.eox.at by EOX IT Services GmbH (Contains modified Copernicus Sentinel data 2025)';
export const SAT_URL = 'https://tiles.maps.eox.at/wmts/1.0.0/s2cloudless-2025_3857/default/GoogleMapsCompatible/{z}/{y}/{x}.jpg';
export const SAT_URL_APP = 'gymtrack://app/offline/sat/{z}/{x}/{y}.jpg';
export const DEM_URL = 'https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png';
export const DEM_URL_APP = 'gymtrack://app/offline/dem/{z}/{x}/{y}.png';
const VIEW_KEY = 'gymtrack_rutas_vista';     // 'satelite' (por defecto) o 'mapa'
const CONTOUR_JS = new URL('../../../assets/vendor/maplibre-contour/index.min.js', import.meta.url).href;

export function satPreferred() {
  try { return localStorage.getItem(VIEW_KEY) !== 'mapa'; } catch { return true; }
}

let _contourLib = null;
function loadContourLib() {
  if (window.mlcontour) return Promise.resolve(window.mlcontour);
  if (_contourLib) return _contourLib;
  _contourLib = new Promise((resolve, reject) => {
    const sc = document.createElement('script');
    sc.src = CONTOUR_JS;
    sc.onload = () => window.mlcontour ? resolve(window.mlcontour) : reject(new Error('sin curvas'));
    sc.onerror = () => { _contourLib = null; reject(new Error('sin curvas')); };
    document.head.appendChild(sc);
  });
  return _contourLib;
}

let _dem = null;
async function demSource() {
  if (_dem) return _dem;
  const ml = await loadContourLib();
  _dem = new ml.DemSource({
    url: IS_NATIVE ? DEM_URL_APP : DEM_URL,
    encoding: 'terrarium',
    maxzoom: 12,                 // lo mismo que se baja para usar sin señal
    worker: !IS_NATIVE,          // en la app, el pedido a gymtrack:// va mejor desde la página
    cacheSize: 100,
    timeoutMs: 10000,
  });
  _dem.setupMaplibre(window.maplibregl);
  return _dem;
}

const TERRAIN_LAYERS = ['hillshade', 'contour-lines', 'contour-labels'];

async function ensureTerrain(map) {
  if (map.getSource('contours')) return;
  let dem;
  try { dem = await demSource(); } catch { return; }
  if (map.getSource('contours')) return;
  const layers = map.getStyle().layers || [];
  const firstLabel = layers.find(l => l.type === 'symbol')?.id;
  const firstOwn = layers.find(l => /^(all-routes|route|guide|me)/.test(l.id))?.id;
  const before = firstLabel || firstOwn;
  map.addSource('dem', { type: 'raster-dem', encoding: 'terrarium', tiles: [dem.sharedDemProtocolUrl], tileSize: 256, maxzoom: 12 });
  map.addLayer({ id: 'hillshade', type: 'hillshade', source: 'dem',
    paint: { 'hillshade-exaggeration': 0.55, 'hillshade-shadow-color': '#4a3b2e', 'hillshade-highlight-color': 'rgba(255,255,255,0.35)' } }, before);
  map.addSource('contours', {
    type: 'vector', maxzoom: 15,
    tiles: [dem.contourProtocolUrl({
      thresholds: { 11: [100, 500], 12: [50, 250], 13: [20, 100], 14: [10, 50], 15: [10, 50] },
      contourLayer: 'contours', elevationKey: 'ele', levelKey: 'level',
    })],
  });
  map.addLayer({ id: 'contour-lines', type: 'line', source: 'contours', 'source-layer': 'contours',
    paint: { 'line-color': 'rgba(150,95,40,0.6)', 'line-width': ['match', ['get', 'level'], 1, 1.2, 0.5] } }, before);
  map.addLayer({ id: 'contour-labels', type: 'symbol', source: 'contours', 'source-layer': 'contours',
    filter: ['>', ['get', 'level'], 0],
    layout: { 'symbol-placement': 'line', 'text-size': 10, 'text-font': ['Noto Sans Regular'],
      'text-field': ['concat', ['number-format', ['get', 'ele'], {}], ' m'] },
    paint: { 'text-color': '#7a4b1c', 'text-halo-color': 'rgba(255,255,255,0.9)', 'text-halo-width': 1 } }, before);
}

function ensureSat(map) {
  if (map.getSource('sat')) return;
  map.addSource('sat', {
    type: 'raster', tiles: [IS_NATIVE ? SAT_URL_APP : SAT_URL], tileSize: 256,
    minzoom: 0, maxzoom: 14, attribution: SAT_ATTRIBUTION,
  });
  // Debajo de las líneas de rutas y de los nombres del mapa.
  const layers = map.getStyle().layers || [];
  const firstLabel = layers.find(l => l.type === 'symbol')?.id;
  const firstOwn = layers.find(l => /^(all-routes|route|guide|me)/.test(l.id))?.id;
  map.addLayer({ id: 'sat', type: 'raster', source: 'sat', paint: { 'raster-fade-duration': 150 } }, firstLabel || firstOwn);
}

// on = satélite; si no, mapa con curvas de nivel.
export async function setSatellite(map, on, { save = true } = {}) {
  if (save) { try { localStorage.setItem(VIEW_KEY, on ? 'satelite' : 'mapa'); } catch {} }
  if (!map) return;
  try { if (on) ensureSat(map); } catch {}
  if (map.getLayer('sat')) map.setLayoutProperty('sat', 'visibility', on ? 'visible' : 'none');
  // En satélite, fondo oscuro mientras bajan las fotos (no un blanco).
  try {
    const bg = (map.getStyle()?.layers || []).find(l => l.type === 'background');
    if (bg) {
      if (map._gtBg === undefined) map._gtBg = map.getPaintProperty(bg.id, 'background-color') ?? null;
      map.setPaintProperty(bg.id, 'background-color', on ? '#0e1116' : (map._gtBg ?? '#f8f4f0'));
    }
  } catch {}
  if (!on) await ensureTerrain(map).catch(() => {});
  for (const id of TERRAIN_LAYERS) if (map.getLayer(id)) map.setLayoutProperty(id, 'visibility', on ? 'none' : 'visible');
  const el = map.getContainer();
  let credit = el.querySelector('.rt-sat-credit');
  if (on && !credit) {
    credit = document.createElement('div');
    credit.className = 'rt-sat-credit';
    credit.textContent = 'Satélite: EOxCloudless · EOX IT Services GmbH · Copernicus Sentinel 2025';
    el.appendChild(credit);
  }
  if (credit) credit.hidden = !on;
}

// Botón Satélite / Mapa sobre el mapa. Empieza en satélite.
export function addLayerToggle(map, { top = false } = {}) {
  if (!map) return;
  const el = map.getContainer();
  const had = el.querySelector('.rt-layer-btn');
  if (had) { had.classList.toggle('top', !!top); return; }
  const b = document.createElement('button');
  b.type = 'button';
  b.className = 'rt-layer-btn' + (top ? ' top' : '');
  const paint = () => { b.textContent = satPreferred() ? 'Mapa' : 'Satélite'; };
  b.onclick = () => { setSatellite(map, !satPreferred()); paint(); };
  el.appendChild(b);
  paint();
  setSatellite(map, satPreferred(), { save: false });
}
