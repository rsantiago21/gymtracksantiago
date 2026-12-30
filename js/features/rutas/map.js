// =========================================================
// js/features/rutas/map.js
// Mapa con MapLibre (libre, dentro de la app en assets/vendor/maplibre)
// y el mapa gratis de OpenFreeMap (datos de OpenStreetMap).
// =========================================================
import { wptType } from './gpx.js';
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
    if (onPick) {
      map.on('click', 'all-routes', e => { const id = e.features?.[0]?.properties?.id; if (id) onPick(id); });
      map.on('mouseenter', 'all-routes', () => { map.getCanvas().style.cursor = 'pointer'; });
      map.on('mouseleave', 'all-routes', () => { map.getCanvas().style.cursor = ''; });
    }
  }
}

// Una ruta con su línea y sus puntos.
export function showRoute(map, route, { color = '#ff9f4a', waypoints = true } = {}) {
  if (addOrSet(map, 'route', lineFeature(route.segments))) {
    map.addLayer({ id: 'route-case', type: 'line', source: 'route',
      layout: { 'line-join': 'round', 'line-cap': 'round' },
      paint: { 'line-color': '#000', 'line-width': 7, 'line-opacity': 0.4 } });
    map.addLayer({ id: 'route', type: 'line', source: 'route',
      layout: { 'line-join': 'round', 'line-cap': 'round' },
      paint: { 'line-color': color, 'line-width': 4 } });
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
    el.style.setProperty('--c', t.color);
    el.textContent = t.letter;
    el.setAttribute('aria-label', w.name || t.label);
    const pop = new ml.Popup({ offset: 16, closeButton: false })
      .setText([w.name || t.label, w.desc].filter(Boolean).join(' · '));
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
