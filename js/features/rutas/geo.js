// =========================================================
// js/features/rutas/geo.js
// Cuentas de rutas: distancia, tiempos, subida y bajada, formato.
// Un punto es [lat, lon, ele|null, tiempoMs|null].
// =========================================================

const R = 6371008.8; // radio medio de la Tierra en metros

export function distM(a, b) {
  const toRad = Math.PI / 180;
  const dLat = (b[0] - a[0]) * toRad;
  const dLon = (b[1] - a[1]) * toRad;
  const la1 = a[0] * toRad, la2 = b[0] * toRad;
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(la1) * Math.cos(la2) * Math.sin(dLon / 2) ** 2;
  return 2 * R * Math.asin(Math.min(1, Math.sqrt(h)));
}

// Deportes: velocidad máxima creíble (m/s) para descartar saltos del GPS,
// y si se muestra ritmo (min/km) o velocidad (km/h).
export const SPORTS = {
  caminata:   { label: 'Caminata',   maxSpeed: 4,  pace: true,  autoPause: false },
  senderismo: { label: 'Senderismo', maxSpeed: 4,  pace: true,  autoPause: false },
  correr:     { label: 'Correr',     maxSpeed: 9,  pace: true,  autoPause: true },
  bici:       { label: 'Bici',       maxSpeed: 25, pace: false, autoPause: true },
};
export function sportOf(key) { return SPORTS[key] || SPORTS.senderismo; }

// Ritmo (min/km) o velocidad (km/h): se puede cambiar por deporte.
const UNITS_KEY = 'gymtrack_rutas_unidades';
function unitPrefs() { try { return JSON.parse(localStorage.getItem(UNITS_KEY) || '{}'); } catch { return {}; } }
export function usesPace(key) {
  const p = unitPrefs()[key];
  return p ? p === 'pace' : sportOf(key).pace;
}
export function togglePace(key) {
  const prefs = unitPrefs();
  prefs[key] = usesPace(key) ? 'speed' : 'pace';
  try { localStorage.setItem(UNITS_KEY, JSON.stringify(prefs)); } catch {}
}

// Crédito del satélite escrito en el video y la imagen (Ajustes > Rutas).
const CREDIT_KEY = 'gymtrack_rutas_credito';
export function creditOn() { try { return localStorage.getItem(CREDIT_KEY) !== '0'; } catch { return true; } }
export function setCreditOn(on) { try { localStorage.setItem(CREDIT_KEY, on ? '1' : '0'); } catch {} }

// Subida y bajada con un umbral para no sumar el ruido de la altura.
export function climb(points, threshold = 3) {
  let gain = 0, loss = 0, ref = null;
  for (const p of points) {
    const e = p[2];
    if (e == null || !Number.isFinite(e)) continue;
    if (ref == null) { ref = e; continue; }
    const d = e - ref;
    if (d >= threshold) { gain += d; ref = e; }
    else if (d <= -threshold) { loss -= d; ref = e; }
  }
  return { gain, loss };
}

// Estadísticas de una ruta con varios tramos (las pausas cortan tramos).
export function routeStats(segments) {
  let distance = 0, moving = 0, first = null, last = null;
  const all = [];
  for (const seg of segments) {
    for (let i = 0; i < seg.length; i++) {
      const p = seg[i];
      all.push(p);
      if (p[3] != null) { if (first == null) first = p[3]; last = p[3]; }
      if (i === 0) continue;
      const q = seg[i - 1];
      const d = distM(q, p);
      distance += d;
      if (p[3] != null && q[3] != null) {
        const dt = (p[3] - q[3]) / 1000;
        // Cuenta como "en movimiento" si avanzó algo (archivos de Wikiloc pueden traer un punto cada minuto).
        if (dt > 0 && dt <= 120 && d / dt > 0.3) moving += dt;
      }
    }
  }
  const { gain, loss } = climb(all);
  const eles = all.map(p => p[2]).filter(e => e != null && Number.isFinite(e));
  return {
    distance,
    movingTime: moving,
    totalTime: first != null && last != null ? (last - first) / 1000 : 0,
    gain, loss,
    maxEle: eles.length ? Math.max(...eles) : null,
    minEle: eles.length ? Math.min(...eles) : null,
    points: all.length,
  };
}

export function bounds(segments, waypoints = []) {
  let minLat = 90, maxLat = -90, minLon = 180, maxLon = -180, n = 0;
  const add = (lat, lon) => {
    if (!Number.isFinite(lat) || !Number.isFinite(lon)) return;
    n++;
    if (lat < minLat) minLat = lat; if (lat > maxLat) maxLat = lat;
    if (lon < minLon) minLon = lon; if (lon > maxLon) maxLon = lon;
  };
  segments.forEach(s => s.forEach(p => add(p[0], p[1])));
  waypoints.forEach(w => add(w.lat, w.lon));
  return n ? [[minLon, minLat], [maxLon, maxLat]] : null;
}

// Copia liviana de la línea para dibujar (Douglas-Peucker sencillo, en metros).
export function simplify(points, tolM = 4) {
  if (points.length < 3) return points.slice();
  const keep = new Uint8Array(points.length);
  keep[0] = keep[points.length - 1] = 1;
  const stack = [[0, points.length - 1]];
  const cosLat = Math.cos(points[0][0] * Math.PI / 180);
  const xy = p => [p[1] * 111320 * cosLat, p[0] * 110540];
  while (stack.length) {
    const [a, b] = stack.pop();
    const A = xy(points[a]), B = xy(points[b]);
    const dx = B[0] - A[0], dy = B[1] - A[1];
    const len2 = dx * dx + dy * dy || 1e-9;
    let maxD = 0, idx = -1;
    for (let i = a + 1; i < b; i++) {
      const P = xy(points[i]);
      let t = ((P[0] - A[0]) * dx + (P[1] - A[1]) * dy) / len2;
      t = Math.max(0, Math.min(1, t));
      const ex = A[0] + t * dx - P[0], ey = A[1] + t * dy - P[1];
      const d = Math.sqrt(ex * ex + ey * ey);
      if (d > maxD) { maxD = d; idx = i; }
    }
    if (maxD > tolM && idx > 0) { keep[idx] = 1; stack.push([a, idx], [idx, b]); }
  }
  return points.filter((_, i) => keep[i]);
}

// ---- Formato ----
export function fmtKm(m) {
  if (!Number.isFinite(m)) return '0 m';
  return m < 1000 ? `${Math.round(m)} m` : `${(m / 1000).toFixed(m < 10000 ? 2 : 1).replace('.', ',')} km`;
}
export function fmtDuration(s) {
  s = Math.max(0, Math.round(s || 0));
  const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), sec = s % 60;
  return h ? `${h}:${String(m).padStart(2, '0')}:${String(sec).padStart(2, '0')}` : `${m}:${String(sec).padStart(2, '0')}`;
}
export function fmtPaceOrSpeed(distance, seconds, sportKey) {
  // Con menos de 50 m el ritmo no dice nada (y el GPS lo vuelve loco).
  if (!distance || !seconds || distance < 50) return usesPace(sportKey) ? '–:– /km' : '0 km/h';
  if (usesPace(sportKey)) {
    const secPerKm = seconds / (distance / 1000);
    if (!Number.isFinite(secPerKm) || secPerKm > 5999) return '–:– /km';
    return `${Math.floor(secPerKm / 60)}:${String(Math.round(secPerKm % 60)).padStart(2, '0')} /km`;
  }
  return `${((distance / 1000) / (seconds / 3600)).toFixed(1).replace('.', ',')} km/h`;
}
export function fmtM(m) { return m == null ? '–' : `${Math.round(m)} m`; }
