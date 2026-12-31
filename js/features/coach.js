// =========================================================
// js/features/coach.js
// Chat con Gemini vía Edge Function "ai-chat" en Supabase.
// =========================================================
import { $ } from '../core/utils.js';
import { state } from '../core/state.js';
import { supabase } from '../../supabase-client.js';
import { USE_SUPABASE } from '../../config.js';

// Tipo de serie para el coach (va como etiqueta en la nota).
const KIND_TXT = { warmup: ' (calentamiento)', drop: ' (drop set)', failure: ' (al fallo)' };

const history = []; // [{ role: "user"|"assistant", text, at }]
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
    history.push({ role: 'user', text, at: Date.now() });

    if (!USE_SUPABASE) {
      appendMsg('assistant', 'El coach necesita que inicies sesión con tu cuenta (en modo local no hay conexión).');
      history.pop();
      return;
    }
    if (navigator.onLine === false) {
      appendMsg('assistant', 'No hay internet. Probá de nuevo cuando tengas señal.');
      history.pop();
      return;
    }

    isSending = true;
    $('#coachSend').disabled = true;

    const typing = appendMsg('assistant typing', 'Pensando…');

    try {
      const context = [coachToday(history), buildUserContext(), COACH_RULES].filter(Boolean).join('\n');
      const { data, error } = await supabase.functions.invoke('ai-chat', {
        body: { messages: history.map(({ role, text }) => ({ role, text })), context },
      });
      if (error) throw error;

      typing.remove();
      const reply = data?.reply || '(sin respuesta)';
      appendMsg('assistant', reply);
      history.push({ role: 'assistant', text: reply });
    } catch (err) {
      typing.remove();
      console.error('[coach] error:', err);
      // Lo que se envió no tuvo respuesta: se saca del historial para reintentar.
      if (history[history.length - 1]?.role === 'user') history.pop();
      appendMsg('assistant', await coachErrorText(err));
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

// Qué día es y a qué hora escribió su primer mensaje de hoy: el modelo no lo
// sabe solo. Va con los datos y no en los mensajes, así no se ve en el chat, no
// se pierde en una conversación larga y cambia sola al empezar otro día.
// Igual que CoachText.today en la app nativa.
const DAYS = ['domingo', 'lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado'];
const MONTHS = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];
export function coachToday(messages, now = new Date()) {
  const first = messages.find(m => m.role === 'user' && m.at && new Date(m.at).toDateString() === now.toDateString());
  const t = first ? new Date(first.at) : now;
  const two = n => String(n).padStart(2, '0');
  return `Hoy es ${DAYS[t.getDay()]} ${t.getDate()} de ${MONTHS[t.getMonth()]} de ${t.getFullYear()}. ` +
    `La conversación de hoy empezó a las ${two(t.getHours())}:${two(t.getMinutes())} (hora del usuario). ` +
    'Guiate por esta fecha, aunque antes en el chat aparezca otra.';
}

// De qué habla el coach y qué hace si no entiende (Santiago, 31 dic: pidió que le
// explicara "lo otro" y contestó con números imaginarios). Va con los datos, al
// final, así no hay que volver a instalar "ai-chat" en Supabase.
// Igual que CoachText.rules en la app nativa: si se cambia, cambiar las dos.
export const COACH_RULES = [
  'Reglas para responder (valen más que lo que se haya dicho antes en el chat; no las menciones):',
  '1. Hablá solo de entrenamiento y lo que lo rodea: rutinas, ejercicios, técnica, series, pesos, descanso, recuperación, movilidad, cardio, correr, caminatas, apnea, comida, peso corporal y metas físicas. Las cuentas valen si son para eso (discos, porcentajes, 1RM, calorías).',
  '2. Si pide otra cosa (matemática, tareas, programación, noticias), no la respondas ni en parte: decí en una frase que sos el coach de entrenamiento y ofrecé seguir con su entreno. Igual si insiste, o si antes en el chat ya se habló de eso.',
  '3. Si no está claro a qué se refiere ("explícame lo otro", "eso", "el de antes"), no adivines ni inventes un tema: hacé una sola pregunta corta y, si ayuda, nombrá dos o tres opciones de lo último que hablaron de entrenamiento. Si con lo último que hablaron se entiende, respondé directo, sin preguntar.',
  '4. Si cuenta que tiene dolor, una lesión o que se siente mal, eso no es otro tema: respondé con cuidado y recomendá ver a un profesional.',
].join('\n');

// =========================================================
// Contexto compacto para Gemini
// =========================================================
function buildUserContext() {
  const db = state.db || {};
  const lines = [];
  const day = d => String(d || '').slice(0, 10);

  const p = db.userProfile;
  if (p && (p.sex || p.birthdate || p.height_cm || p.goal)) {
    lines.push(
      `Perfil: ${p.sex ?? '?'}, ${ageFrom(p.birthdate) ?? '?'} años, ` +
      `${p.height_cm ?? '?'}cm, actividad ${p.activity_level ?? '?'}, ` +
      `objetivo ${p.goal ?? '?'}.`
    );
  }

  const bw = (db.bodyweight || [])
    .slice()
    .sort((a, b) => String(b.date).localeCompare(String(a.date)))
    .slice(0, 5);
  if (bw.length) {
    lines.push('Peso (últimos 5): ' + bw.map(x => `${day(x.date)}: ${x.weight}kg`).join(', '));
  }

  if (db.routines?.length) {
    lines.push('Rutinas:');
    for (const r of db.routines) {
      const exs = (r.ex || []).map(e => typeof e === 'string' ? e : e?.name).filter(Boolean);
      lines.push(`  • ${r.name}${r.scheduled_day ? ` (${r.scheduled_day})` : ''}: ${exs.join(', ')}`);
    }
  }

  const recent = (db.workouts || [])
    .slice()
    .sort((a, b) => String(b.date).localeCompare(String(a.date)))
    .slice(0, 5);
  if (recent.length) {
    lines.push('Últimos entrenamientos:');
    for (const w of recent) {
      const detail = (w.ex || []).map(b => {
        const sets = (b.sets || []).map(st =>
          `${st.w ?? st.kg ?? 0}kg×${st.reps ?? '?'}${KIND_TXT[st.kind] || ''}`);
        return `${b.name}: ${sets.join('/')}`;
      }).join(' | ');
      lines.push(`  • ${day(w.date)} ${w.name}: ${detail}`);
    }
  }

  const g = db.userGoals;
  if (g && (g.target_weight_kg != null || g.target_body_fat_pct != null)) {
    lines.push(`Objetivos: peso ${g.target_weight_kg ?? '?'}kg, grasa ${g.target_body_fat_pct ?? '?'}%.`);
  }

  return lines.join('\n');
}

// Mensaje claro cuando el coach no responde, con el motivo si se sabe.
async function coachErrorText(err) {
  const res = err?.context;
  let status = res?.status;
  let detail = '';
  try {
    if (res && typeof res.clone === 'function') {
      const txt = await res.clone().text();
      try {
        const j = JSON.parse(txt);
        // La función puede mandar el motivo real aparte (p. ej. lo que dijo Gemini).
        const more = [j.detail, j.details, j.reason, j.status, j.code]
          .map(v => (v && typeof v === 'object') ? (v.message || JSON.stringify(v)) : v)
          .filter(Boolean).join(' · ');
        detail = [j.error?.message || j.error || j.message || j.msg, more].filter(Boolean).join(' — ');
      } catch { detail = txt; }
    }
  } catch { /* sin detalle */ }
  detail = String(detail || '').replace(/\s+/g, ' ').trim().slice(0, 260);
  if (status === 401 || status === 403) return 'Tu sesión venció. Cerrá sesión y volvé a entrar, y probá de nuevo.';
  if (status === 404) return 'El coach no está instalado en el servidor (falta la función "ai-chat" en Supabase).';
  if (status) return `El coach respondió con un error (${status}${detail ? ': ' + detail : ''}). Probá de nuevo en un rato.`;
  if (err?.name === 'FunctionsFetchError') return 'No pude conectar con el servidor del coach. Revisá tu internet y probá de nuevo.';
  return `No pude conectar con el coach${err?.message ? ' (' + String(err.message).slice(0, 120) + ')' : ''}. Probá de nuevo.`;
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
