// =========================================================
// js/features/progress/goals.js
// Metas del cuerpo: peso y % de grasa, cada una opcional. Acá están las
// cuentas (hoy, meta y lo que falta) para el resumen de Progreso y para el
// dato "Metas" al lado de la silueta. La ventana está en progress/index.js y
// se abre desde cualquier pantalla con openGoals() (Santiago, 30 dic).
// =========================================================
import { kgToDisplay, unitLabel } from '../../core/utils.js';
import { state } from '../../core/state.js';
import { calcNavyBodyFat } from '../../core/body-metrics.js';

export const openGoals = () => document.dispatchEvent(new CustomEvent('gymtrack:goals'));

// % de grasa de hoy: el más nuevo entre el anotado con el peso y el que sale
// de las medidas (US Navy).
export function bodyFatInfo() {
  const profile = state.db.userProfile || {};
  const navyM = [...(state.db.body_measurements || [])]
    .sort((a, b) => b.date.localeCompare(a.date))
    .find(m => m.waist && m.neck);
  let navy = null;
  if (navyM && profile.height_cm && profile.sex) {
    const v = calcNavyBodyFat({
      sex: profile.sex, heightCm: profile.height_cm,
      neck: navyM.neck, waist: navyM.waist, hips: navyM.hips
    });
    if (v != null) navy = { value: +v, date: navyM.date, method: 'US Navy (medidas)' };
  }
  const logged = [...(state.db.bodyweight || [])]
    .filter(l => l.body_fat_pct != null && l.body_fat_pct !== '')
    .sort((a, b) => b.date.localeCompare(a.date))[0];
  const scale = logged ? { value: +logged.body_fat_pct, date: logged.date, method: 'registrado con el peso' } : null;
  if (!navy && !scale) return null;
  const main = !navy ? scale : !scale ? navy : (scale.date >= navy.date ? scale : navy);
  const other = main === scale ? navy : scale;
  return { main, other };
}

const round1 = v => Math.round(v * 10) / 10;
export const fmtGoal = v => round1(v).toLocaleString('es-CR', { maximumFractionDigits: 1 });

// Peso y grasa con la misma forma: { goal, now, left, done, unit, text, say }.
// text es lo que falta, con una flecha hacia dónde ir ("↓ 5,9 kg"; Santiago,
// 30 dic: "faltan" no decía si subir o bajar). say es lo mismo en palabras,
// para lectores de pantalla. goal es null si no hay meta puesta.
export function bodyGoals() {
  const g = state.db.userGoals || {};
  const num = v => v == null || v === '' || !(+v > 0) ? null : +v;
  const last = [...(state.db.bodyweight || [])].sort((a, b) => a.date.localeCompare(b.date)).pop();
  const weightKg = num(g.target_weight_kg);
  const fatPct = num(g.target_body_fat_pct);
  const bf = bodyFatInfo()?.main;

  const build = (goal, now, unit, done, none) => {
    if (goal == null) return { goal: null, now, unit };
    if (now == null) return { goal, now: null, left: null, done: false, unit, text: none, say: none };
    const left = round1(Math.abs(goal - now));
    const ok = done || left === 0;
    if (ok) return { goal, now, left, done: true, unit, text: '¡meta cumplida!', say: 'meta cumplida' };
    const down = goal < now;
    const amount = `${fmtGoal(left)}\u00a0${unit}`;
    return { goal, now, left, done: false, unit, text: `${down ? '↓' : '↑'}\u00a0${amount}`, say: `${down ? 'bajar' : 'subir'} ${amount}` };
  };

  return {
    weight: build(
      weightKg == null ? null : kgToDisplay(weightKg),
      last ? kgToDisplay(last.weight) : null, unitLabel(),
      !!(last && weightKg != null && Math.abs(weightKg - last.weight) < 0.3), 'anotá tu peso'),
    // La grasa se cumple al llegar o quedar por debajo
    fat: build(fatPct, bf ? round1(bf.value) : null, '%', !!(bf && fatPct != null && bf.value <= fatPct), 'falta medirla')
  };
}
