// =========================================================
// js/features/coach.js
// Chat con Gemini vía Edge Function "ai-chat" en Supabase.
// =========================================================
import { $ } from '../core/utils.js';
import { decodeSetNote } from '../core/set-kind.js';
import { state } from '../core/state.js';
import { supabase } from '../../supabase-client.js';

// Tipo de serie para el coach (va como etiqueta en la nota).
const KIND_TXT = { warmup: ' (calentamiento)', drop: ' (drop set)', failure: ' (al fallo)' };

const history = []; // [{ role: "user"|"assistant", text }]
let isOpen = false;
let isSending = false;

export function initCoach() {
  const fab = $('#coachFab');
  const overlay = $('#coachOverlay');
  const closeBtn = $('#coachClose');
  const form = $('#coachForm');
  const input = $('#coachInput');

  if (!fab || !overlay || !form) return;

  // Abrir
  fab.addEventListener('click', openCoach);

  // Cerrar
  closeBtn.addEventListener('click', closeCoach);
  overlay.addEventListener('click', (e) => {
    if (e.target === overlay) closeCoach();
  });
  document.addEventListener('keydown', (e) => {
    if (e.key === 'Escape' && isOpen) closeCoach();
  });

  // Enviar mensaje
  form.addEventListener('submit', async (e) => {
    e.preventDefault();
    if (isSending) return;

    const text = input.value.trim();
    if (!text) return;

    input.value = '';
    appendMsg('user', text);
    history.push({ role: 'user', text });

    isSending = true;
    $('#coachSend').disabled = true;

    const typing = appendMsg('assistant typing', 'Pensando…');

    try {
      const context = buildUserContext();
      const { data, error } = await supabase.functions.invoke('ai-chat', {
        body: { messages: history, context },
      });
      if (error) throw error;

      typing.remove();
      const reply = data?.reply || '(sin respuesta)';
      appendMsg('assistant', reply);
      history.push({ role: 'assistant', text: reply });
    } catch (err) {
      typing.remove();
      console.error('[coach] error:', err);
      appendMsg('assistant', '⚠️ No pude conectar con el coach. Intenta de nuevo.');
    } finally {
      isSending = false;
      $('#coachSend').disabled = false;
      input.focus();
    }
  });
}

function openCoach() {
  isOpen = true;
  $('#coachOverlay').classList.remove('hidden');
  setTimeout(() => $('#coachInput')?.focus(), 120);
}

function closeCoach() {
  isOpen = false;
  $('#coachOverlay').classList.add('hidden');
}

function appendMsg(cls, text) {
  const container = $('#coachMessages');
  const el = document.createElement('div');
  el.className = `chat-msg ${cls}`;
  el.textContent = text;
  container.appendChild(el);
  container.scrollTop = container.scrollHeight;
  return el;
}

// =========================================================
// Contexto compacto para Gemini
// =========================================================
function buildUserContext() {
  const db = state.db || {};
  const lines = [];

  const p = db.user_profile?.[0];
  if (p) {
    lines.push(
      `Perfil: ${p.sex ?? '?'}, ${ageFrom(p.birthdate) ?? '?'} años, ` +
      `${p.height_cm ?? '?'}cm, actividad ${p.activity_level ?? '?'}, ` +
      `objetivo ${p.goal ?? '?'}.`
    );
  }

  const bw = (db.bodyweight_logs || [])
    .slice()
    .sort((a, b) => String(b.measured_at).localeCompare(String(a.measured_at)))
    .slice(0, 5);
  if (bw.length) {
    lines.push(
      'Peso (últimos 5): ' +
        bw.map(x => `${String(x.measured_at).slice(0, 10)}: ${x.weight_kg}kg`).join(', ')
    );
  }

  if (db.routines?.length) {
    lines.push('Rutinas:');
    for (const r of db.routines) {
      const exs = (db.routine_exercises || [])
        .filter(re => re.routine_id === r.id)
        .sort((a, b) => a.position - b.position)
        .map(re => (db.exercises || []).find(e => e.id === re.exercise_id)?.name)
        .filter(Boolean);
      lines.push(
        `  • ${r.name}${r.scheduled_day ? ` (${r.scheduled_day})` : ''}: ${exs.join(', ')}`
      );
    }
  }

  const recent = (db.workouts || [])
    .slice()
    .sort((a, b) => String(b.performed_at).localeCompare(String(a.performed_at)))
    .slice(0, 5);
  if (recent.length) {
    lines.push('Últimos entrenamientos:');
    for (const w of recent) {
      const sets = (db.workout_sets || []).filter(s => s.workout_id === w.id);
      const byEx = {};
      for (const s of sets) {
        const name = (db.exercises || []).find(e => e.id === s.exercise_id)?.name ?? '?';
        (byEx[name] ||= []).push(`${s.weight_kg ?? 0}kg×${s.reps ?? '?'}${KIND_TXT[decodeSetNote(s.note).kind] || ''}`);
      }
      const detail = Object.entries(byEx)
        .map(([n, arr]) => `${n}: ${arr.join('/')}`)
        .join(' | ');
      lines.push(`  • ${String(w.performed_at).slice(0, 10)} ${w.name}: ${detail}`);
    }
  }

  const g = db.user_goals?.[0];
  if (g) {
    lines.push(
      `Objetivos: peso ${g.target_weight_kg ?? '?'}kg, grasa ${g.target_body_fat_pct ?? '?'}%.`
    );
  }

  return lines.join('\n');
}

function ageFrom(birth) {
  if (!birth) return null;
  const b = new Date(birth);
  const n = new Date();
  let a = n.getFullYear() - b.getFullYear();
  const m = n.getMonth() - b.getMonth();
  if (m < 0 || (m === 0 && n.getDate() < b.getDate())) a--;
  return a;
}
