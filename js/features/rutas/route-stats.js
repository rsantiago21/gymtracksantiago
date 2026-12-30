// =========================================================
// js/features/rutas/route-stats.js
// Datos de la pantalla de una ruta guardada: tiempos confiables,
// velocidad máxima, tipo de ruta, dificultad estimada y perfil de altura.
// Regla: lo que el archivo no trae se deja en null y la pantalla no lo
// muestra. Nunca se inventa un número.
// =========================================================
import { distM, sportOf, routeStats } from './geo.js';

const DAY = 86400000;
const hasT = p => p[3] != null && Number.isFinite(p[3]);
const hasE = p => p[2] != null && Number.isFinite(p[2]);

// ---------- Tiempos ----------
// Un archivo importado puede venir sin horas o con horas de relleno (todas
// iguales, un segundo por punto, 1970...). Si no son creíbles no se usan.
export function timesOk(segments, sport) {
  const flat = segments.flat();
  if (flat.length < 2) return false;
  const pts = flat.filter(hasT);
  if (pts.length < flat.length * 0.9) return false;
  const first = pts[0][3], last = pts.at(-1)[3];
  if (first < Date.UTC(1990, 0, 1) || last > Date.now() + DAY || last - first < 10000) return false;
  let back = 0, sameDt = 0, dist = 0;
  const dt0 = pts[1][3] - pts[0][3];
  for (let i = 1; i < pts.length; i++) {
    const dt = pts[i][3] - pts[i - 1][3];
    if (dt < 0) back++;
    if (dt === dt0) sameDt++;
    dist += distM(pts[i - 1], pts[i]);
  }
  if (back > pts.length * 0.02) return false;
  const avg = dist / ((last - first) / 1000);
  if (avg > 14) return false;                       // más de 50 km/h de promedio: no es una ruta a pie ni en bici
  // Todos los puntos a la misma distancia en tiempo y a una velocidad
  // imposible para el deporte: son horas puestas por un programa.
  if (sameDt >= (pts.length - 1) * 0.98 && avg > sportOf(sport).maxSpeed) return false;
  return true;
}

// { start, end, moving, total } o null si la ruta no trae tiempos.
export function timing(route, st = route.stats || routeStats(route.segments)) {
  const light = !!route.light;                      // solo la línea: valen los números de la cuenta
  if (!light && route.source === 'imported' && !timesOk(route.segments, route.sport)) return null;
  if (!(st.movingTime > 0) && !(st.totalTime > 0)) return null;
  const ts = light ? [] : route.segments.flat().filter(hasT);
  const start = route.startedAt || ts[0]?.[3] || null;
  const span = ts.length > 1 ? (ts.at(-1)[3] - Math.min(start ?? Infinity, ts[0][3])) / 1000 : 0;
  // De punta a punta, con las paradas y las pausas (como en Wikiloc).
  const total = Math.max(span, st.totalTime || 0, st.movingTime || 0);
  return { start, end: start != null ? start + total * 1000 : null, moving: st.movingTime || 0, total };
}

// ---------- Velocidad máxima ----------
// La más alta sostenida un minuto a pie (30 s corriendo, 20 s en bici: con
// menos tiempo, el error del GPS la infla), en línea recta entre el
// principio y el final de esa ventana. Antes se quitan los puntos sueltos
// con la mediana de 5 lecturas, y no se usa ninguna ventana con un salto
// imposible. Si los datos no alcanzan o el resultado no es creíble para el
// deporte, devuelve null.
export function maxSpeed(segments, sport, movingTime = 0) {
  const lim = sportOf(sport).maxSpeed;
  const WIN = sport === 'bici' ? 20 : sport === 'correr' ? 30 : 60;
  let best = 0, covered = 0;
  const med = (a, b, c, d, e) => [a, b, c, d, e].sort((x, y) => x - y)[2];
  for (const seg of segments) {
    const raw = seg.filter(hasT);
    if (raw.length < 6) continue;
    const pts = raw.map((p, i) => i < 2 || i > raw.length - 3 ? p
      : [med(raw[i - 2][0], raw[i - 1][0], p[0], raw[i + 1][0], raw[i + 2][0]),
         med(raw[i - 2][1], raw[i - 1][1], p[1], raw[i + 1][1], raw[i + 2][1]), p[2], p[3]]);
    // bad[i]: cuántos saltos imposibles hubo hasta el punto i
    const bad = [0];
    for (let i = 1; i < raw.length; i++) {
      const dt = (raw[i][3] - raw[i - 1][3]) / 1000, d = distM(raw[i - 1], raw[i]);
      bad.push(bad[i - 1] + (dt <= 0 || (d > 15 && d / dt > lim * 1.5) ? 1 : 0));
    }
    let j = 0, lastEnd = -Infinity;
    for (let i = 2; i < pts.length - 2; i++) {
      if (j < i) j = i;
      while (j < pts.length - 3 && (pts[j][3] - pts[i][3] < WIN * 1000 || j - i < 3)) j++;
      const dt = (pts[j][3] - pts[i][3]) / 1000;
      if (dt < WIN || dt > 90 || j - i < 3) continue;
      if (bad[Math.min(raw.length - 1, j + 2)] - bad[i - 2]) continue;   // la mediana mira 2 puntos más
      best = Math.max(best, distM(pts[i], pts[j]) / dt);
      const from = Math.max(lastEnd, pts[i][3]);
      if (pts[j][3] > from) covered += (pts[j][3] - from) / 1000;
      lastEnd = Math.max(lastEnd, pts[j][3]);
    }
  }
  if (!best || best > lim) return null;
  if (movingTime && covered < movingTime * 0.5) return null;   // casi toda la ruta quedó sin medir
  return best;
}

// ---------- Tipo de ruta ----------
// 'Circular', 'Ida y vuelta' o 'Solo ida'. null si es muy corta para saberlo.
export function routeType(segments) {
  const flat = segments.flat();
  if (flat.length < 4) return null;
  // Un punto cada tanto, para no comparar miles.
  const cum = [0];
  for (let i = 1; i < flat.length; i++) cum.push(cum[i - 1] + distM(flat[i - 1], flat[i]));
  const total = cum.at(-1);
  if (total < 300) return null;
  const gap = distM(flat[0], flat.at(-1));
  if (gap > Math.min(400, Math.max(100, total * 0.08))) return 'Solo ida';
  const N = 200, S = [];
  for (let k = 0, i = 0; k <= N; k++) {
    const d = total * k / N;
    while (i < flat.length - 2 && cum[i + 1] < d) i++;
    const f = cum[i + 1] > cum[i] ? Math.min(1, (d - cum[i]) / (cum[i + 1] - cum[i])) : 0;
    S.push([flat[i][0] + (flat[i + 1][0] - flat[i][0]) * f, flat[i][1] + (flat[i + 1][1] - flat[i][1]) * f]);
  }
  const half = N / 2, step = total / N;
  // La vuelta pasa por el mismo camino, en sentido contrario.
  const tol = 35 + step / 2;
  let near = 0, back = 0, moves = 0, prev = null;
  for (let k = half; k <= N; k++) {
    let best = Infinity, at = 0;
    for (let i = 0; i <= half; i++) { const d = distM(S[k], S[i]); if (d < best) { best = d; at = i; } }
    if (best > tol) { prev = null; continue; }
    near++;
    if (prev != null && at !== prev) { moves++; if (at < prev) back++; }
    prev = at;
  }
  return near >= (half + 1) * 0.75 && back >= moves * 0.7 ? 'Ida y vuelta' : 'Circular';
}

// ---------- Dificultad ----------
// Un cálculo simple, no una nota de seguridad: kilómetros + 1 km por cada
// 100 m de subida + medio km extra por cada km muy empinado (más de 15 %).
// En bici, 4 km cuentan como 1 a pie.
export const DIFFICULTIES = {
  facil:       { label: 'Fácil',       color: '#4ade80', upTo: 8 },
  moderada:    { label: 'Moderada',    color: '#ffd166', upTo: 16 },
  dificil:     { label: 'Difícil',     color: '#ff9f4a', upTo: 36 },
  muy_dificil: { label: 'Muy difícil', color: '#ff6b6b', upTo: Infinity },
};
export const isDifficulty = k => Object.hasOwn(DIFFICULTIES, k ?? '');

// null si la ruta no trae alturas: solo con la distancia engañaría.
export function estimateDifficulty({ distance, gain, steepM = 0, sport, hasEle }) {
  if (!hasEle || !(distance > 0)) return null;
  const k = sport === 'bici' ? 4 : 1;
  const km = distance / 1000 / k, steep = steepM / 1000 / k;
  const effort = km + gain / 100 + steep * 0.5;
  const level = Object.keys(DIFFICULTIES).find(x => effort < DIFFICULTIES[x].upTo);
  const reasons = [
    { icon: 'dist', text: km < 6 ? 'Distancia corta' : km < 12 ? 'Distancia media' : 'Distancia larga' },
    { icon: 'gain', text: gain < 250 ? 'Poca subida' : gain < 600 ? 'Subida media' : 'Mucha subida' },
  ];
  if (steepM >= 300 && steepM >= distance * 0.15) reasons.push({ icon: 'steep', text: 'Partes muy empinadas' });
  return { level, reasons };
}

// ---------- Perfil de altura ----------
// { total, min, max, pts: [[distancia, altura, lat, lon]] } o null.
// Las pausas (cortes entre tramos) no suman distancia, igual que en la línea.
export function profileData(segments) {
  const pts = [];
  let d = 0;
  for (const seg of segments) {
    const s = seg.filter(hasE);
    for (let i = 0; i < s.length; i++) {
      if (i) d += distM(s[i - 1], s[i]);
      pts.push([d, s[i][2], s[i][0], s[i][1]]);
    }
  }
  if (pts.length < 2 || !(d > 0)) return null;
  let min = pts[0], max = pts[0];
  for (const p of pts) { if (p[1] < min[1]) min = p; if (p[1] > max[1]) max = p; }
  return { total: d, min: min[1], max: max[1], pts };
}

// Altura y lugar a una distancia del inicio.
export function profileAt(prof, d) {
  const { pts } = prof;
  let lo = 0, hi = pts.length - 1;
  while (hi - lo > 1) { const m = (lo + hi) >> 1; if (pts[m][0] <= d) lo = m; else hi = m; }
  const a = pts[lo], b = pts[hi];
  const f = b[0] > a[0] ? Math.max(0, Math.min(1, (d - a[0]) / (b[0] - a[0]))) : 0;
  const mix = i => a[i] + (b[i] - a[i]) * f;
  return { d: mix(0), ele: mix(1), lat: mix(2), lon: mix(3) };
}

// Menos puntos para dibujar, sin perder los picos: de cada pedacito quedan
// el más alto y el más bajo.
export function thinProfile(prof, n = 180) {
  const { pts, total } = prof;
  if (pts.length <= n * 2) return pts;
  const out = [pts[0]];
  let i = 0;
  for (let k = 1; k <= n; k++) {
    const end = total * k / n;
    let lo = null, hi = null;
    for (; i < pts.length && pts[i][0] <= end; i++) {
      if (!lo || pts[i][1] < lo[1]) lo = pts[i];
      if (!hi || pts[i][1] > hi[1]) hi = pts[i];
    }
    if (lo) out.push(...(lo === hi ? [lo] : lo[0] < hi[0] ? [lo, hi] : [hi, lo]));
  }
  out.push(pts.at(-1));
  return out;
}

// ---------- Formato ----------
export const fmtKmh = ms => `${(ms * 3.6).toFixed(1).replace('.', ',')} km/h`;
export const fmtDate = ms => new Date(ms).toLocaleDateString('es-CR', { day: 'numeric', month: 'short', year: 'numeric' });
export function fmtHour(ms) {
  const d = new Date(ms), h = d.getHours();
  return `${h % 12 || 12}:${String(d.getMinutes()).padStart(2, '0')} ${h < 12 ? 'am' : 'pm'}`;
}
