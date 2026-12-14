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
  voice: true         // avisos de voz con la pantalla encendida
};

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
    voice: p.voice !== false
  };
  if (out.o2StartPct > out.o2MaxPct) out.o2StartPct = out.o2MaxPct;
  return out;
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

// Fases en orden: respirar → aguantar, ronda por ronda.
export function tablePhases(rounds) {
  const out = [];
  rounds.forEach((r, i) => {
    out.push({ kind: 'breathe', sec: r.breathe, round: i });
    out.push({ kind: 'hold', sec: r.hold, round: i });
  });
  return out;
}

export function tableTotal(rounds) {
  return rounds.reduce((a, r) => a + r.breathe + r.hold, 0);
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
