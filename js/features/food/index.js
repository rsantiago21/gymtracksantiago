// =========================================================
// js/features/food/index.js
// Comida: el día de un vistazo: totales, un solo botón "Añadir comida" y lo
// que ya se comió, por tiempo (Santiago, 30 dic). El botón abre la ventana
// (meal.js), donde se elige el tiempo y se ponen todos los alimentos con sus
// gramos; tocar una comida ya anotada la abre para cambiarla.
// Metas y Salud están en ⋯. Los datos y las cuentas están en data.js.
// =========================================================
import { icon } from '../../core/icons.js';
import { esc, parseNum, todayLocalISO } from '../../core/utils.js';
import { getUsdaKey, setUsdaKey } from './usda.js';
import { IS_NATIVE, nativeCall } from '../../core/native.js';
import { effectiveGoals, targetsCardHtml, openTargets } from './targets.js';
import {
  MEALS, amountText, dateLabel, fmtNum, foodDaySummary, healthPending, loadFood, mealWord, notifyFood, r1,
  saveFood, shiftDate, shortcutUrl
} from './data.js';
import { openMeal } from './meal.js';
import { planCardHtml, planCardTap } from './plan.js';

export {
  HEALTH_SHORTCUT, MEALS, amountText, foodDaySummary, foodLastDays, foodQuickPicks, groupByMeal, guessMeal, healthPending, mealOf
} from './data.js';
export { openMeal };

// Los cuatro tiempos de siempre y cualquier otro usado ese día, en orden
export function dayMeals(meals) {
  const all = MEALS.map(m => meals.find(x => x.name === m.name) || { name: m.name, items: [], protein_g: 0, kcal: 0, at: m.at });
  meals.forEach(x => { if (!all.some(m => m.name === x.name)) all.push(x); });
  return all.sort((a, b) => a.at - b.at);
}

// opts.meal o opts.focus: directo a la ventana para anotar (botones de
// Progreso). Sin nada: la pantalla del día.
export function openFoodLog(opts = {}) {
  if (opts.meal || opts.add || opts.focus === 'search') { openMeal(opts); return; }
  document.getElementById('foodModal')?.remove();

  let day = todayLocalISO();
  let goalsOpen = false;
  let menuOpen = false;      // ⋯: metas y Salud

  const modal = document.createElement('div');
  modal.className = 'measure-modal food-modal';
  modal.id = 'foodModal';
  modal.innerHTML = `
    <div class="measure-modal-box food-box">
      <div class="panel-head food-head">
        <h2>Comida</h2>
        <div class="food-head-btns">
          <button class="food-menu-btn" type="button" data-menu aria-label="Más opciones: metas y Salud">⋯</button>
          <button class="close" type="button" data-close aria-label="Cerrar">×</button>
        </div>
      </div>
      <div id="foodContent"></div>
    </div>`;
  document.body.appendChild(modal);

  const close = () => { modal.remove(); notifyFood(); };
  modal.querySelector('[data-close]').onclick = close;
  modal.querySelector('[data-menu]').onclick = () => { menuOpen = !menuOpen; goalsOpen = false; render(); };
  modal.onclick = e => { if (e.target === modal) close(); };

  const content = modal.querySelector('#foodContent');

  // Una comida ya anotada: su lista; tocarla la abre
  function mealHtml(m) {
    return `
      <button type="button" class="fd-meal" data-meal="${esc(m.name)}" aria-label="Editar ${esc(mealWord(m.name))}">
        <span class="fd-meal-head">
          <span><b>${esc(m.name)}</b><small>${fmtNum(m.protein_g)} g proteína · ${fmtNum(m.kcal)} kcal</small></span>
          <span class="fd-edit glass">Editar</span>
        </span>
        ${m.items.map(e => `
          <span class="fd-food"><span>${esc(e.name || 'Comida')}</span><small>${esc(amountText(e)) || fmtNum(e.kcal) + ' kcal'}</small></span>`).join('')}
      </button>`;
  }

  function render() {
    const data = loadFood();
    const today = todayLocalISO();
    // Metas calculadas (targets.js) si están en automático; si no, las manuales
    const s = foodDaySummary(day);
    const g = s.goals;
    if (menuOpen) { content.innerHTML = menuHtml(data, g, today); return; }

    const hasMacros = s.items.some(e => e.carbs_g != null || e.fat_g != null);
    const pend = day === today ? healthPending(data, today) : null;
    const line = (label, val, goal, unit) => `
      <div class="food-sum-item">
        <div class="food-sum-top"><b>${fmtNum(val)}</b><span class="muted">${goal ? ` / ${fmtNum(goal)}` : ''} ${unit}</span></div>
        ${goal ? `<div class="food-bar"><span style="width:${Math.min(100, Math.round((val / goal) * 100))}%"></span></div>` : ''}
        <small class="muted">${label}</small>
      </div>`;

    content.innerHTML = `
      <div class="food-daynav">
        <button type="button" class="food-navbtn" data-day="-1" aria-label="Día anterior">‹</button>
        <button type="button" class="food-daylabel" data-day="today">${esc(dateLabel(day))}</button>
        <button type="button" class="food-navbtn" data-day="1" aria-label="Día siguiente" ${day >= today ? 'disabled' : ''}>›</button>
      </div>

      <div class="food-sum">
        ${line('proteína', s.protein_g, g.protein_g, 'g')}
        ${line('calorías', s.kcal, g.kcal, 'kcal')}
      </div>
      ${hasMacros ? `<p class="muted food-macros">Carbohidratos ${fmtNum(s.carbs_g)} g · Grasa ${fmtNum(s.fat_g)} g</p>` : ''}
      ${!g.protein_g && !g.kcal ? '<button type="button" class="food-link food-center" data-act="openMenuGoals">Poner metas del día</button>' : ''}
      ${pend && (pend.protein_g > 0 || pend.kcal > 0) ? '<button type="button" class="food-link food-center" data-act="health">Enviar a Salud ›</button>' : ''}

      <button type="button" class="fd-add glass" data-act="addMeal">${icon('plus', 20)}<span>Añadir comida</span></button>
      ${day === today ? planCardHtml() : ''}
      <div class="fd-meals">${s.meals.map(mealHtml).join('')}</div>`;
  }

  // ⋯: lo que no se usa en cada comida
  function menuHtml(data, g, today) {
    return `
      <div class="food-menu">
        <button type="button" class="food-link food-back" data-act="closeMenu">‹ Volver</button>
        <h3>Metas del día</h3>
        ${targetsCardHtml(data.goals || {})}
        <button type="button" class="food-menu-row" data-act="goals">
          ${g.auto ? 'Poner metas a mano' : g.protein_g || g.kcal ? 'Cambiar metas a mano' : 'Poner metas a mano'}<span>›</span>
        </button>
        ${goalsOpen ? `
          <div class="food-form food-goals">
            <label><span class="muted">Meta proteína (g)</span>
              <input id="fgProt" class="input" type="text" inputmode="decimal" data-numeric="decimal" value="${g.protein_g ?? ''}"></label>
            <label><span class="muted">Meta calorías (kcal)</span>
              <input id="fgKcal" class="input" type="text" inputmode="numeric" data-numeric="integer" value="${g.kcal ?? ''}"></label>
            <label><span class="muted">Clave USDA propia (opcional, gratis en api.data.gov)</span>
              <input id="fgUsda" class="input" type="text" autocomplete="off" spellcheck="false" placeholder="Sin clave usa la de prueba" value="${esc(getUsdaKey())}"></label>
            <button type="button" class="primary" data-act="saveGoals">Guardar</button>
          </div>` : ''}
        ${day === today ? `<h3>Salud de iPhone</h3>${healthHtml(data)}` : ''}
        <p class="muted food-menu-note">Por ahora todo se guarda en este teléfono.</p>
      </div>`;
  }

  function healthHtml(data) {
    const pend = healthPending(data, todayLocalISO());
    const sent = pend.sent;
    const sentAny = (+sent.protein_g || 0) > 0 || (+sent.kcal || 0) > 0;
    const hasPending = pend.protein_g > 0 || pend.kcal > 0;
    let note = '';
    if (pend.over) note = 'Borraste o bajaste algo después de enviarlo. Salud no deja restar desde acá: corregilo en la app Salud.';
    else if (sentAny && !hasPending) note = `Todo enviado a Salud (${fmtNum(sent.protein_g)} g · ${fmtNum(sent.kcal)} kcal).`;
    else if (sentAny) note = `Ya en Salud: ${fmtNum(sent.protein_g)} g · ${fmtNum(sent.kcal)} kcal.`;
    else if (!hasPending) note = 'Cuando anotes comida de hoy, la podés enviar a Salud.';
    return `
      <div class="food-health">
        ${hasPending ? `<button type="button" class="secondary food-health-btn" data-act="health">
          Enviar a Salud · ${fmtNum(pend.protein_g)} g · ${fmtNum(pend.kcal)} kcal</button>` : ''}
        ${note ? `<p class="muted food-health-note">${esc(note)}</p>` : ''}
        ${sent.prev ? '<button type="button" class="ghost-btn-sm food-health-undo" data-act="healthUndo">No llegó a Salud, volver a enviar</button>' : ''}
      </div>`;
  }

  function sendToHealth() {
    const data = loadFood();
    const d = todayLocalISO();
    const pend = healthPending(data, d);
    if (!(pend.protein_g > 0 || pend.kcal > 0)) { render(); return; }
    // En la app de iPhone se anota directo en Salud (HealthKit), sin atajo,
    // y solo se marca como enviado cuando Salud lo aceptó.
    if (IS_NATIVE) {
      nativeCall('healthSave', { date: d, protein_g: pend.protein_g, kcal: pend.kcal })
        .then(r => {
          if (!r?.ok) throw new Error(r?.error || 'Salud no aceptó los datos');
          markHealthSent(loadFood(), d, pend, false);
        })
        .catch(e => window.alert('No se pudo anotar en Salud: ' + (e?.message || e)));
      return;
    }
    // Se marca como enviado al abrir el atajo (la app no puede saber si terminó).
    // "prev" permite deshacer si el atajo falló.
    markHealthSent(data, d, pend, true);
    window.location.href = shortcutUrl(pend);
  }

  function markHealthSent(data, d, pend, keepPrev) {
    const before = data.health[d] || { protein_g: 0, kcal: 0 };
    data.health = { ...data.health };
    data.health[d] = {
      protein_g: r1((+before.protein_g || 0) + pend.protein_g),
      kcal: Math.round((+before.kcal || 0) + pend.kcal)
    };
    if (keepPrev) data.health[d].prev = { protein_g: +before.protein_g || 0, kcal: +before.kcal || 0 };
    // Solo se guarda una semana de este registro
    const cutoff = shiftDate(d, -7);
    Object.keys(data.health).forEach(k => { if (k < cutoff) delete data.health[k]; });
    saveFood(data);
    render();
  }

  function undoHealth() {
    const data = loadFood();
    const d = todayLocalISO();
    const cur = data.health?.[d];
    if (!cur?.prev) return;
    data.health = { ...data.health, [d]: { protein_g: cur.prev.protein_g, kcal: cur.prev.kcal } };
    saveFood(data);
    render();
  }

  // ---------- Eventos ----------
  content.onclick = (e) => {
    const btn = e.target.closest('button');
    if (!btn) return;

    if (planCardTap(btn, render)) return;
    if (btn.dataset.meal) { openMeal({ meal: btn.dataset.meal, day, onSave: render }); return; }

    if (btn.dataset.day) {
      const today = todayLocalISO();
      if (btn.dataset.day === 'today') day = today;
      else {
        const next = shiftDate(day, +btn.dataset.day);
        day = next > today ? today : next;
      }
      render();
      return;
    }

    const act = btn.dataset.act;
    if (act === 'addMeal') openMeal({ day, onSave: render });
    else if (act === 'goals') { goalsOpen = !goalsOpen; render(); }
    else if (act === 'closeMenu') { menuOpen = false; goalsOpen = false; render(); }
    else if (act === 'openMenuGoals') { menuOpen = true; goalsOpen = false; render(); }
    else if (act === 'health') sendToHealth();
    else if (act === 'healthUndo') undoHealth();
    else if (act === 'targets') {
      openTargets({
        isAuto: () => effectiveGoals(loadFood().goals || {}).auto,
        onUse: () => { const d = loadFood(); d.goals = { ...d.goals, auto: true }; saveFood(d); },
        onClose: render
      });
    } else if (act === 'saveGoals') {
      const data = loadFood();
      const p = parseNum(content.querySelector('#fgProt').value);
      const k = parseNum(content.querySelector('#fgKcal').value);
      const newP = p && p > 0 ? p : null, newK = k && k > 0 ? Math.round(k) : null;
      // Si las metas eran las calculadas y no se cambiaron, siguen en automático
      const eff = effectiveGoals(data.goals || {});
      const keepAuto = eff.auto && newP === eff.protein_g && newK === eff.kcal;
      data.goals = { protein_g: newP, kcal: newK, auto: keepAuto };
      saveFood(data);
      setUsdaKey(content.querySelector('#fgUsda').value);
      goalsOpen = false;
      menuOpen = false;
      render();
    }
  };

  // Enter en las metas a mano = Guardar
  content.addEventListener('keydown', (e) => {
    if (e.key !== 'Enter' || !e.target.closest('.food-goals')) return;
    e.preventDefault();
    content.querySelector('[data-act="saveGoals"]')?.click();
  });

  render();
}
