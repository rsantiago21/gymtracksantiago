// =========================================================
// js/features/rutas/gpx.js
// Leer y escribir archivos GPX (el formato que usan Wikiloc, Strava y Garmin).
// =========================================================
import { isDifficulty } from './route-stats.js';
import { runText, parseRun } from './run.js';

// Tipos de punto (checkpoint), como en Wikiloc.
export const WPT_TYPES = {
  arbol:      { label: 'Árbol',      color: '#4ade80', letter: 'Á' },
  agua:       { label: 'Agua',       color: '#7cc4ff', letter: 'A' },
  mirador:    { label: 'Mirador',    color: '#ffd166', letter: 'M' },
  cruce:      { label: 'Cruce',      color: '#c084fc', letter: 'C' },
  peligro:    { label: 'Peligro',    color: '#ff6464', letter: '!' },
  cascada:    { label: 'Cascada',    color: '#38bdf8', letter: 'K' },
  campamento: { label: 'Campamento', color: '#ff9f4a', letter: 'T' },
  otro:       { label: 'Otro',       color: '#e5e7eb', letter: '•' },
};
export function wptType(key) { return WPT_TYPES[key] || WPT_TYPES.otro; }

function guessType(text) {
  const t = (text || '').toLowerCase();
  if (/(árbol|arbol|tree)/.test(t)) return 'arbol';
  if (/(cascada|catarata|waterfall)/.test(t)) return 'cascada';
  if (/(agua|río|rio|fuente|water|river|spring)/.test(t)) return 'agua';
  if (/(mirador|vista|viewpoint|summit|cima|cumbre)/.test(t)) return 'mirador';
  if (/(cruce|intersecci|junction|fork)/.test(t)) return 'cruce';
  if (/(peligro|danger|caution|cuidado)/.test(t)) return 'peligro';
  if (/(camp|acampar)/.test(t)) return 'campamento';
  return 'otro';
}

const num = v => { const n = parseFloat(v); return Number.isFinite(n) ? n : null; };
const timeOf = el => {
  const t = el.getElementsByTagName('time')[0]?.textContent;
  const ms = t ? Date.parse(t) : NaN;
  return Number.isFinite(ms) ? ms : null;
};
const childText = (el, tag) => {
  for (const c of el.children) if (c.localName === tag) return c.textContent.trim();
  return '';
};
const ptOf = el => {
  const lat = num(el.getAttribute('lat')), lon = num(el.getAttribute('lon'));
  if (lat == null || lon == null || Math.abs(lat) > 90 || Math.abs(lon) > 180) return null;
  const eleEl = el.getElementsByTagName('ele')[0];
  return [lat, lon, eleEl ? num(eleEl.textContent) : null, timeOf(el)];
};

// Texto de una descripción: sin etiquetas HTML y con un tope de largo.
export const NOTES_MAX = 4000;
const CREATOR = 'GymTrack Rutas';
export function cleanDesc(t, name = '') {
  const s = String(t || '').replace(/<br\s*\/?>|<\/p>/gi, '\n').replace(/<[a-z\/!][^>]*>/gi, '')
    .replace(/[ \t]+/g, ' ').replace(/\s*\n\s*\n\s*/g, '\n\n').trim().slice(0, NOTES_MAX);
  return s === String(name || '').trim() ? '' : s;
}

// Devuelve { name, notes, difficulty, segments, waypoints } o lanza un error claro.
export function parseGpx(text) {
  const doc = new DOMParser().parseFromString(text, 'application/xml');
  if (doc.getElementsByTagName('parsererror').length) throw new Error('El archivo no es un GPX válido.');
  const root = doc.documentElement;
  if (!root || root.localName !== 'gpx') throw new Error('El archivo no es un GPX.');

  const segments = [];
  for (const seg of root.getElementsByTagName('trkseg')) {
    const pts = [...seg.getElementsByTagName('trkpt')].map(ptOf).filter(Boolean);
    if (pts.length) segments.push(pts);
  }
  // Rutas planificadas (rte) si no hay track.
  if (!segments.length) {
    for (const rte of root.getElementsByTagName('rte')) {
      const pts = [...rte.getElementsByTagName('rtept')].map(ptOf).filter(Boolean);
      if (pts.length) segments.push(pts);
    }
  }
  const waypoints = [];
  for (const w of root.children) {
    if (w.localName !== 'wpt') continue;
    const p = ptOf(w);
    if (!p) continue;
    const name = childText(w, 'name');
    const desc = childText(w, 'desc') || childText(w, 'cmt');
    const typeTxt = childText(w, 'type') || childText(w, 'sym');
    const type = WPT_TYPES[typeTxt] ? typeTxt : guessType(`${typeTxt} ${name}`);
    waypoints.push({ id: crypto.randomUUID(), lat: p[0], lon: p[1], ele: p[2], time: p[3], name, desc, type });
  }
  const trk = root.getElementsByTagName('trk')[0];
  // Vueltas y series de una carrera grabada en GymTrack.
  const runTxt = trk && [...trk.children].find(c => c.localName === 'extensions');
  const run = parseRun(runTxt && childText(runTxt, 'carrera'));
  if (!segments.length && !waypoints.length && !run) throw new Error('El GPX no tiene ruta ni puntos.');
  const meta = root.getElementsByTagName('metadata')[0];
  const name = (trk && childText(trk, 'name')) || (meta && childText(meta, 'name')) || '';
  const typeTxt = (trk && childText(trk, 'type')) || '';
  const desc = (trk && childText(trk, 'desc')) || (meta && childText(meta, 'desc')) || '';
  // Lo que escribió él mismo se respeta tal cual; lo de otras apps se limpia.
  const notes = root.getAttribute('creator') === CREATOR ? desc.slice(0, NOTES_MAX) : cleanDesc(desc, name);
  // La dificultad elegida en GymTrack viaja en el archivo (así queda en la cuenta).
  const ext = trk && [...trk.children].find(c => c.localName === 'extensions');
  const diff = (ext && childText(ext, 'dificultad')) || '';
  const photos = [...(ext?.children || [])].filter(c => c.localName === 'foto' && /^[\w-]+$/.test(c.getAttribute('id') || '')).map(c => {
    const lat = num(c.getAttribute('lat')), lon = num(c.getAttribute('lon')), t = Date.parse(c.getAttribute('time') || '');
    return { id: c.getAttribute('id'), photo: true, photoSynced: true, ...(lat != null && lon != null ? { lat, lon } : {}), ...(Number.isFinite(t) ? { time: t } : {}) };
  });
  return { name, notes, photos, difficulty: isDifficulty(diff) ? diff : null, segments, waypoints, typeHint: typeTxt, run };
}

const xmlEsc = s => String(s ?? '').replace(/[<>&'"]/g, c => ({ '<': '&lt;', '>': '&gt;', '&': '&amp;', "'": '&apos;', '"': '&quot;' }[c]));
const iso = ms => new Date(ms).toISOString();

// photos: anota también las fotos de la galería (solo para la copia de la cuenta).
export function buildGpx(route, { photos = false } = {}) {
  const ext = (isDifficulty(route.difficulty) ? `<gt:dificultad>${route.difficulty}</gt:dificultad>` : '')
    + (route.run ? `<gt:carrera>${xmlEsc(runText(route.run))}</gt:carrera>` : '')
    + (photos ? (route.photos || []).map(p => `<gt:foto id="${xmlEsc(p.id)}"${Number.isFinite(p.lat) ? ` lat="${p.lat}" lon="${p.lon}"` : ''}${p.time ? ` time="${iso(p.time)}"` : ''}/>`).join('') : '');
  const segs = route.segments;
  const pt = (tag, p, inner = '') =>
    `<${tag} lat="${p[0].toFixed(7)}" lon="${p[1].toFixed(7)}">` +
    (p[2] != null ? `<ele>${p[2].toFixed(1)}</ele>` : '') +
    (p[3] != null ? `<time>${iso(p[3])}</time>` : '') + inner + `</${tag}>`;
  const wpts = (route.waypoints || []).map(w =>
    pt('wpt', [w.lat, w.lon, w.ele, w.time],
      `<name>${xmlEsc(w.name || wptType(w.type).label)}</name>` +
      (w.desc ? `<desc>${xmlEsc(w.desc)}</desc>` : '') +
      `<sym>${xmlEsc(w.type || 'otro')}</sym><type>${xmlEsc(w.type || 'otro')}</type>`)
  ).join('\n  ');
  const trksegs = segs.map(s => `<trkseg>\n      ${s.map(p => pt('trkpt', p)).join('\n      ')}\n    </trkseg>`).join('\n    ');
  return `<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="${CREATOR}" xmlns="http://www.topografix.com/GPX/1/1" xmlns:gt="urn:gymtrack:gpx:1">
  <metadata><name>${xmlEsc(route.name)}</name>${route.startedAt ? `<time>${iso(route.startedAt)}</time>` : ''}</metadata>
  ${wpts}
  <trk>
    <name>${xmlEsc(route.name)}</name>
    ${route.notes ? `<desc>${xmlEsc(route.notes)}</desc>\n    ` : ''}<type>${xmlEsc(route.sport || '')}</type>
    ${ext ? `<extensions>${ext}</extensions>` : ''}
    ${trksegs}
  </trk>
</gpx>
`;
}
