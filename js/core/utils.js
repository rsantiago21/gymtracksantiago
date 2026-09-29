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
