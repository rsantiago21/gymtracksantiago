// =========================================================
// js/features/apnea/tables.js
// Cálculo de tablas de apnea (CO2 y O2) a partir del récord.
// Sin DOM: se puede probar suelto.
//
//  - Tabla CO2: la apnea es fija (por defecto 50 % del récord) y la
//    respiración entre apneas va bajando de 2:00 a 0:15 (15 s menos por
//    ronda). Entrena aguantar la acumulación de CO2.
//  - Tabla O2: la respiración es fija (2:00) y la apnea va subiendo del
//    40 % al 80 % del récord (por defecto). Entrena aguantar con menos O2.
// Las apneas nunca pasan del 85 % del récord.
// También: la preparación del récord y a qué segundo suena cada aviso.
// =========================================================

export const DEFAULT_PREFS = {
  rounds: 8,          // rondas por tabla
  co2Pct: 50,         // apnea fija de la tabla CO2 (% del récord)
  co2BreathStart: 120,// respiración de la primera ronda CO2 (s)
  co2BreathStep: 15,  // cuánto baja la respiración por ronda (s)
  co2BreathMin: 15,   // respiración mínima CO2 (s)
  o2StartPct: 40,     // primera apnea de la tabla O2 (% del récord)
  o2MaxPct: 80,       // última apnea de la tabla O2 (% del récord)
  o2Breath: 120,      // respiración fija O2 (s)
  prepSec: 120,       // respiración antes de la prueba de récord (s)
  voice: true,        // avisos de voz con la pantalla encendida
  relaxSec: 120,      // relajación antes de la tabla (s); 0 = sin ella
  warmHolds: 2,       // apneas suaves antes de la apnea máxima (0 a 3)
  finalSec: 240,      // descanso antes de la apnea máxima, si hubo apneas suaves (s)
  // Avisos (ver cueTimes). Santiago, 31 dic: los dos primeros encendidos.
  cueBefore: 10,      // pitido tantos segundos antes de aguantar; 0 = no
  cueHalf: true,      // a la mitad de la apnea (en el récord, a la mitad de tu récord)
  cueLeft: 0,         // pitido tantos segundos antes de respirar; 0 = no
  cueEvery: 0,        // en las tablas, un pitido cada tantos segundos de apnea; 0 = no
  cueTicks: true,     // los últimos 3 segundos de cada fase
  cueMinute: true,    // cada minuto en la apnea máxima
  cueBest: false,     // al pasar tu récord
  cueMarks: []        // los suyos: segundos desde que empieza la apnea
};

export const MAX_MARKS = 5;

const MAX_PCT = 85;

const clamp = (v, a, b) => Math.min(b, Math.max(a, v));
const round5 = s => Math.max(5, Math.round(s / 5) * 5);

export function normalizePrefs(p = {}) {
  const d = DEFAULT_PREFS;
  const n = (v, def, a, b) => {
    const x = Number(v);
    return Number.isFinite(x) ? clamp(Math.round(x), a, b) : def;
  };
  const out = {
    rounds: n(p.rounds, d.rounds, 3, 12),
    co2Pct: n(p.co2Pct, d.co2Pct, 20, MAX_PCT),
    co2BreathStart: n(p.co2BreathStart, d.co2BreathStart, 30, 300),
    co2BreathStep: n(p.co2BreathStep, d.co2BreathStep, 0, 60),
    co2BreathMin: n(p.co2BreathMin, d.co2BreathMin, 5, 120),
    o2StartPct: n(p.o2StartPct, d.o2StartPct, 20, MAX_PCT),
    o2MaxPct: n(p.o2MaxPct, d.o2MaxPct, 20, MAX_PCT),
    o2Breath: n(p.o2Breath, d.o2Breath, 30, 300),
    prepSec: n(p.prepSec, d.prepSec, 30, 300),
    voice: p.voice !== false,
    relaxSec: n(p.relaxSec, d.relaxSec, 0, 600),
    warmHolds: n(p.warmHolds, d.warmHolds, 0, 3),
    finalSec: n(p.finalSec, d.finalSec, 60, 600),
    cueBefore: n(p.cueBefore, d.cueBefore, 0, 60),
    cueHalf: p.cueHalf !== false,
    cueLeft: n(p.cueLeft, d.cueLeft, 0, 60),
    cueEvery: n(p.cueEvery, d.cueEvery, 0, 120),
    cueTicks: p.cueTicks !== false,
    cueMinute: p.cueMinute !== false,
    cueBest: p.cueBest === true,
    cueMarks: normalizeMarks(p.cueMarks)
  };
  // Menos de 5 s se confunde con los tics del final.
  ['cueBefore', 'cueLeft', 'cueEvery'].forEach(k => { if (out[k] > 0 && out[k] < 5) out[k] = 5; });
  if (out.o2StartPct > out.o2MaxPct) out.o2StartPct = out.o2MaxPct;
  return out;
}

// Sin repetidos, en orden y como máximo 5.
function normalizeMarks(list) {
  const secs = (Array.isArray(list) ? list : [])
    .filter(x => typeof x === 'number' && Number.isFinite(x))
    .map(x => clamp(Math.round(x), 5, 900));
  return [...new Set(secs)].sort((a, b) => a - b).slice(0, MAX_MARKS);
}

// Devuelve [{ breathe, hold }] en segundos, una por ronda.
export function buildTable(type, recordSec, prefs = {}) {
  const p = normalizePrefs(prefs);
  const pb = Number(recordSec);
  if (!(pb > 0)) return [];
  const rounds = [];
  if (type === 'co2') {
    const hold = round5(pb * p.co2Pct / 100);
    for (let i = 0; i < p.rounds; i++) {
      const breathe = Math.max(p.co2BreathMin, p.co2BreathStart - i * p.co2BreathStep);
      rounds.push({ breathe, hold });
    }
  } else if (type === 'o2') {
    const first = pb * p.o2StartPct / 100;
    const last = pb * p.o2MaxPct / 100;
    for (let i = 0; i < p.rounds; i++) {
      const t = p.rounds === 1 ? 1 : i / (p.rounds - 1);
      rounds.push({ breathe: p.o2Breath, hold: round5(first + (last - first) * t) });
    }
  }
  return rounds;
}

// Fases en orden: relajarse, y respirar → aguantar, ronda por ronda.
export function tablePhases(rounds, relaxSec = 0) {
  const out = relaxSec > 0 ? [{ kind: 'prep', sec: relaxSec, round: 0 }] : [];
  rounds.forEach((r, i) => {
    out.push({ kind: 'breathe', sec: r.breathe, round: i });
    out.push({ kind: 'hold', sec: r.hold, round: i });
  });
  return out;
}

export function tableTotal(rounds, relaxSec = 0) {
  return rounds.reduce((a, r) => a + r.breathe + r.hold, relaxSec);
}

// ---------------------------------------------------------
// Preparación de la prueba de récord: respirar tranquilo, apneas suaves (cada
// una más larga, nunca más del 60 % del récord) y un descanso largo.
// Las escuelas (PFI, Molchanovs) usan una o dos apneas suaves y suben la
// respiración de 2 a 4 minutos. No "llenan" de oxígeno: acostumbran al CO2.
// Entre apneas, por lo menos el doble de lo que se aguantó.
// ---------------------------------------------------------
const WARM_PCT = [[], [50], [35, 55], [30, 45, 60]];
const WARM_REST = 180;

export function recordPhases(recordSec, prefs = {}) {
  const p = normalizePrefs(prefs);
  const pb = Number(recordSec) > 0 ? Number(recordSec) : 60;   // sin récord: apneas de 20 a 35 s
  const holds = WARM_PCT[p.warmHolds].map(x => round5(pb * x / 100));
  const out = [];
  holds.forEach((sec, i) => {
    out.push({ kind: 'prep', sec: i ? Math.max(WARM_REST, 2 * holds[i - 1]) : p.prepSec, round: i });
    out.push({ kind: 'hold', sec, round: i });
  });
  const last = holds[holds.length - 1];
  out.push({ kind: 'prep', sec: last ? Math.max(p.finalSec, 2 * last) : p.prepSec, round: holds.length });
  out.push({ kind: 'open', sec: 0, round: holds.length });
  return out;
}

// ---------------------------------------------------------
// Cuándo suena cada aviso, en segundos desde ahora. startOffset: lo que ya
// pasó de la primera fase. recordSec: para la mitad y el paso del récord en la
// apnea máxima. Igual que Apnea.cues en la app nativa.
// ---------------------------------------------------------
export const MAX_SECONDS = 50 * 60;

export function cueTimes(phases, startOffset = 0, prefs = {}, recordSec = 0) {
  const p = normalizePrefs(prefs);
  const pb = Math.round(Number(recordSec) || 0);
  const cues = [];
  let t = -startOffset;
  phases.forEach((ph, i) => {
    const sec = ph.sec || 0;
    const open = ph.kind === 'open', hold = open || ph.kind === 'hold';
    const end = t + sec;
    const add = (at, type) => cues.push({ at: t + at, type });
    if (i > 0 || startOffset === 0) add(0, hold ? 'hold' : 'breathe');
    if (hold) {
      // Dos avisos casi juntos confunden: queda el más importante (el primero).
      const taken = [];
      const extra = (at, type) => {
        if (!(at >= 5) || at > (open ? MAX_SECONDS : sec - 4) || taken.some(x => Math.abs(x - at) < 2)) return;
        taken.push(at);
        add(at, type);
      };
      if (!open && p.cueLeft && sec >= p.cueLeft + 10) extra(sec - p.cueLeft, 'left');
      if (open && p.cueBest && pb) extra(pb, 'best');
      if (p.cueHalf && (open ? pb : sec) >= 20) extra((open ? pb : sec) / 2, 'half');
      p.cueMarks.forEach(m => extra(m, 'mark'));
      const step = open ? (p.cueMinute ? 60 : 0) : p.cueEvery;
      if (step) for (let m = step; m <= (open ? MAX_SECONDS : sec); m += step) extra(m, 'every');
    } else {
      const next = phases[i + 1];
      if ((next?.kind === 'hold' || next?.kind === 'open') && p.cueBefore && sec >= p.cueBefore + 5) add(sec - p.cueBefore, 'before');
    }
    if (!open && p.cueTicks) [3, 2, 1].forEach(k => { if (sec > k) add(sec - k, 'tick'); });
    t = end;
  });
  const last = phases[phases.length - 1];
  if (last && last.kind !== 'open') cues.push({ at: t, type: 'end' });
  cues.sort((a, b) => a.at - b.at);
  return { cues: cues.filter(c => c.at >= 0), end: last?.kind === 'open' ? MAX_SECONDS : t };
}

// Para la voz: "1 minuto 20 segundos".
export function spokenTime(sec) {
  const s = Math.max(0, Math.round(Number(sec) || 0)), m = Math.floor(s / 60), r = s % 60;
  const seconds = `${r} ${r === 1 ? 'segundo' : 'segundos'}`;
  if (!m) return seconds;
  return `${m} ${m === 1 ? 'minuto' : 'minutos'}${r ? ` ${seconds}` : ''}`;
}

export function fmtTime(sec) {
  const s = Math.max(0, Math.round(Number(sec) || 0));
  const m = Math.floor(s / 60);
  return `${m}:${String(s % 60).padStart(2, '0')}`;
}

// Acepta "3:15", "3.15", "3,15", "195" (segundos) o "3m15s".
export function parseTime(str) {
  const t = String(str || '').trim().toLowerCase();
  if (!t) return null;
  let m = t.match(/^(\d+)\s*m\s*(?:(\d+)\s*s?)?$/);
  if (m) return +m[1] * 60 + (+m[2] || 0);
  m = t.match(/^(\d+)\s*[:.,]\s*(\d{1,2})$/);
  if (m) return +m[2] < 60 ? +m[1] * 60 + +m[2] : null;
  m = t.match(/^(\d+)\s*s?$/);
  if (m) return +m[1];
  return null;
}
