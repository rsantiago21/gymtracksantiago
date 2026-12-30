// =========================================================
// js/features/rutas/photos.js
// Fotos de una ruta: las de los puntos (route.waypoints con photo) y las que
// se agregan después desde la galería (route.photos). Una foto agregada solo
// tiene lugar en el mapa si ella misma lo trae y está cerca de la línea.
// =========================================================
import { distM, fmtKm } from './geo.js';
import { wptType } from './gpx.js';

export const NEAR_M = 200;

// Punto de la línea más cercano: { d: metros hasta la línea, at: metros desde el inicio }.
export function nearestOnRoute(segments, lat, lon) {
  let best = null, cum = 0;
  for (const seg of segments) {
    for (let i = 0; i < seg.length; i++) {
      if (i) cum += distM(seg[i - 1], seg[i]);
      const d = distM(seg[i], [lat, lon]);
      if (!best || d < best.d) best = { d, at: cum };
    }
  }
  return best;
}

// Todas las fotos en orden: primero las que tienen lugar, según el recorrido;
// al final las demás, por hora. label es lo que se lee debajo.
export function photosOf(route) {
  const list = [
    ...(route.waypoints || []).filter(w => w.photo).map(w => ({ w, label: w.name || wptType(w.type).label })),
    ...(route.photos || []).map(w => ({ w, own: true, label: '' })),
  ];
  for (const p of list) {
    if (!Number.isFinite(p.w.lat)) continue;
    const n = nearestOnRoute(route.segments, p.w.lat, p.w.lon);
    if (!n) continue;
    p.at = n.at;
    if (p.own) p.label = `A ${fmtKm(n.at)} del inicio`;
  }
  return list.sort((a, b) => (a.at ?? Infinity) - (b.at ?? Infinity) || (a.w.time || 0) - (b.w.time || 0) || 0);
}

// Ficha de una foto nueva a partir de lo que trae el archivo.
export async function photoEntry(file, segments) {
  const meta = await readExif(file).catch(() => null);
  const e = { id: crypto.randomUUID(), photo: true };
  if (meta?.time) e.time = meta.time;
  if (Number.isFinite(meta?.lat) && Number.isFinite(meta?.lon)) {
    const n = nearestOnRoute(segments, meta.lat, meta.lon);
    if (n && n.d <= NEAR_M) { e.lat = +meta.lat.toFixed(6); e.lon = +meta.lon.toFixed(6); }
  }
  return e;
}

// Lugar y hora que guarda la cámara en un JPEG (EXIF).
export async function readExif(file) {
  const v = new DataView(await file.slice(0, 256 * 1024).arrayBuffer());
  if (v.byteLength < 12 || v.getUint16(0) !== 0xFFD8) return null;
  let p = 2;
  while (p + 4 < v.byteLength) {
    const mark = v.getUint16(p), len = v.getUint16(p + 2);
    if ((mark & 0xFF00) !== 0xFF00 || mark === 0xFFDA) return null;
    if (mark === 0xFFE1 && v.getUint32(p + 4) === 0x45786966) return tiff(v, p + 10);
    p += 2 + len;
  }
  return null;
}
function tiff(v, base) {
  const le = v.getUint16(base) === 0x4949;
  const u16 = o => v.getUint16(base + o, le), u32 = o => v.getUint32(base + o, le);
  const dir = at => {
    const out = {};
    for (let i = 0, n = u16(at); i < n; i++) {
      const o = at + 2 + i * 12, type = u16(o + 2), count = u32(o + 4);
      const size = { 1: 1, 2: 1, 3: 2, 4: 4, 5: 8, 7: 1 }[type] * count;
      out[u16(o)] = { type, count, at: size > 4 ? u32(o + 8) : o + 8 };
    }
    return out;
  };
  const str = f => { let s = ''; for (let i = 0; i < f.count; i++) { const c = v.getUint8(base + f.at + i); if (!c) break; s += String.fromCharCode(c); } return s; };
  const deg = f => { const r = i => u32(f.at + i * 8) / (u32(f.at + i * 8 + 4) || 1); return r(0) + r(1) / 60 + r(2) / 3600; };
  const ifd0 = dir(u32(4));
  const res = {};
  if (ifd0[0x8825]) {
    const g = dir(u32(ifd0[0x8825].at));
    if (g[2]?.count === 3 && g[4]?.count === 3) {
      const lat = deg(g[2]) * (g[1] && str(g[1]) === 'S' ? -1 : 1), lon = deg(g[4]) * (g[3] && str(g[3]) === 'W' ? -1 : 1);
      if (Math.abs(lat) <= 90 && Math.abs(lon) <= 180 && (lat || lon)) { res.lat = lat; res.lon = lon; }
    }
  }
  if (ifd0[0x8769]) {
    const e = dir(u32(ifd0[0x8769].at));
    const m = e[0x9003] && /^(\d{4}):(\d\d):(\d\d) (\d\d):(\d\d):(\d\d)/.exec(str(e[0x9003]));
    if (m) {
      const off = e[0x9011] ? str(e[0x9011]).trim() : '';
      const t = Date.parse(`${m[1]}-${m[2]}-${m[3]}T${m[4]}:${m[5]}:${m[6]}${/^[+-]\d\d:\d\d$/.test(off) ? off : ''}`);
      if (Number.isFinite(t)) res.time = t;
    }
  }
  return res;
}
