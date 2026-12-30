// =========================================================
// js/features/rutas/import.js
// Abrir rutas de otras apps: GPX (Wikiloc, Strava, Garmin), KML (Google
// Earth, Wikiloc) y FIT (relojes Garmin, Strava). Todo termina en
// { name, segments, waypoints, typeHint }.
// =========================================================
import { parseGpx, cleanDesc, WPT_TYPES } from './gpx.js';

export const ACCEPT = '.gpx,.kml,.fit,application/gpx+xml,application/vnd.google-earth.kml+xml,application/xml,text/xml,application/octet-stream';

export async function parseRouteFile(file) {
  const name = file.name || '';
  const ext = (name.split('.').pop() || '').toLowerCase();
  const buf = await file.arrayBuffer();
  return parseRouteBuffer(buf, ext);
}

export function parseRouteBuffer(buf, ext = '') {
  const bytes = new Uint8Array(buf);
  if (ext === 'fit' || isFit(bytes)) return parseFit(buf);
  const text = new TextDecoder().decode(bytes);
  if (ext === 'kml' || /<kml[\s>]/i.test(text.slice(0, 2000))) return parseKml(text);
  return parseGpx(text);
}

// ---------- KML ----------
function guessType(text) {
  const t = (text || '').toLowerCase();
  if (/(árbol|arbol|tree)/.test(t)) return 'arbol';
  if (/(cascada|catarata|waterfall)/.test(t)) return 'cascada';
  if (/(agua|río|rio|fuente|water|river)/.test(t)) return 'agua';
  if (/(mirador|vista|viewpoint|summit|cima)/.test(t)) return 'mirador';
  if (/(cruce|junction)/.test(t)) return 'cruce';
  if (/(peligro|danger)/.test(t)) return 'peligro';
  if (/(camp)/.test(t)) return 'campamento';
  return 'otro';
}

const byLocal = (el, tag) => [...el.getElementsByTagName('*')].filter(e => e.localName === tag);
const firstText = (el, tag) => byLocal(el, tag)[0]?.textContent?.trim() || '';

export function parseKml(text) {
  const doc = new DOMParser().parseFromString(text, 'application/xml');
  if (doc.getElementsByTagName('parsererror').length) throw new Error('El archivo no es un KML válido.');
  const segments = [];
  const waypoints = [];
  // gx:Track (con tiempos)
  for (const tr of byLocal(doc, 'Track')) {
    const whens = byLocal(tr, 'when').map(w => Date.parse(w.textContent));
    const coords = byLocal(tr, 'coord').map(c => c.textContent.trim().split(/\s+/).map(Number));
    const pts = coords.map((c, i) => [c[1], c[0], Number.isFinite(c[2]) ? c[2] : null, Number.isFinite(whens[i]) ? whens[i] : null])
      .filter(p => Number.isFinite(p[0]) && Number.isFinite(p[1]));
    if (pts.length > 1) segments.push(pts);
  }
  // LineString (sin tiempos)
  if (!segments.length) {
    for (const ls of byLocal(doc, 'LineString')) {
      const pts = parseCoords(firstText(ls, 'coordinates'));
      if (pts.length > 1) segments.push(pts);
    }
  }
  // Puntos
  for (const pm of byLocal(doc, 'Placemark')) {
    const pt = byLocal(pm, 'Point')[0];
    if (!pt) continue;
    const c = parseCoords(firstText(pt, 'coordinates'))[0];
    if (!c) continue;
    const name = [...pm.children].find(e => e.localName === 'name')?.textContent?.trim() || '';
    const desc = [...pm.children].find(e => e.localName === 'description')?.textContent?.replace(/<[^>]+>/g, ' ').trim().slice(0, 300) || '';
    waypoints.push({ id: crypto.randomUUID(), lat: c[0], lon: c[1], ele: c[2], time: null, name, desc, type: guessType(name) });
  }
  if (!segments.length && !waypoints.length) throw new Error('El KML no tiene ruta ni puntos.');
  const docName = byLocal(doc, 'Document')[0];
  const name = docName ? ([...docName.children].find(e => e.localName === 'name')?.textContent?.trim() || '') : '';
  // La descripción del documento o, si no, la de la línea.
  const childDesc = el => el ? [...el.children].find(e => e.localName === 'description')?.textContent || '' : '';
  const linePm = byLocal(doc, 'Placemark').find(pm => byLocal(pm, 'LineString').length || byLocal(pm, 'Track').length);
  const notes = cleanDesc(childDesc(docName) || childDesc(linePm), name);
  return { name, notes, segments, waypoints, typeHint: '' };
}

function parseCoords(s) {
  return (s || '').trim().split(/\s+/).map(t => t.split(',').map(Number))
    .filter(c => Number.isFinite(c[0]) && Number.isFinite(c[1]) && Math.abs(c[1]) <= 90)
    .map(c => [c[1], c[0], Number.isFinite(c[2]) ? c[2] : null, null]);
}

// ---------- FIT (formato binario de Garmin) ----------
function isFit(b) {
  return b.length >= 12 && b[8] === 0x2E && b[9] === 0x46 && b[10] === 0x49 && b[11] === 0x54; // ".FIT"
}

const FIT_EPOCH = 631065600;          // 1989-12-31 en segundos Unix
const SEMI = 180 / 2 ** 31;
const FIT_SPORT = { 1: 'correr', 2: 'bici', 11: 'caminata', 17: 'senderismo' };
const FIT_POINT_TYPE = { 1: 'mirador', 2: 'agua', 3: 'peligro', 6: 'cruce' };

export function parseFit(buf) {
  const dv = new DataView(buf);
  const headerSize = dv.getUint8(0);
  if (dv.byteLength < 14 || !isFit(new Uint8Array(buf, 0, 12))) throw new Error('El archivo no es un FIT válido.');
  const dataSize = dv.getUint32(4, true);
  const end = Math.min(dv.byteLength, headerSize + dataSize);
  const defs = {};
  const points = [];
  const waypoints = [];
  let sport = '';
  let lastTs = 0;
  let pos = headerSize;

  const read = (size, base, little, at) => {
    // base types: 0x83 sint16, 0x84 uint16, 0x85 sint32, 0x86 uint32, 0x01 sint8, 0x02 uint8, 0x07 string
    const t = base & 0x1F;
    if (t === 7) {
      let s = '';
      for (let i = 0; i < size; i++) { const c = dv.getUint8(at + i); if (!c) break; s += String.fromCharCode(c); }
      try { return decodeURIComponent(escape(s)); } catch { return s; }
    }
    if (size === 1) return t === 1 ? dv.getInt8(at) : dv.getUint8(at);
    if (size === 2) return t === 3 ? dv.getInt16(at, little) : dv.getUint16(at, little);
    if (size === 4) return t === 5 ? dv.getInt32(at, little) : dv.getUint32(at, little);
    return null;
  };

  while (pos < end) {
    const h = dv.getUint8(pos++);
    if (h & 0x80) {                                   // marca de tiempo comprimida
      const local = (h >> 5) & 0x03;
      const offset = h & 0x1F;
      let ts = (lastTs & ~0x1F) + offset;
      if (offset < (lastTs & 0x1F)) ts += 0x20;
      lastTs = ts;
      const def = defs[local];
      if (!def) throw new Error('FIT dañado.');
      pos = readData(def, pos, ts);
      continue;
    }
    const local = h & 0x0F;
    if (h & 0x40) {                                   // definición
      const hasDev = !!(h & 0x20);
      pos++;                                          // reservado
      const little = dv.getUint8(pos++) === 0;
      const global = dv.getUint16(pos, little); pos += 2;
      const n = dv.getUint8(pos++);
      const fields = [];
      for (let i = 0; i < n; i++) {
        fields.push({ num: dv.getUint8(pos), size: dv.getUint8(pos + 1), base: dv.getUint8(pos + 2) });
        pos += 3;
      }
      let devSize = 0;
      if (hasDev) {
        const nd = dv.getUint8(pos++);
        for (let i = 0; i < nd; i++) { devSize += dv.getUint8(pos + 1); pos += 3; }
      }
      defs[local] = { global, little, fields, devSize };
      continue;
    }
    const def = defs[local];
    if (!def) throw new Error('FIT dañado.');
    pos = readData(def, pos, null);
  }

  function readData(def, at, compressedTs) {
    const v = {};
    for (const f of def.fields) {
      if (at + f.size > dv.byteLength) break;
      v[f.num] = read(f.size, f.base, def.little, at);
      at += f.size;
    }
    at += def.devSize;
    if (v[253] != null && v[253] !== 0xFFFFFFFF) lastTs = v[253];
    const ts = v[253] != null && v[253] !== 0xFFFFFFFF ? v[253] : compressedTs;
    if (def.global === 20) {                          // record (punto)
      const lat = v[0], lon = v[1];
      if (lat != null && lon != null && lat !== 0x7FFFFFFF && lon !== 0x7FFFFFFF) {
        let ele = null;
        if (v[78] != null && v[78] !== 0xFFFFFFFF) ele = v[78] / 5 - 500;
        else if (v[2] != null && v[2] !== 0xFFFF) ele = v[2] / 5 - 500;
        points.push([lat * SEMI, lon * SEMI, ele, ts != null ? (ts + FIT_EPOCH) * 1000 : null]);
      }
    } else if (def.global === 32) {                   // course point (punto con nombre)
      const lat = v[2], lon = v[3];
      if (lat != null && lon != null && lat !== 0x7FFFFFFF && lon !== 0x7FFFFFFF) {
        const name = typeof v[6] === 'string' ? v[6] : '';
        waypoints.push({ id: crypto.randomUUID(), lat: lat * SEMI, lon: lon * SEMI, ele: null,
          time: v[1] != null && v[1] !== 0xFFFFFFFF ? (v[1] + FIT_EPOCH) * 1000 : null,
          name, desc: '', type: FIT_POINT_TYPE[v[5]] || (WPT_TYPES[name] ? name : 'otro') });
      }
    } else if (def.global === 18 && v[5] != null) {   // session: deporte
      sport = FIT_SPORT[v[5]] || sport;
    }
    return at;
  }

  if (!points.length && !waypoints.length) throw new Error('El FIT no tiene puntos con GPS.');
  return { name: '', segments: points.length ? [points] : [], waypoints, typeHint: sport };
}
