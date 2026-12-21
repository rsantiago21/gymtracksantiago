// =========================================================
// js/features/food/overview.js
// Progreso → Comida: resumen visual del día (anillos de proteína y
// calorías), los tiempos de comida con un botón + cada uno, repetir con
// un toque y los últimos 7 días. Para anotar se abre la ventana de Comida.
// =========================================================
import { icon } from '../../core/icons.js';
import { esc, todayLocalISO } from '../../core/utils.js';
import { MEALS, guessMeal, foodDaySummary, foodLastDays, foodQuickPicks, quickAdd, openFoodLog } from './index.js';

const DAY_SHORT = ['Dom', 'Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb'];

function fmtNum(n) {
  const v = Math.round((+n || 0) * 10) / 10;
  return Number.isInteger(v) ? v.toLocaleString('es-CR') : v.toFixed(1).replace('.', ',');
}

function ringHtml(label, value, goal, unit) {
  const size = 112, stroke = 10, r = (size - stroke) / 2, c = 2 * Math.PI * r;
  const pct = goal ? Math.min(1, value / goal) : 0;
  const left = goal ? Math.max(0, goal - value) : 0;
  return `
    <div class="fh-ring">
      <svg width="${size}" height="${size}" viewBox="0 0 ${size} ${size}" aria-hidden="true">
        <circle cx="${size / 2}" cy="${size / 2}" r="${r}" fill="none" stroke="var(--line)" stroke-width="${stroke}"/>
        ${goal ? `<circle cx="${size / 2}" cy="${size / 2}" r="${r}" fill="none" stroke="var(--accent)" stroke-width="${stroke}"
          stroke-dasharray="${pct * c} ${c}" stroke-linecap="round" transform="rotate(-90 ${size / 2} ${size / 2})"/>` : ''}
      </svg>
      <div class="fh-ring-center"><b>${fmtNum(value)}</b><small>${esc(unit)}</small></div>
      <span class="fh-ring-label">${esc(label)}</span>
      <small class="muted">${goal ? (left > 0 ? `faltan ${fmtNum(left)} ${esc(unit)}` : '¡meta cumplida!') : 'sin meta'}</small>
    </div>`;
}

export function renderFoodHub(container) {
  if (!container) return;
  const today = todayLocalISO();
  const s = foodDaySummary(today);
  const g = s.goals;
  const nowMeal = guessMeal(Date.now());

  // Los cuatro tiempos de siempre y cualquier otro que se haya usado hoy
  const meals = MEALS.map(m => s.meals.find(x => x.name === m.name) || { name: m.name, items: [], protein_g: 0, kcal: 0, at: m.at });
  s.meals.forEach(x => { if (!meals.some(m => m.name === x.name)) meals.push(x); });
  meals.sort((a, b) => a.at - b.at);

  const { recent, saved } = foodQuickPicks();
  const days = foodLastDays(7);
  const maxP = Math.max(1, g.protein_g || 0, ...days.map(d => d.protein_g));
  const logged = days.filter(d => d.count);
  const goalPct = g.protein_g ? Math.round((g.protein_g / maxP) * 100) : null;
  const avgP = logged.length ? logged.reduce((a, d) => a + d.protein_g, 0) / logged.length : 0;
  const avgK = logged.length ? logged.reduce((a, d) => a + d.kcal, 0) / logged.length : 0;

  container.innerHTML = `
    <div class="fh">
      <div class="fh-rings">
        ${ringHtml('Proteína', s.protein_g, g.protein_g, 'g')}
        ${ringHtml('Calorías', s.kcal, g.kcal, 'kcal')}
      </div>
      ${s.items.some(e => e.carbs_g != null || e.fat_g != null)
        ? `<p class="muted fh-macros">Carbohidratos ${fmtNum(s.carbs_g)} g · Grasa ${fmtNum(s.fat_g)} g</p>` : ''}

      <div class="fh-meals">
        ${meals.map(m => `
          <button type="button" class="fh-meal${m.items.length ? ' has' : ''}${m.name === nowMeal ? ' now' : ''}" data-fh-meal="${esc(m.name)}">
            <span class="fh-meal-top">
              <b>${esc(m.name)}</b>
              <span class="fh-plus" aria-hidden="true">+</span>
            </span>
            ${m.items.length
              ? `<span class="fh-meal-num">${fmtNum(m.protein_g)} g · ${fmtNum(m.kcal)} kcal</span>
                 <small class="muted">${esc(m.items.map(e => e.name).join(', '))}</small>`
              : `<small class="muted">Tocá para añadir</small>`}
          </button>`).join('')}
      </div>

      ${saved.length || recent.length ? `
        <div class="fh-quick">
          <h3>Repetir con un toque <small class="muted">· va a ${esc(nowMeal)}</small></h3>
          <div class="fh-chips">
            ${saved.map(t => `<button type="button" class="fh-chip saved" data-fh-saved="${esc(t.id)}">${icon('star', 14)} ${esc(t.name)}</button>`).join('')}
            ${recent.map(r => `<button type="button" class="fh-chip" data-fh-recent="${esc(r.id)}">${esc(r.name)}${r.grams ? ` · ${fmtNum(r.grams)} g` : ''}</button>`).join('')}
          </div>
          <p class="muted fh-toast" id="fhToast" hidden></p>
        </div>` : ''}

      <div class="fh-week">
        <h3>Proteína últimos 7 días${g.protein_g ? ` <small class="muted">· línea = meta ${fmtNum(g.protein_g)} g</small>` : ''}</h3>
        <div class="fh-bars">
          ${days.map(d => {
            const [y, mo, da] = d.day.split('-').map(Number);
            const name = d.day === today ? 'Hoy' : DAY_SHORT[new Date(y, mo - 1, da).getDay()];
            const h = Math.round((d.protein_g / maxP) * 100);
            const hit = g.protein_g && d.protein_g >= g.protein_g;
            return `<div class="fh-bar"><small>${d.count ? Math.round(d.protein_g) : ''}</small><span><i style="height:${Math.max(d.count ? 4 : 0, h)}%" class="${hit ? 'hit' : ''}"></i>${goalPct != null ? `<b class="fh-goal" style="bottom:${goalPct}%"></b>` : ''}</span><small class="muted">${name}</small></div>`;
          }).join('')}
        </div>
        <p class="muted fh-avg">${logged.length
          ? `Promedio de los días anotados: ${fmtNum(Math.round(avgP))} g proteína · ${fmtNum(Math.round(avgK))} kcal`
          : 'Cuando anotes comidas vas a ver aquí tu semana.'}</p>
      </div>

      <button type="button" class="secondary fh-open" data-fh-open>Ver todo · metas · días anteriores</button>
    </div>`;

  container.onclick = (e) => {
    const b = e.target.closest('button');
    if (!b) return;
    if (b.dataset.fhMeal) { openFoodLog({ meal: b.dataset.fhMeal, focus: 'search' }); return; }
    if (b.hasAttribute('data-fh-open')) { openFoodLog(); return; }
    const n = b.dataset.fhSaved ? quickAdd({ savedId: b.dataset.fhSaved, meal: nowMeal })
      : b.dataset.fhRecent ? quickAdd({ entryId: b.dataset.fhRecent, meal: nowMeal }) : 0;
    if (n) {
      renderFoodHub(container);
      const t = container.querySelector('#fhToast');
      if (t) { t.textContent = `Anotado en ${nowMeal}. Para editarlo, tocá ${nowMeal}.`; t.hidden = false; }
    }
  };
}
