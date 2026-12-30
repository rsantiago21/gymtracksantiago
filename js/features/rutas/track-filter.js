// =========================================================
// js/features/rutas/track-filter.js
// Filtro de la línea que se graba: quieto, el GPS "baila" unos metros
// (más con mala señal) y eso sumaba distancia, ritmo y subida falsos
// (Santiago, 29 dic: "dice que caminé 6 metros", "y la elevación").
//
// Cómo decide:
// - Quieto: el último punto de la línea es el promedio de las lecturas
//   (pesadas por su precisión). No se agregan puntos: no suma nada.
// - Para pasar a "en movimiento" la posición suavizada (últimas lecturas)
//   tiene que alejarse de ese promedio más que el error del GPS
//   (1,5 × la precisión, mínimo 6 m) en 3 lecturas seguidas, o la
//   velocidad del GPS dice que te movés. La línea sale desde donde estabas,
//   así no se pierden los primeros metros.
// - En movimiento: un punto nuevo cada vez que avanzás más que la
//   precisión (mínimo 5 m), con la posición y la altura suavizadas.
// - Al parar (20 s dentro de un círculo del tamaño del error), el último
//   punto pasa a ser el promedio de donde paraste: los metros entre el
//   último punto y donde quedaste se cuentan.
// - La altura del GPS es peor que la posición: se promedia y solo cambia
//   con puntos nuevos de movimiento, y la subida usa un umbral (geo.js).
// Lo mismo va en la app de iPhone (RouteRecorder.swift).
// =========================================================
import { distM } from './geo.js';

const W = r => 1 / Math.max(3, r.acc || 10) ** 2;
function wmean(list) {
  let sw = 0, la = 0, lo = 0, ew = 0, el = 0, acc = 0;
  for (const r of list) {
    const w = W(r);
    sw += w; la += r.lat * w; lo += r.lon * w; acc += (r.acc || 10);
    if (r.ele != null && Number.isFinite(r.ele)) {
      const we = 1 / Math.max(3, r.altAcc || (r.acc || 10) * 1.5) ** 2;
      ew += we; el += r.ele * we;
    }
  }
  return { lat: la / sw, lon: lo / sw, ele: ew ? el / ew : null, acc: acc / list.length };
}
const pt = (p, t) => [p.lat, p.lon, p.ele, t];

export function createTrackFilter() {
  let seg = null, mode = 'still', cluster = [], recent = [], hist = [], out = 0, stillSince = 0, A0 = null, drifting = false, stillT = null, stopped = 0, curStop = null;
  let eleS = null, eleT = 0;
  const altAccs = [];
  const f = { mode: 'still', lastMoveAt: 0 };
  // Umbral de la subida: la mitad del error típico de la altura (mínimo 3 m).
  f.climbThreshold = () => {
    if (!altAccs.length) return 3;
    const a = altAccs.slice().sort((x, y) => x - y)[Math.floor(altAccs.length / 2)];
    return Math.max(3, Math.min(25, a * 0.75));
  };
  const smoothEle = (r) => {   // altura suavizada (unos 30 s)
    if (r.ele == null || !Number.isFinite(r.ele)) return eleS;
    if (eleS == null) { eleS = r.ele; eleT = r.time; return eleS; }
    const k = 1 - Math.exp(-Math.max(0, r.time - eleT) / 30000);
    eleS += (r.ele - eleS) * k; eleT = r.time;
    return eleS;
  };

  // Tiempo parado (paradas de más de 20 s), para el tiempo en movimiento.
  f.stoppedMs = (now = Date.now()) => stopped + (curStop != null && now - curStop > 20000 ? now - curStop : 0);
  // Al pausar: la parada en curso se cierra.
  f.end = (now = Date.now()) => { stopped = f.stoppedMs(now); curStop = null; seg = null; };

  f.begin = (segment, now = Date.now()) => {
    seg = segment; mode = 'still'; cluster = []; recent = []; hist = []; out = 0; stillSince = now; A0 = null; drifting = false; stillT = null; curStop = now;
    f.mode = mode; f.lastMoveAt = now; f._anchorIdx = -1;
  };

  // r = { lat, lon, ele, acc, altAcc, speed, time }. Devuelve true si la línea cambió.
  f.push = (r) => {
    if (!seg) return false;
    recent.push(r); while (recent.length > 5 || (recent.length > 1 && r.time - recent[0].time > 8000)) recent.shift();
    hist.push(r); while (hist.length > 1 && r.time - hist[0].time > 20000) hist.shift();
    const S = wmean(recent);
    const sEle = smoothEle(r);
    if (r.ele != null) { altAccs.push(r.altAcc || (r.acc || 10) * 1.5); if (altAccs.length > 600) altAccs.shift(); }

    if (mode === 'still') {
      cluster.push(r); if (cluster.length > 400) cluster.shift();
      // El ancla no usa los últimos 5 s: pueden ser los primeros pasos.
      const settled = cluster.filter(c => r.time - c.time > 5000);
      const A = wmean(settled.length >= 2 ? settled : cluster);
      const startT = stillT ?? cluster[0].time;
      // Si el promedio se va corriendo (caminás muy despacio con mala señal),
      // no es una parada: queda fijo el punto donde estabas y el promedio
      // sigue con la hora actual, así cuentan la distancia y el tiempo.
      const tol = Math.max(6, A.acc);
      if (!drifting) {
        if (!A0 || r.time - cluster[0].time < 20000) A0 = A;   // se afina 20 s y queda fijo
        else if (distM([A0.lat, A0.lon], [A.lat, A.lon]) > tol && distM([A0.lat, A0.lon], Object.values(wmean(hist))) > 2.5 * tol) {
          drifting = true; curStop = null;   // no era una parada
          if (f._anchorIdx === seg.length - 1) seg[seg.length - 1] = pt(A0, startT);
          else seg.push(pt(A0, startT));
          f._anchorIdx = -1;
        }
      }
      // Corriéndose: el punto vivo sigue las lecturas de los últimos 20 s.
      const live = drifting ? wmean(hist) : A;
      const tA = drifting ? r.time : startT;
      if (!seg.length || f._anchorIdx !== seg.length - 1) { seg.push(pt(live, tA)); f._anchorIdx = seg.length - 1; }
      else seg[seg.length - 1] = pt(live, tA);
      const dS = distM([A.lat, A.lon], [S.lat, S.lon]);
      const T = Math.max(8, 2 * S.acc);
      const bySpeed = r.speed != null && r.speed >= 0.7 && S.acc <= 15 && dS > Math.max(4, S.acc);
      out = (dS > T || bySpeed) ? out + 1 : 0;
      if (out >= 4) {
        const lastStill = cluster.filter(c => distM([A.lat, A.lon], [c.lat, c.lon]) <= T).at(-1);
        if (curStop != null && lastStill && lastStill.time - curStop > 20000) stopped += lastStill.time - curStop;
        curStop = null;
        if (!drifting && lastStill && r.time - stillSince > 30000) seg.push(pt(A, lastStill.time)); // salida (la parada no cuenta como movimiento)
        eleS = A.ele ?? eleS;
        seg.push(pt({ ...S, ele: sEle }, r.time));
        mode = 'moving'; cluster = []; out = 0; f._anchorIdx = -1; f.lastMoveAt = r.time; A0 = null; drifting = false; stillT = null;
      }
      f.mode = mode;
      return true;
    }

    // En movimiento
    const last = seg.at(-1);
    let changed = false;
    if (distM(last, [S.lat, S.lon]) >= Math.max(5, S.acc)) {
      seg.push(pt({ ...S, ele: sEle }, r.time)); f.lastMoveAt = r.time; changed = true;
    }
    if (hist.length >= 5 && r.time - hist[0].time >= 18000) {
      const C = wmean(hist);
      const rad = Math.max(5, 0.8 * C.acc);
      const half = Math.floor(hist.length / 2);
      const drift = distM(Object.values(wmean(hist.slice(0, half))), Object.values(wmean(hist.slice(half))));
      if (drift < Math.max(4, 0.5 * C.acc) && hist.every(h => distM([C.lat, C.lon], [h.lat, h.lon]) <= rad)) {
        mode = 'still'; cluster = hist.slice(); out = 0; stillSince = r.time; A0 = null; drifting = false;
        // Llegaste más o menos a la mitad de esos 20 s (y después del último punto).
        stillT = Math.max((last[3] || 0) + 1000, cluster[0].time + (r.time - cluster[0].time) / 2);
        const A = wmean(cluster);
        seg.push(pt(A, stillT)); f._anchorIdx = seg.length - 1; curStop = stillT;
        changed = true;
      }
    }
    f.mode = mode;
    return changed;
  };
  return f;
}
