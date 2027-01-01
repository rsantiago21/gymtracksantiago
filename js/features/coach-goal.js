// =========================================================
// js/features/coach-goal.js
// El coach y tus metas de comida (Santiago, 31 dic: le pidió cambiar el déficit y
// contestó que no podía). Él propone, la app calcula con sus propios números y vos
// tocás "Aplicar": nada cambia sin ese toque.
//
// El coach termina su respuesta con un renglón como [META cut 750 15] (objetivo,
// kcal de déficit, días). La app lo saca del texto y arma la tarjeta. Si se le olvida,
// se usa lo que dice la conversación. Así "ai-chat" no cambia.
//
// La app de iPhone hace lo mismo (CoachGoal.swift): si cambia una, cambia la otra
// y `node ios-native/Tests/GymTrackCoreTests/Datos/plan-comida.mjs`.
// =========================================================
import { normalizeFood } from './food/foods.js';

const TAG = /[*_]*\[?\s*META\s*:?\s+(cut|maintain|bulk|definir|mantener|subir)\b[^\d\]\n]*(\d{1,4})?[^\d\]\n]*(\d{1,3})?[^\]\n]*\]?[*_]*/i;
const GOAL = { cut: 'cut', maintain: 'maintain', bulk: 'bulk', definir: 'cut', mantener: 'maintain', subir: 'bulk' };
export const MAX_DAYS = 84;

// "cambiá", "hacé esos cambios", "aplicalo", "poneme en déficit"
const WANTS = /\b(cambi|ajust|aplic|pon|haz|hace|configur|baj|activ|arranc|empec|empez|calcul)/;
const numbers = (text, re) => [...normalizeFood(text).matchAll(re)];
// El mayor de "700-800 kcal": lo que pidió es lo más que se puede.
function deficitIn(text) {
  const t = normalizeFood(text);
  if (!/deficit/.test(t)) return 0;
  const all = numbers(text, /(\d{3,4})(?:\s*(?:-|–|a|y)\s*(\d{3,4}))?\s*(?:kcal|calorias)/g).map(m => +(m[2] || m[1])).filter(n => n >= 100 && n <= 1200);
  return all.length ? all[0] : 0;
}
function daysIn(texts) {
  for (const t of texts) {
    const m = numbers(t, /(\d{1,2})\s*(dias|semanas?)/g).at(-1);
    if (m) return +m[1] * (m[2] === 'dias' ? 1 : 7);
  }
  return 0;
}

// reply: lo que contestó. before: los mensajes de antes, { role, text }, el último es la pregunta.
// { text, goal: { goal, deficit, days } | null }
export function coachProposal(reply, before = []) {
  const m = String(reply).match(TAG);
  if (m) {
    const goal = GOAL[m[1].toLowerCase()], cut = goal === 'cut';
    const text = reply.replace(m[0], '').replace(/`{1,3}\s*`{0,3}\s*$/, '').replace(/\n{3,}/g, '\n\n').trim();
    return { text, goal: { goal, deficit: cut ? +m[2] || 0 : 0, days: Math.min(MAX_DAYS, +(cut ? m[3] : +m[2] || m[3]) || 0) } };
  }
  // Sin el renglón: solo si pidió un cambio y se está hablando de un déficit con número
  const mine = before.filter(x => x.role === 'user').map(x => x.text), last = mine.at(-1) || '';
  const said = before.filter(x => x.role !== 'user').map(x => x.text).at(-1) || '';
  if (!WANTS.test(normalizeFood(last))) return { text: reply, goal: null };
  const about = /deficit|calorias|kcal|corte/;
  if (!about.test(normalizeFood(last)) && !about.test(normalizeFood(said))) return { text: reply, goal: null };
  const deficit = deficitIn(reply) || deficitIn(last) || deficitIn(said);
  if (!deficit) return { text: reply, goal: null };
  return { text: reply, goal: { goal: 'cut', deficit, days: Math.min(MAX_DAYS, daysIn([...mine].reverse().slice(0, 10))) } };
}

// Lo que el coach ve de tus metas de comida. t: computeTargets(); eff: effectiveGoals();
// eaten: { kcal, protein_g } de hoy; plan: el plan de comida o null.
export function foodContext({ t, eff, eaten, plan, cut }) {
  const n = v => String(Math.round(v)), lines = [];
  if (t.ok) lines.push(`Comida: gasto diario estimado ${n(t.tdee)} kcal, en reposo ${n(t.ree)}. Déficit máximo que permite la app: ${n(t.limit)} kcal al día.`);
  else lines.push(`Comida: para calcular sus calorías falta ${t.missing.join(', ')}.`);
  if (eff.kcal || eff.protein_g) lines.push(`Meta de comida en uso: ${eff.kcal ? n(eff.kcal) : '?'} kcal y ${eff.protein_g ? n(eff.protein_g) : '?'} g de proteína al día (${eff.auto ? cut || t.goalLabel : 'puesta a mano'}).`);
  if (eaten.kcal > 0) lines.push(`Comió hoy: ${n(eaten.kcal)} kcal y ${n(eaten.protein_g)} g de proteína.`);
  lines.push(plan ? `Tiene un plan de comida en la app${plan.kind === 'auto' ? `: ${plan.meals} comidas al día` : ', que pegó como texto'}. Está en Comida.` : 'No tiene plan de comida: se arma en Comida, "Plan de comida".');
  return lines.join('\n');
}
