// =========================================================
// js/core/set-kind.js
// Tipo de cada serie: normal, calentamiento, drop set o al fallo.
//
// Se guarda sin tocar la base: va como una etiqueta al inicio de la
// nota de la serie (workout_sets.note), por ejemplo "[calentamiento]".
// Al leer, la etiqueta se quita de la nota y queda en s.kind.
// Así viaja igual por el borrador, la cola sin señal y Supabase.
//
// Qué cuenta:
//  - Calentamiento NO cuenta para volumen, series por músculo, mapa de
//    calor ni récords (es peso liviano a propósito).
//  - Drop set y al fallo cuentan como series de trabajo.
// =========================================================

export const SET_KINDS = [
  { id: 'normal',  short: '',  label: 'Normal',        hint: 'Serie de trabajo' },
  { id: 'warmup',  short: 'C', label: 'Calentamiento', hint: 'No cuenta en volumen ni récords' },
  { id: 'drop',    short: 'D', label: 'Drop set',      hint: 'Bajás el peso sin descansar' },
  { id: 'failure', short: 'F', label: 'Al fallo',      hint: 'Hasta no poder otra rep' }
];

const TAGS = { warmup: 'calentamiento', drop: 'drop', failure: 'fallo' };
const TAG_TO_KIND = Object.fromEntries(Object.entries(TAGS).map(([k, t]) => [t, k]));
const TAG_RE = /^\s*\[(calentamiento|drop|fallo)\]\s*/i;

export function normKind(k) {
  return TAGS[k] ? k : 'normal';
}

export function kindInfo(k) {
  return SET_KINDS.find(x => x.id === normKind(k));
}

export function isWarmup(s) {
  return !!s && s.kind === 'warmup';
}

// Series que cuentan (todas menos el calentamiento).
export function workSets(block) {
  return (block?.sets || []).filter(s => !isWarmup(s));
}

// Nota guardada en la base → { kind, note } sin la etiqueta.
export function decodeSetNote(raw) {
  const text = String(raw || '');
  const m = text.match(TAG_RE);
  if (!m) return { kind: 'normal', note: text };
  return { kind: TAG_TO_KIND[m[1].toLowerCase()], note: text.slice(m[0].length) };
}

// Tipo + nota → texto para la columna note (null si no hay nada).
export function encodeSetNote(kind, note) {
  const k = normKind(kind);
  const text = String(note || '').trim();
  const out = k === 'normal' ? text : `[${TAGS[k]}]${text ? ' ' + text : ''}`;
  return out || null;
}

// Etiqueta de cada serie para mostrar: "C", "D", "F" o el número
// (los calentamientos no cuentan en la numeración).
export function setLabels(sets) {
  let n = 0;
  return (sets || []).map(s => {
    const info = kindInfo(s?.kind);
    if (info.id !== 'warmup') n++;
    return info.short || String(n);
  });
}
