// =========================================================
// js/features/food/targets.js
// Metas diarias de calorías y proteína según tu cuerpo y objetivo
// (definir, mantener o subir), y escaneos corporales (tipo InBody).
//
// Cálculo:
//  - Con escaneo (masa libre de grasa o % de grasa): Katch-McArdle,
//    gasto en reposo = 370 + 21,6 × masa libre de grasa (kg).
//    Proteína por kg de masa libre de grasa.
//  - Sin escaneo: Mifflin-St Jeor (peso, altura, edad, sexo).
//    Proteína por kg de peso corporal.
//  - Gasto diario = reposo × factor de actividad.
//  - Definir: −20 % · Mantener: 0 · Subir: +10 %.
//  - Un corte puede llevar su propio déficit y una fecha de fin (lo propone el
//    coach y se aplica con un toque): al pasar la fecha vuelve la meta anterior.
//    Nunca más de MAX_DEFICIT ni por debajo del gasto en reposo.
//
// Todo se guarda en este teléfono (localStorage), sin cambios en
// Supabase. Perfil y peso salen de lo que la app ya guarda.
// =========================================================
import { icon } from '../../core/icons.js';
import { esc, parseNum, todayLocalISO, kgToDisplay, displayToKg, unitLabel } from '../../core/utils.js';
import { state } from '../../core/state.js';
import { calcBMR, ageFromBirthdate, ACTIVITY_LABELS } from '../../core/body-metrics.js';

const SETTINGS_PREFIX = 'gymtrack_targets_v1';
const SCANS_PREFIX = 'gymtrack_scans_v1';

const ACTIVITY_FACTORS = {
  sedentary: 1.2, light: 1.375, moderate: 1.55, active: 1.725, very_active: 1.9
};

export const GOALS = {
  cut:      { label: 'Definir',  short: 'definir',  adj: -0.20, protLean: 2.6, protBw: 2.0 },
  maintain: { label: 'Mantener', short: 'mantener', adj: 0,     protLean: 2.2, protBw: 1.6 },
  bulk:     { label: 'Subir',    short: 'subir',    adj: 0.10,  protLean: 2.2, protBw: 1.8 }
};

// ---------- Guardado local ----------
function uid() { return state.session?.user?.id || 'local'; }

function readJSON(key, fallback) {
  try { return JSON.parse(localStorage.getItem(key) || 'null') ?? fallback; }
  catch { return fallback; }
}

export function loadTargetSettings() {
  const s = readJSON(`${SETTINGS_PREFIX}:${uid()}`, {});
  return {
    goal: s.goal || null, activity: s.activity || null,
    // Corte con fecha: kcal de déficit por día, último día, objetivo que vuelve
    // después y si antes las metas eran a mano.
    ...(s.deficit > 0 ? { deficit: +s.deficit } : {}),
    ...(s.until ? { until: s.until, next: s.next || null, ...(s.manual ? { manual: true } : {}) } : {})
  };
}

function saveTargetSettings(s) {
  localStorage.setItem(`${SETTINGS_PREFIX}:${uid()}`, JSON.stringify(s));
}

export function loadScans() {
  const arr = readJSON(`${SCANS_PREFIX}:${uid()}`, []);
  return (Array.isArray(arr) ? arr : []).sort((a, b) => (b.date || '').localeCompare(a.date || ''));
}

function saveScans(arr) {
  localStorage.setItem(`${SCANS_PREFIX}:${uid()}`, JSON.stringify(arr));
}

// Copia de seguridad: agrega escaneos y pone las metas solo si no había.
export function restoreTargets(settings, scans) {
  const mine = loadTargetSettings();
  if (!mine.goal && !mine.activity && settings) saveTargetSettings({ ...settings, goal: settings.goal || null, activity: settings.activity || null });
  if (scans?.length) saveScans([...loadScans(), ...scans]);
}

// ---------- Datos que usa el cálculo ----------
function defaultGoalFromProfile(profileGoal) {
  if (profileGoal === 'lose_fat') return 'cut';
  if (['build_muscle', 'powerbuilding', 'gain_strength'].includes(profileGoal)) return 'bulk';
  return 'maintain';
}

// Masa libre de grasa de un escaneo (directa o con peso × % grasa)
export function scanLeanMass(s) {
  if (!s) return null;
  if (+s.lean_kg > 0) return +s.lean_kg;
  if (+s.weight_kg > 0 && +s.body_fat_pct > 0 && +s.body_fat_pct < 70) {
    return +(s.weight_kg * (1 - s.body_fat_pct / 100)).toFixed(1);
  }
  return null;
}

function latestWeight(scans) {
  const logs = (state.db.bodyweight || [])
    .filter(l => +l.weight > 0 && l.date)
    .map(l => ({ date: l.date, kg: +l.weight, from: 'peso' }));
  const fromScans = scans
    .filter(s => +s.weight_kg > 0 && s.date)
    .map(s => ({ date: s.date, kg: +s.weight_kg, from: 'escaneo' }));
  const all = [...logs, ...fromScans].sort((a, b) => b.date.localeCompare(a.date));
  return all[0] || null;
}

function daysAgo(iso) {
  const [y, m, d] = iso.split('-').map(Number);
  const then = new Date(y, m - 1, d);
  const [ty, tm, td] = todayLocalISO().split('-').map(Number);
  return Math.round((new Date(ty, tm - 1, td) - then) / 86400000);
}

const round10 = n => Math.round(n / 10) * 10;
const round5 = n => Math.round(n / 5) * 5;

// Lo más que se puede bajar por día: 750 kcal o un cuarto del gasto diario, lo
// que sea menos. Nada si es menor de edad o su peso ya está bajo.
export const MAX_DEFICIT = 750;
export function maxDeficit({ tdee, age, weight, profile }) {
  const cm = +profile?.height_cm || 0;
  if (age != null && age < 18) return 0;
  if (weight && cm && weight.kg / (cm / 100) ** 2 < 18.5) return 0;
  return Math.min(MAX_DEFICIT, Math.floor((tdee * 0.25) / 10) * 10);
}

// Qué objetivo vale en una fecha: un corte con fin deja de valer al pasar ese día.
function settingsOn(settings, day) {
  if (!settings.until || day <= settings.until) return { ...settings, ended: false };
  return { goal: settings.next, activity: settings.activity, ended: true, manual: !!settings.manual };
}

// Calcula las metas de un día. Devuelve { ok, missing[], ... }
// opts.settings: probar otras metas sin guardarlas (lo que propone el coach).
export function computeTargets({ day = todayLocalISO(), settings: other } = {}) {
  const p = state.db.userProfile || {};
  const settings = settingsOn(other || loadTargetSettings(), day);
  const scans = loadScans();
  const goalKey = GOALS[settings.goal] ? settings.goal : defaultGoalFromProfile(p.goal);
  const goal = GOALS[goalKey];
  const activity = settings.activity || p.activity_level || null;
  const factor = ACTIVITY_FACTORS[activity] || null;
  const age = ageFromBirthdate(p.birthdate);
  const w = latestWeight(scans);
  const scan = scans.find(s => scanLeanMass(s) != null) || null;
  const lean = scanLeanMass(scan);

  const base = {
    goalKey, goal, activity, factor, age, weight: w, scan, lean, profile: p,
    until: settings.until || null, next: settings.until ? (GOALS[settings.next] ? settings.next : defaultGoalFromProfile(p.goal)) : null,
    ended: settings.ended, manualAfter: settings.ended && settings.manual
  };
  const missing = [];
  if (!factor) missing.push('nivel de actividad');

  let method, ree;
  if (lean) {
    method = 'katch';
    ree = Math.round(370 + 21.6 * lean);
  } else {
    method = 'mifflin';
    if (!w) missing.push('peso');
    if (!p.height_cm) missing.push('altura');
    if (age == null) missing.push('fecha de nacimiento');
    if (!p.sex) missing.push('sexo');
    if (w && p.height_cm && age != null && p.sex) ree = calcBMR(w.kg, p.height_cm, age, p.sex);
  }
  if (missing.length || !ree) return { ...base, ok: false, method, missing };

  const tdee = Math.round(ree * factor);
  const limit = maxDeficit({ ...base, tdee });
  const deficit = goalKey === 'cut' && settings.deficit > 0 ? Math.min(settings.deficit, limit) : null;
  let kcal = round10(deficit != null ? tdee - deficit : tdee * (1 + goal.adj));
  let floored = false;
  if (goalKey === 'cut' && kcal < ree) { kcal = round10(ree); floored = true; }

  const protPerKg = lean ? goal.protLean : goal.protBw;
  const protBase = lean || (w ? w.kg : null);
  const protein = protBase ? round5(protBase * protPerKg) : null;

  // Ritmo aproximado (7700 kcal ≈ 1 kg)
  const weeklyKg = +(((kcal - tdee) * 7) / 7700).toFixed(2);
  let weeksToTarget = null;
  const targetKg = state.db.userGoals?.target_weight_kg;
  if (targetKg && w && weeklyKg) {
    const diff = targetKg - w.kg;
    if (Math.sign(diff) === Math.sign(weeklyKg) && Math.abs(diff) >= 0.5) {
      weeksToTarget = Math.ceil(diff / weeklyKg);
    }
  }

  return {
    ...base, ok: true, missing: [], method, ree, tdee, kcal, floored, deficit, limit,
    protein, protPerKg, protBase, weeklyKg, targetKg, weeksToTarget
  };
}

// ---------- Para la sección Comida ----------
// Metas que usa el día: las calculadas si están en automático
// (o si no hay metas manuales), si no, las manuales.
export function effectiveGoals(goals = {}, day = todayLocalISO()) {
  const manual = { protein_g: goals.protein_g ?? null, kcal: goals.kcal ?? null };
  const hasManual = !!(manual.protein_g || manual.kcal);
  const wantAuto = goals.auto === true || (goals.auto !== false && !hasManual);
  if (wantAuto) {
    const t = computeTargets({ day });
    if (t.manualAfter && hasManual) return { ...manual, auto: false };
    if (t.ok) return { protein_g: t.protein, kcal: t.kcal, auto: true };
  }
  return { ...manual, auto: false };
}

function fmt(n, dec = 0) {
  if (n == null) return '—';
  return Number(n).toLocaleString('es-CR', { maximumFractionDigits: dec, minimumFractionDigits: 0 });
}

// "15 de enero"
const MONTHS = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];
export function dayMonth(iso) {
  const [, m, d] = iso.split('-').map(Number);
  return `${d} de ${MONTHS[m - 1]}`;
}
// "Corte de 750 kcal hasta el 14 de enero. Después vuelve a Subir."
export function cutText(t) {
  if (t.deficit == null && !t.until) return '';
  return `${t.goalKey === 'cut' ? 'Corte' : t.goal.label}${t.deficit != null ? ` de ${fmt(t.deficit)} kcal al día` : ''}` +
    (t.until ? ` hasta el ${dayMonth(t.until)}. Después vuelve a ${GOALS[t.next].label}.` : '.');
}

// ---------- Lo que propone el coach ----------
// proposal: { goal, deficit, days }. Devuelve los ajustes que quedarían.
export function proposedSettings(proposal, goals = {}) {
  const now = loadTargetSettings(), today = todayLocalISO();
  const s = { goal: proposal.goal, activity: now.activity };
  if (proposal.goal === 'cut' && proposal.deficit > 0) s.deficit = proposal.deficit;
  if (proposal.days > 0) {
    const live = settingsOn(now, today);
    // Si ya había un corte con fecha, lo que vuelve después es lo de antes de ese corte.
    const dated = !!now.until && !live.ended;
    const [y, m, d] = today.split('-').map(Number), end = new Date(y, m - 1, d + proposal.days - 1);
    s.until = `${end.getFullYear()}-${String(end.getMonth() + 1).padStart(2, '0')}-${String(end.getDate()).padStart(2, '0')}`;
    s.next = dated ? now.next : live.goal;
    if (dated ? now.manual : !effectiveGoals(goals).auto && (goals.protein_g || goals.kcal)) s.manual = true;
  }
  return s;
}
export function applyTargets(settings) { saveTargetSettings(settings); }

function fmtW(kg) { return `${fmt(kgToDisplay(kg), 1)} ${unitLabel()}`; }

// Tarjeta corta dentro de Comida
export function targetsCardHtml(goals = {}) {
  const t = computeTargets();
  const eff = effectiveGoals(goals);
  if (!t.ok) {
    return `
      <div class="tg-card">
        <div class="tg-card-text">
          <b>Metas según tu cuerpo</b>
          <small class="muted">Falta: ${esc(t.missing.join(', '))}</small>
        </div>
        <button type="button" class="ghost-btn-sm" data-act="targets">Completar</button>
      </div>`;
  }
  const using = eff.auto;
  return `
    <div class="tg-card${using ? ' on' : ''}">
      <div class="tg-card-text">
        <b>${using ? 'Metas para' : 'Metas sugeridas para'} ${esc(t.goal.short)}${t.until ? ` hasta el ${esc(dayMonth(t.until))}` : ''}</b>
        <small class="muted">${fmt(t.kcal)} kcal · ${fmt(t.protein)} g proteína · ${t.method === 'katch' ? 'con tu escaneo' : 'con tu perfil'}</small>
      </div>
      <button type="button" class="ghost-btn-sm" data-act="targets">${using ? 'Ver cálculo' : 'Ver y usar'}</button>
    </div>`;
}

// ---------- Modal de metas ----------
// onUse(): poner la sección Comida en metas automáticas.
// onClose(): volver a pintar Comida.
export function openTargets({ onUse, onClose, isAuto } = {}) {
  document.getElementById('targetsModal')?.remove();
  let scanFormOpen = false;
  let pendingDel = null;

  const modal = document.createElement('div');
  modal.className = 'measure-modal tg-modal';
  modal.id = 'targetsModal';
  modal.innerHTML = `
    <div class="measure-modal-box food-box">
      <div class="panel-head">
        <h2>Tus metas diarias</h2>
        <button class="close" type="button" data-close aria-label="Cerrar">×</button>
      </div>
      <div id="tgContent"></div>
    </div>`;
  document.body.appendChild(modal);
  const content = modal.querySelector('#tgContent');

  const close = () => { modal.remove(); onClose?.(); };
  modal.querySelector('[data-close]').onclick = close;
  modal.onclick = e => { if (e.target === modal) close(); };

  function stepsHtml(t) {
    const lines = [];
    if (t.method === 'katch') {
      lines.push(`Masa libre de grasa: <b>${fmtW(t.lean)}</b> (escaneo del ${esc(t.scan.date)})`);
      lines.push(`Gasto en reposo (Katch-McArdle): 370 + 21,6 × ${fmt(t.lean, 1)} = <b>${fmt(t.ree)} kcal</b>`);
    } else {
      const p = t.profile;
      lines.push(`Peso ${fmtW(t.weight.kg)} · altura ${fmt(p.height_cm, 1)} cm · ${t.age} años · ${p.sex === 'm' ? 'hombre' : 'mujer'}`);
      lines.push(`Gasto en reposo (Mifflin-St Jeor): 10×peso + 6,25×altura − 5×edad ${p.sex === 'm' ? '+ 5' : '− 161'} = <b>${fmt(t.ree)} kcal</b>`);
    }
    lines.push(`Gasto diario: ${fmt(t.ree)} × ${String(t.factor).replace('.', ',')} (${esc(ACTIVITY_LABELS[t.activity] || '')}) = <b>${fmt(t.tdee)} kcal</b>`);
    const adjTxt = t.deficit != null ? `−${fmt(t.deficit)} kcal` : t.goal.adj === 0 ? 'sin ajuste' : `${t.goal.adj > 0 ? '+' : '−'}${Math.abs(t.goal.adj * 100)} %`;
    lines.push(`${esc(t.goal.label)}: ${adjTxt} = <b>${fmt(t.kcal)} kcal</b>${t.floored ? ' (subida a tu gasto en reposo para no bajar de ahí)' : ''}`);
    lines.push(`Proteína: ${String(t.protPerKg).replace('.', ',')} g × ${fmt(t.protBase, 1)} kg ${t.method === 'katch' ? 'de masa libre de grasa' : 'de peso'} = <b>${fmt(t.protein)} g</b>`);
    return `<ol class="tg-steps">${lines.map(l => `<li>${l}</li>`).join('')}</ol>`;
  }

  function paceHtml(t) {
    if (!t.weeklyKg) return '<p class="muted tg-note">Con esto tu peso debería mantenerse.</p>';
    const dir = t.weeklyKg < 0 ? 'bajar' : 'subir';
    let txt = `A este ritmo podrías ${dir} cerca de ${fmt(Math.abs(kgToDisplay(t.weeklyKg)), 2)} ${unitLabel()} por semana.`;
    if (t.weeksToTarget) txt += ` Para llegar a ${fmtW(t.targetKg)}: unas ${t.weeksToTarget} semanas.`;
    return `<p class="muted tg-note">${txt} Es una estimación: ajustá si en 2–3 semanas el peso no se mueve como esperás.</p>`;
  }

  function scansHtml() {
    const scans = loadScans();
    const u = unitLabel();
    const today = todayLocalISO();
    return `
      <div class="profile-section-title">Escaneos corporales</div>
      <p class="muted tg-note">Si te hacés un escaneo (InBody o similar), anotalo: con la masa libre de grasa o el % de grasa el cálculo usa tu composición real.</p>
      ${scans.length ? `<div class="food-list tg-scans">${scans.map(s => {
        const lean = scanLeanMass(s);
        const bits = [
          s.weight_kg ? fmtW(s.weight_kg) : null,
          s.body_fat_pct ? `${fmt(s.body_fat_pct, 1)} % grasa` : null,
          lean ? `libre de grasa ${fmtW(lean)}` : null,
          s.muscle_kg ? `músculo ${fmtW(s.muscle_kg)}` : null,
          s.visceral ? `visceral ${fmt(s.visceral, 1)}` : null,
          s.water_pct ? `agua ${fmt(s.water_pct, 1)} %` : null
        ].filter(Boolean);
        return `
          <div class="food-item">
            <div class="food-item-info">
              <b>${esc(s.date)}</b>
              <small class="muted">${esc(bits.join(' · '))}${s.note ? ' · ' + esc(s.note) : ''}</small>
            </div>
            <div class="food-item-actions">
              ${pendingDel === s.id
                ? `<button type="button" class="ghost-btn-sm food-del confirm" data-delscan="${esc(s.id)}">¿Borrar?</button>`
                : `<button type="button" class="ghost-btn-sm food-del" data-delscan="${esc(s.id)}" aria-label="Borrar">×</button>`}
            </div>
          </div>`;
      }).join('')}</div>` : ''}
      ${scanFormOpen ? `
        <div class="food-form tg-scan-form">
          <label><span class="muted">Fecha</span>
            <input id="scDate" class="input" type="date" value="${today}" max="${today}"></label>
          <div class="food-form-row">
            <label><span class="muted">Peso (${u})</span>
              <input id="scWeight" class="input" type="text" inputmode="decimal" data-numeric="decimal"></label>
            <label><span class="muted">% de grasa</span>
              <input id="scBf" class="input" type="text" inputmode="decimal" data-numeric="decimal"></label>
          </div>
          <div class="food-form-row">
            <label><span class="muted">Masa libre de grasa (${u})</span>
              <input id="scLean" class="input" type="text" inputmode="decimal" data-numeric="decimal"></label>
            <label><span class="muted">Masa muscular esquelética (${u})</span>
              <input id="scMuscle" class="input" type="text" inputmode="decimal" data-numeric="decimal"></label>
          </div>
          <div class="food-form-row">
            <label><span class="muted">Grasa visceral (nivel)</span>
              <input id="scVisc" class="input" type="text" inputmode="decimal" data-numeric="decimal"></label>
            <label><span class="muted">Agua corporal (%)</span>
              <input id="scWater" class="input" type="text" inputmode="decimal" data-numeric="decimal"></label>
          </div>
          <input id="scNote" class="input" type="text" maxlength="60" placeholder="Nota (opcional), ej. InBody del gym">
          <p class="food-error" id="scError" hidden></p>
          <div class="food-form-actions">
            <button type="button" class="secondary" data-act="scanCancel">Cancelar</button>
            <button type="button" class="primary" data-act="scanSave">Guardar escaneo</button>
          </div>
        </div>` : `<button type="button" class="ghost-btn tg-add-scan" data-act="scanOpen">+ Añadir escaneo</button>`}`;
  }

  function render() {
    const t = computeTargets();
    const auto = isAuto ? isAuto() : false;

    const goalBtns = Object.entries(GOALS).map(([k, g]) =>
      `<button type="button" class="tg-seg${t.goalKey === k ? ' active' : ''}" data-goal="${k}">${g.label}</button>`
    ).join('');

    content.innerHTML = `
      <div class="tg-seg-row" role="group" aria-label="Objetivo">${goalBtns}</div>

      ${cutText(t) ? `<p class="tg-note tg-cut">${esc(cutText(t))} Tocá un objetivo para quitarlo.</p>` : ''}

      <label class="tg-activity"><span class="muted">Nivel de actividad</span>
        <select id="tgActivity" class="input">
          <option value="">—</option>
          ${Object.keys(ACTIVITY_FACTORS).map(k =>
            `<option value="${k}" ${t.activity === k ? 'selected' : ''}>${esc(ACTIVITY_LABELS[k])} (×${String(ACTIVITY_FACTORS[k]).replace('.', ',')})</option>`
          ).join('')}
        </select>
      </label>

      ${t.ok ? `
        <div class="food-totals tg-result">
          <div class="food-total"><span>Calorías</span><b>${fmt(t.kcal)}<small> kcal</small></b></div>
          <div class="food-total"><span>Proteína</span><b>${fmt(t.protein)}<small> g</small></b></div>
        </div>
        <p class="tg-method">${t.method === 'katch'
          ? 'Método: Katch-McArdle, con tu masa libre de grasa del escaneo.'
          : 'Método: Mifflin-St Jeor, con tu perfil y tu último peso. Un escaneo lo hace más preciso.'}</p>
        ${stepsHtml(t)}
        ${paceHtml(t)}
        ${t.method === 'katch' && daysAgo(t.scan.date) > 90 ? `<p class="muted tg-note">Tu escaneo tiene más de 3 meses; uno nuevo dará números más exactos.</p>` : ''}
        ${auto
          ? '<p class="tg-using">' + icon('check', 16) + ' La sección Comida usa estas metas.</p>'
          : '<button type="button" class="primary tg-use" data-act="use">Usar estas metas en Comida</button>'}
      ` : `
        <div class="tg-missing">
          <p>Para calcular tus metas falta: <b>${esc(t.missing.join(', '))}</b>.</p>
          <p class="muted tg-note">Sexo, fecha de nacimiento y altura van en Perfil; el peso en Progreso → Cuerpo. Con un escaneo que tenga masa libre de grasa o % de grasa no hacen falta altura, edad ni sexo.</p>
          ${t.missing.some(m => ['altura', 'fecha de nacimiento', 'sexo'].includes(m))
            ? '<button type="button" class="secondary" data-act="profile">Abrir Perfil</button>' : ''}
        </div>`}

      ${scansHtml()}

      <p class="muted tg-note tg-disclaimer">Son estimaciones con fórmulas estándar, no una indicación médica.</p>
    `;
  }

  function scanError(msg) {
    const el = content.querySelector('#scError');
    if (el) { el.textContent = msg; el.hidden = !msg; }
  }

  content.onchange = (e) => {
    if (e.target.id === 'tgActivity') {
      const s = loadTargetSettings();
      s.activity = e.target.value || null;
      saveTargetSettings(s);
      render();
    }
  };

  content.onclick = async (e) => {
    const btn = e.target.closest('button');
    if (!btn) return;

    // Cualquier otro toque cancela el "¿Borrar?" pendiente (sin volver a
    // pintar, para no perder lo escrito en el formulario)
    if (pendingDel && btn.dataset.delscan !== pendingDel) {
      const c = content.querySelector('.food-del.confirm');
      if (c) { c.classList.remove('confirm'); c.textContent = '×'; c.setAttribute('aria-label', 'Borrar'); }
      pendingDel = null;
    }

    if (btn.dataset.goal) {
      // Elegir a mano quita el corte con fecha
      saveTargetSettings({ goal: btn.dataset.goal, activity: loadTargetSettings().activity });
      render();
      return;
    }

    if (btn.dataset.delscan) {
      const id = btn.dataset.delscan;
      if (pendingDel !== id) { pendingDel = id; render(); return; }
      pendingDel = null;
      saveScans(loadScans().filter(s => s.id !== id));
      render();
      return;
    }

    const act = btn.dataset.act;
    if (act === 'use') { onUse?.(); render(); return; }
    if (act === 'scanOpen') { scanFormOpen = true; render(); content.querySelector('#scWeight')?.focus(); return; }
    if (act === 'scanCancel') { scanFormOpen = false; render(); return; }
    if (act === 'profile') {
      const { openProfileModal } = await import('../progress/profile.js');
      openProfileModal();
      // Que el Perfil quede encima de este panel
      const pm = [...document.querySelectorAll('.measure-modal')].pop();
      if (pm && pm !== modal) pm.style.zIndex = '170';
      // El perfil se abre encima; al cerrarlo, refrescar
      const watch = setInterval(() => {
        if (!document.querySelector('.measure-modal:not(.tg-modal):not(.food-modal)')) {
          clearInterval(watch);
          if (document.body.contains(modal)) render();
        }
      }, 400);
      return;
    }
    if (act === 'scanSave') {
      const val = id => parseNum(content.querySelector(id)?.value);
      const date = content.querySelector('#scDate').value || todayLocalISO();
      const wDisp = val('#scWeight');
      const bf = val('#scBf');
      const leanDisp = val('#scLean');
      const muscleDisp = val('#scMuscle');
      const visc = val('#scVisc');
      const water = val('#scWater');
      const note = content.querySelector('#scNote').value.trim();
      if ([wDisp, bf, leanDisp, muscleDisp, visc, water].every(v => v == null)) {
        scanError('Anotá al menos un dato del escaneo.'); return;
      }
      if ([wDisp, bf, leanDisp, muscleDisp, visc, water].some(v => v != null && v < 0)) {
        scanError('Los números no pueden ser negativos.'); return;
      }
      if (bf != null && bf >= 70) { scanError('Revisá el % de grasa.'); return; }
      if (water != null && water > 100) { scanError('Revisá el % de agua.'); return; }
      const toKg = v => (v != null && v > 0 ? +(+displayToKg(v)).toFixed(1) : null);
      const scan = {
        id: 's' + Date.now().toString(36) + Math.random().toString(36).slice(2, 6),
        date,
        weight_kg: toKg(wDisp),
        body_fat_pct: bf && bf > 0 ? bf : null,
        lean_kg: toKg(leanDisp),
        muscle_kg: toKg(muscleDisp),
        visceral: visc && visc > 0 ? visc : null,
        water_pct: water && water > 0 ? water : null,
        note: note || null,
        created_at: Date.now()
      };
      if (scan.lean_kg && scan.weight_kg && scan.lean_kg >= scan.weight_kg) {
        scanError('La masa libre de grasa debe ser menor que el peso.'); return;
      }
      saveScans([...loadScans(), scan]);
      scanFormOpen = false;
      render();
    }
  };

  render();
}
