// =========================================================
// js/features/routine-text-ui.js
// "Escribir el entreno" dentro de Nueva rutina: el cuadro de texto, la pregunta al
// coach cuando algo no está claro y crear los ejercicios de CrossFit que falten.
// La lista de la rutina es la pantalla para revisar: nada se guarda hasta "Crear rutina".
// =========================================================
import { state } from '../core/state.js';
import { $, activeExercises, findExerciseByName } from '../core/utils.js';
import { icon } from '../core/icons.js';
import { saveLocal } from '../core/persistence.js';
import { USE_SUPABASE } from '../../config.js';
import * as SB from '../../supabase-client.js';
import { workoutFromText } from './routine-text.js';
import { crossfitMove, roleOf } from './workout/crossfit-moves.js';

// Lo escrito queda en este aparato hasta crear la rutina: si se cierra la ventana, no se pierde.
const DRAFT_KEY = 'gymtrack_entreno_texto';
const draft = {
  get() { try { return localStorage.getItem(DRAFT_KEY) || ''; } catch { return ''; } },
  set(v) { try { if (v) localStorage.setItem(DRAFT_KEY, v); else localStorage.removeItem(DRAFT_KEY); } catch {} }
};
export const forgetWorkoutText = () => draft.set('');

export function workoutTextHtml() {
  return `
    <button type="button" class="rt-add-btn rt-write-btn" id="rtWrite" aria-expanded="false" aria-controls="rtWriteBox">
      <span class="rt-add-plus" aria-hidden="true">${icon('edit', 20)}</span> Escribir el entreno
    </button>
    <div class="rt-write" id="rtWriteBox" hidden>
      <textarea id="rtText" class="input" rows="5" maxlength="2000" autocomplete="off" spellcheck="false" aria-label="El entreno, con tus palabras"
        placeholder="5 rondas:&#10;10 burpees con salto&#10;15 wall balls 9 kg&#10;correr 400 m"></textarea>
      <button type="button" class="primary" id="rtRead">Pasar a la rutina</button>
    </div>
    <p class="rt-write-msg" id="rtWriteMsg" role="status" aria-live="polite" hidden></p>`;
}

const TIMEOUT = 25000;
async function askCoach(body) {
  let stop;
  const late = new Promise((_, no) => { stop = setTimeout(() => no(new Error('tardó demasiado')), TIMEOUT); });
  try {
    const { data, error } = await Promise.race([SB.supabase.functions.invoke('ai-chat', { body }), late]);
    if (error) throw error;
    return data?.reply || '';
  } finally { clearTimeout(stop); }
}

// onResult({ title, note, items }) recibe lo que se entendió.
export function bindWorkoutText({ onResult }) {
  const open = $('#rtWrite'), box = $('#rtWriteBox'), text = $('#rtText'), go = $('#rtRead'), msg = $('#rtWriteMsg');
  const ready = $('#rtReadMsg');                   // arriba de la lista: qué se agregó
  const put = (el, t) => { el.textContent = t; el.hidden = !t; };
  const say = t => put(msg, t);
  const show = on => { box.hidden = !on; open.setAttribute('aria-expanded', String(on)); };
  text.value = draft.get();
  text.oninput = () => draft.set(text.value);
  open.onclick = () => { show(box.hidden); say(''); if (!box.hidden) text.focus(); };
  go.onclick = async () => {
    if (!text.value.trim()) { say('Escribí el entreno primero.'); text.focus(); return; }
    text.blur();
    say('');
    go.disabled = true;
    go.innerHTML = '<span class="spinner"></span>Leyendo...';
    try {
      const aliases = state.settings.exerciseAliases || {};
      const catalog = activeExercises().map(e => ({ name: e.name, type: e.type || 'weight', mine: e.user_id != null, also: aliases[e.id] }));
      const online = USE_SUPABASE && navigator.onLine !== false;
      const r = await workoutFromText(text.value, catalog, online ? askCoach : null);
      if (!msg.isConnected) return;                 // se cerró la ventana mientras tanto
      if (!r.items.length) { say('No encontré ejercicios ahí. Probá con uno por renglón: 10 burpees.'); return; }
      const lost = r.items.filter(x => !x.name).length, n = r.items.length - lost;
      onResult(r);
      show(false);
      put(ready, [n ? `${n} ${n === 1 ? 'ejercicio agregado' : 'ejercicios agregados'}. ${n === 1 ? 'Revisalo' : 'Revisalos'} antes de ${$('#ok').textContent.trim().startsWith('Crear') ? 'crear la rutina' : 'guardar'}.` : '',
        lost ? `${lost === 1 ? 'Falta elegir 1' : `Faltan elegir ${lost}`}${r.failed ? ' (el coach no contestó)' : ''}.` : ''].filter(Boolean).join(' '));
      ready.closest('.modal-box')?.scrollTo({ top: Math.max(0, ready.offsetTop - 150), behavior: 'smooth' });
    } catch (e) {
      console.error('[rutina escrita]', e);
      say('No pude leer el entreno. Probá otra vez.');
    } finally { go.disabled = false; go.textContent = 'Pasar a la rutina'; }
  };
}

// Los de CrossFit que todavía no están en el catálogo se crean en la cuenta, con sus
// porcentajes. Entran todos o ninguno.
export async function createMissing(names) {
  const moves = names.filter(n => !findExerciseByName(n)).map(crossfitMove).filter(Boolean);
  if (!moves.length) return;
  const row = m => ({ name: m.name, muscle_group: m.group, radar_group: m.radar, type: m.type, notes: '' });
  const meta = m => ({ movement_pattern: m.pattern, equipment: m.equipment, focus: m.focus });
  const anatomy = m => m.anatomy.map(a => ({ muscle_text: a.text, zone_id: a.zone, role: roleOf(m, a), estimate_percent: a.pct }));
  let ids = {};
  if (USE_SUPABASE) {
    ids = await SB.addExercises(moves.map(row));
    try {
      await SB.addAnatomy(moves.flatMap(m => anatomy(m).map(a => ({ exercise_id: ids[m.name], ...a }))));
      await SB.addMeta(moves.map(m => ({ exercise_id: ids[m.name], ...meta(m) })));
    } catch (e) {
      try { await SB.deleteRows('exercises', Object.values(ids)); } catch {}
      throw e;
    }
  } else moves.forEach((m, i) => { ids[m.name] = Date.now() + i; });
  const uid = USE_SUPABASE ? state.session?.user?.id || 'mine' : 'local';
  moves.forEach(m => {
    const id = ids[m.name];
    state.db.exercises.push({ ...row(m), id, user_id: uid });
    (state.db.exerciseAnatomy ||= []).push(...anatomy(m).map(a => ({ exercise_id: id, ...a })));
    (state.db.exerciseMeta ||= []).push({ exercise_id: id, ...meta(m) });
  });
  if (!USE_SUPABASE) saveLocal();
}
