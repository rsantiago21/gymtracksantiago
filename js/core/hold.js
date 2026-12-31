// =========================================================
// js/core/hold.js
// Series por tiempo (plancha, cuerda, estiramientos): cuenta 3, 2, 1, corre
// los segundos y al llegar a cero la serie queda hecha.
// Solo las cuentas, sin pantalla ni sonido, para poder probarlas solas.
// Usa horas fijas (no un contador), así sigue bien con la pantalla bloqueada.
// Lo mismo en la app nativa: GymTrackCore/Entreno/HoldTimer.swift.
// =========================================================
export const LEAD = 3;              // segundos para acomodarse
export const DEFAULT_SECONDS = 30;  // si la serie no dice cuánto
export const MAX_SECONDS = 3600;

export function startHold(seconds, now = Date.now()) {
  const s = Math.min(MAX_SECONDS, Math.max(1, Math.round(+seconds || DEFAULT_SECONDS)));
  const startAt = now + LEAD * 1000;
  return { seconds: s, startAt, endAt: startAt + s * 1000 };
}

// { phase: 'lead' | 'hold' | 'done', left: segundos que faltan, part: 0..1 de lo que queda }
export function holdAt(h, now = Date.now()) {
  if (now >= h.endAt) return { phase: 'done', left: 0, part: 0 };
  if (now < h.startAt) return { phase: 'lead', left: Math.ceil((h.startAt - now) / 1000), part: 1 };
  return { phase: 'hold', left: Math.ceil((h.endAt - now) / 1000), part: (h.endAt - now) / (h.seconds * 1000) };
}

// Segundos aguantados si se para ahora. Antes de empezar, cero.
export function heldSeconds(h, now = Date.now()) {
  return Math.min(h.seconds, Math.max(0, Math.floor((now - h.startAt) / 1000)));
}

// Pitidos que faltan desde ahora: [{ at: ms, f, len }]. Tres antes de empezar
// y tres antes de terminar (si la serie es corta, solo los que caben).
export function holdTones(h, now = Date.now()) {
  const out = [];
  for (let i = LEAD; i > 0; i--) out.push({ at: h.startAt - i * 1000, f: 660, len: 0.12 });
  out.push({ at: h.startAt, f: 1100, len: 0.35 });
  for (let i = 3; i > 0; i--) if (h.seconds > i) out.push({ at: h.endAt - i * 1000, f: 660, len: 0.12 });
  return out.filter(t => t.at >= now - 50);
}
