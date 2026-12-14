// =========================================================
// js/core/utils.js
// Helpers puros + formateo + conversión de unidades.
// =========================================================
import { state } from './state.js';

export const $  = s => document.querySelector(s);
export const $$ = s => [...document.querySelectorAll(s)];
export const esc = s => String(s).replace(/[&<>"']/g, m => ({
  '&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'
}[m]));

export const fmtDate = d => new Date(d).toLocaleDateString('es-CR',{day:'2-digit',month:'2-digit'});
export const fmtDateLong = d => new Date(d).toLocaleDateString('es-CR',{day:'2-digit',month:'short',year:'numeric'});
export const fmtDateTime = d => new Date(d).toLocaleString('es-CR');

// Fecha local en formato YYYY-MM-DD (evita desfase UTC)
export function todayLocalISO() {
  const d = new Date();
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

export const KG_TO_LB = 2.20462;

// ---------- Conversión de unidades ----------
export function kgToDisplay(kg) {
  if (kg == null) return null;
  return state.settings.units === 'lb' ? +(kg * KG_TO_LB).toFixed(1) : +(+kg).toFixed(1);
}
export function displayToKg(val) {
  if (val == null || val === '') return null;
  return state.settings.units === 'lb' ? +(val / KG_TO_LB).toFixed(2) : +val;
}
export function unitLabel() { return state.settings.units; }

// ---------- Fechas ----------
export function daysBetween(a, b) {
  const ms = new Date(b).getTime() - new Date(a).getTime();
  return Math.floor(ms / (1000 * 60 * 60 * 24));
}

// Devuelve el lunes de la semana (calendario) de una fecha dada.
export function startOfWeek(date = new Date()) {
  const d = new Date(date);
  const day = d.getDay();               // 0=domingo, 1=lunes...
  const diff = (day === 0 ? -6 : 1 - day);
  d.setDate(d.getDate() + diff);
  d.setHours(0,0,0,0);
  return d;
}

// Rango [desde, hasta) de los últimos N días.
export function lastNDays(n) {
  const hasta = new Date();
  hasta.setHours(23,59,59,999);
  const desde = new Date(hasta);
  desde.setDate(desde.getDate() - (n - 1));
  desde.setHours(0,0,0,0);
  return { desde, hasta };
}

export function inRange(date, desde, hasta) {
  const t = new Date(date).getTime();
  return t >= desde.getTime() && t <= hasta.getTime();
}

// =========================================================
// Números: parseo y sanitización de inputs
// =========================================================

// Convierte un string de input a número. Acepta coma o punto.
export function parseNum(value) {
  if (value == null || value === '') return null;
  const cleaned = String(value).replace(',', '.').replace(/[^\d.\-]/g, '');
  const n = parseFloat(cleaned);
  return isNaN(n) ? null : n;
}

// Sanitiza un input mientras el usuario escribe.
// data-numeric="decimal" → dígitos + un separador (punto o coma)
// data-numeric="integer" → solo dígitos
export function initNumericInputs() {
  document.addEventListener('input', (e) => {
    const input = e.target;
    if (!input.dataset || !input.dataset.numeric) return;

    let v = input.value;

    if (input.dataset.numeric === 'integer') {
      v = v.replace(/[^\d]/g, '');
    } else {
      // decimal: quitar todo lo que no sea dígito o separador
      v = v.replace(/[^\d.,]/g, '');
      // dejar solo el primer separador
      const firstSep = v.search(/[.,]/);
      if (firstSep !== -1) {
        v = v.slice(0, firstSep + 1) + v.slice(firstSep + 1).replace(/[.,]/g, '');
      }
    }

    if (input.value !== v) {
      input.value = v;
    }
  });
}
export function normalizeForSearch(name) {
  return String(name)
    .replace(/\([^)]*\)/g, '')   // quitar paréntesis y su contenido
    .trim()
    .toLowerCase();
}

// Busca un ejercicio por nombre. Si hay dos con el mismo nombre (el global y
// tu copia editada), devuelve tu copia, que es la que tiene tus cambios.
// Si uno está archivado, se prefiere el que sigue activo.
export function findExerciseByName(name) {
  if (!name) return undefined;
  const n = String(name).toLowerCase();
  const matches = (state.db.exercises || []).filter(e => e.name.toLowerCase() === n);
  const active = matches.filter(e => !isArchivedExercise(e));
  const pool = active.length ? active : matches;
  return pool.find(e => e.user_id != null) || pool[0];
}

// ---------------------------------------------------------
// Ejercicios archivados
// Un ejercicio con series en el historial no se borra: se archiva. Deja de
// salir en el catálogo y en los buscadores, pero sus series siguen en el
// historial y en el progreso. La lista vive en los ajustes del usuario
// (settings.archivedExercises), así no hace falta cambiar la base de datos.
// ---------------------------------------------------------
export function archivedExerciseIds() {
  const list = state.settings?.archivedExercises;
  return new Set(Array.isArray(list) ? list.map(String) : []);
}
export function isArchivedExercise(e) {
  return !!e && archivedExerciseIds().has(String(e.id));
}
export function activeExercises() {
  const archived = archivedExerciseIds();
  return (state.db.exercises || []).filter(e => !archived.has(String(e.id)));
}

// Cuántas series del historial usan este ejercicio.
export function exerciseHistoryCount(ex) {
  if (!ex) return 0;
  const name = String(ex.name || '').toLowerCase();
  let count = 0;
  (state.db.workouts || []).forEach(w => (w.ex || []).forEach(b => {
    const same = b.exercise_id != null
      ? String(b.exercise_id) === String(ex.id)
      : String(b.name || '').toLowerCase() === name;
    if (same) count += (b.sets || []).length || 1;
  }));
  return count;
}
