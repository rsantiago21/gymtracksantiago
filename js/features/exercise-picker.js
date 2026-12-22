// =========================================================
// js/features/exercise-picker.js
// Selector de ejercicios a pantalla completa (lo pidió Santiago: la lista
// que se abría debajo del buscador quedaba cortada por el teclado).
// Buscador arriba y "Buscar por músculo", que abre la silueta: se toca un
// músculo y la lista muestra solo sus ejercicios. Se tocan varios y se
// agregan todos juntos con el botón de abajo.
// =========================================================
import { esc, activeExercises } from '../core/utils.js';
import { openMuscleZonePicker, zoneExerciseNames } from './body/muscle-sheet.js';
import { enableExerciseInfo } from './workout/exercise-info.js';

const BODY_ICON = '<svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="4.5" r="2"/><path d="M7 8.5h10M12 8.5v6M12 14.5l-3 6.5M12 14.5l3 6.5M7 8.5l-2 5M17 8.5l2 5"/></svg>';
const SEARCH_ICON = '<svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><circle cx="11" cy="11" r="7"/><path d="m20 20-4-4"/></svg>';

const fold = s => String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().trim();

/**
 * @param {object} o
 * @param {string[]} o.already  ejercicios que ya están en la rutina
 * @param {(names:string[]) => void} o.onDone  recibe los nuevos, en el orden en que se tocaron
 */
export function openExercisePicker({ already = [], onDone } = {}) {
  const inRoutine = new Set(already.map(n => n.toLowerCase()));
  const picked = [];          // nombres, en orden de toque
  let zone = null;            // { label, names:Set } al filtrar por músculo
  let query = '';

  const all = activeExercises().slice().sort((a, b) => a.name.localeCompare(b.name, 'es'));

  const el = document.createElement('div');
  el.className = 'xp';
  el.setAttribute('role', 'dialog');
  el.setAttribute('aria-modal', 'true');
  el.setAttribute('aria-label', 'Agregar ejercicios');
  el.innerHTML = `
    <div class="xp-top">
      <button type="button" class="xp-link xp-cancel">Cancelar</button>
      <b class="xp-title">Agregar ejercicios</b>
      <button type="button" class="xp-link xp-done">Listo</button>
    </div>
    <label class="xp-search">
      ${SEARCH_ICON}
      <input type="search" class="xp-input" placeholder="Buscar ejercicio" aria-label="Buscar ejercicio"
        inputmode="search" enterkeyhint="search" autocomplete="off" autocorrect="off" autocapitalize="off" spellcheck="false">
      <button type="button" class="xp-clear" aria-label="Borrar búsqueda" hidden>×</button>
    </label>
    <div class="xp-filters">
      <button type="button" class="xp-muscle">${BODY_ICON}<span>Buscar por músculo</span></button>
      <span class="xp-zone" hidden><b></b><button type="button" class="xp-zone-x" aria-label="Quitar filtro de músculo">×</button></span>
    </div>
    <p class="muted lp-hint xp-hint">Mantené presionado un ejercicio para ver qué trabaja y cómo se hace.</p>
    <div class="xp-list" role="listbox" aria-multiselectable="true"></div>
    <div class="xp-foot">
      <button type="button" class="primary xp-add" disabled>Elegí ejercicios</button>
    </div>`;
  document.body.appendChild(el);
  document.body.classList.add('xp-open');

  const list = el.querySelector('.xp-list');
  const input = el.querySelector('.xp-input');
  const clear = el.querySelector('.xp-clear');
  const add = el.querySelector('.xp-add');
  const stopInfo = enableExerciseInfo(list, '.xp-row');

  const close = () => {
    stopInfo();
    el.remove();
    document.body.classList.remove('xp-open');
  };
  const finish = () => {
    const names = picked.slice();
    close();
    if (names.length) onDone?.(names);
  };

  const paintFoot = () => {
    const n = picked.length;
    add.disabled = !n;
    add.textContent = n ? `Agregar ${n} ${n === 1 ? 'ejercicio' : 'ejercicios'}` : 'Elegí ejercicios';
    el.querySelector('.xp-done').textContent = n ? `Listo (${n})` : 'Listo';
  };

  const render = () => {
    const q = fold(query);
    const rows = all.filter(e =>
      (!zone || zone.names.has(e.name)) &&
      (!q || fold(e.name).includes(q))
    );
    if (!rows.length) {
      list.innerHTML = `<div class="xp-empty">No encontré ejercicios${q ? ` con «${esc(query.trim())}»` : ''}${zone ? ` para ${esc(zone.label)}` : ''}.</div>`;
      return;
    }
    list.innerHTML = rows.map(e => {
      const have = inRoutine.has(e.name.toLowerCase());
      const on = picked.includes(e.name);
      return `<button type="button" class="xp-row${on ? ' on' : ''}${have ? ' have' : ''}" role="option"
          aria-selected="${on || have}" data-name="${esc(e.name)}" ${have ? 'disabled' : ''}>
          <span class="xp-check" aria-hidden="true"></span>
          <span class="xp-name">${esc(e.name)}${have ? '<small>Ya está en la rutina</small>' : ''}</span>
          ${e.muscle_group ? `<span class="xp-mus">${esc(e.muscle_group)}</span>` : ''}
        </button>`;
    }).join('');
  };

  list.addEventListener('click', ev => {
    const row = ev.target.closest('.xp-row');
    if (!row || row.disabled) return;
    const name = row.dataset.name;
    const i = picked.indexOf(name);
    if (i >= 0) picked.splice(i, 1); else picked.push(name);
    row.classList.toggle('on', i < 0);
    row.setAttribute('aria-selected', String(i < 0));
    paintFoot();
  });

  input.addEventListener('input', () => {
    query = input.value;
    clear.hidden = !query;
    list.scrollTop = 0;
    render();
  });
  input.addEventListener('keydown', ev => { if (ev.key === 'Enter') { ev.preventDefault(); input.blur(); } });
  clear.addEventListener('click', ev => {
    ev.preventDefault();
    input.value = ''; query = ''; clear.hidden = true;
    render();
  });
  // Al bajar la lista se esconde el teclado, así se ve toda
  list.addEventListener('touchstart', () => { if (document.activeElement === input) input.blur(); }, { passive: true });

  const zoneChip = el.querySelector('.xp-zone');
  const muscleBtn = el.querySelector('.xp-muscle');
  const paintZone = () => {
    zoneChip.hidden = !zone;
    muscleBtn.classList.toggle('on', !!zone);
    muscleBtn.querySelector('span').textContent = zone ? 'Otro músculo' : 'Buscar por músculo';
    if (zone) zoneChip.querySelector('b').textContent = zone.label;
  };
  muscleBtn.addEventListener('click', () => {
    if (document.activeElement === input) input.blur();
    openMuscleZonePicker({
      onZone: (zoneId, label) => {
        zone = { label, names: new Set(zoneExerciseNames(zoneId)) };
        paintZone();
        list.scrollTop = 0;
        render();
      }
    });
  });
  el.querySelector('.xp-zone-x').addEventListener('click', () => {
    zone = null; paintZone(); render();
  });

  el.querySelector('.xp-cancel').addEventListener('click', close);
  el.querySelector('.xp-done').addEventListener('click', finish);
  add.addEventListener('click', finish);

  render();
  paintFoot();
  return { close };
}
