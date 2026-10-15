import { state } from "../core/state.js";
import { $ } from "../core/utils.js";
import { supabase } from "../../supabase-client.js";

const history = []; // [{ role: "user"|"assistant", text }]

export function initCoach() {
  const form = $("#chat-form");
  const input = $("#chat-input");
  if (!form || !input) return;

  form.addEventListener("submit", async (e) => {
    e.preventDefault();
    const text = input.value.trim();
    if (!text) return;
    input.value = "";

    appendMsg("user", text);
    history.push({ role: "user", text });

    const typing = appendMsg("assistant typing", "…");

    try {
      const context = buildUserContext();
      const { data, error } = await supabase.functions.invoke("ai-chat", {
        body: { messages: history, context },
      });
      if (error) throw error;

      typing.remove();
      const reply = data?.reply || "(sin respuesta)";
      appendMsg("assistant", reply);
      history.push({ role: "assistant", text: reply });
    } catch (err) {
      typing.remove();
      appendMsg("assistant", "⚠️ No pude conectar con el coach. Intenta de nuevo.");
      console.error(err);
    }
  });
}

function appendMsg(cls, text) {
  const container = $("#chat-messages");
  const el = document.createElement("div");
  el.className = `chat-msg ${cls}`;
  el.textContent = text;
  container.appendChild(el);
  container.scrollTop = container.scrollHeight;
  return el;
}

function buildUserContext() {
  const db = state.db || {};
  const lines = [];

  const p = db.user_profile?.[0];
  if (p) {
    lines.push(
      `Perfil: ${p.sex ?? "?"}, ${ageFrom(p.birthdate) ?? "?"} años, ` +
      `${p.height_cm ?? "?"}cm, actividad ${p.activity_level ?? "?"}, ` +
      `objetivo ${p.goal ?? "?"}.`
    );
  }

  const bw = (db.bodyweight_logs || [])
    .slice()
    .sort((a, b) => String(b.measured_at).localeCompare(String(a.measured_at)))
    .slice(0, 5);
  if (bw.length) {
    lines.push(
      `Peso (últimos 5): ` +
      bw.map(x => `${String(x.measured_at).slice(0, 10)}: ${x.weight_kg}kg`).join(", ")
    );
  }

  if (db.routines?.length) {
    lines.push("Rutinas:");
    for (const r of db.routines) {
      const exs = (db.routine_exercises || [])
        .filter(re => re.routine_id === r.id)
        .sort((a, b) => a.position - b.position)
        .map(re => (db.exercises || []).find(e => e.id === re.exercise_id)?.name)
        .filter(Boolean);
      lines.push(`  • ${r.name}${r.scheduled_day ? ` (${r.scheduled_day})` : ""}: ${exs.join(", ")}`);
    }
  }

  const recent = (db.workouts || [])
    .slice()
    .sort((a, b) => String(b.performed_at).localeCompare(String(a.performed_at)))
    .slice(0, 5);
  if (recent.length) {
    lines.push("Últimos entrenamientos:");
    for (const w of recent) {
      const sets = (db.workout_sets || []).filter(s => s.workout_id === w.id);
      const byEx = {};
      for (const s of sets) {
        const name = (db.exercises || []).find(e => e.id === s.exercise_id)?.name ?? "?";
        (byEx[name] ||= []).push(`${s.weight_kg ?? 0}kg×${s.reps ?? "?"}`);
      }
      const detail = Object.entries(byEx)
        .map(([n, arr]) => `${n}: ${arr.join("/")}`)
        .join(" | ");
      lines.push(`  • ${String(w.performed_at).slice(0, 10)} ${w.name}: ${detail}`);
    }
  }

  const g = db.user_goals?.[0];
  if (g) {
    lines.push(`Objetivos: peso ${g.target_weight_kg ?? "?"}kg, grasa ${g.target_body_fat_pct ?? "?"}%.`);
  }

  return lines.join("\n");
}

function ageFrom(birth) {
  if (!birth) return null;
  const b = new Date(birth), n = new Date();
  let a = n.getFullYear() - b.getFullYear();
  const m = n.getMonth() - b.getMonth();
  if (m < 0 || (m === 0 && n.getDate() < b.getDate())) a--;
  return a;
}
