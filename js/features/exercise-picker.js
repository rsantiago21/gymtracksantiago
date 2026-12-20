// =========================================================
// js/features/exercise-picker.js
// Selector de ejercicios a pantalla completa (lo pidió Santiago: la lista
// que se abría debajo del buscador quedaba cortada por el teclado).
// Buscador arriba, filtros por músculo, se tocan varios ejercicios y se
// agregan todos juntos con el botón de abajo.
// =========================================================
import { esc, activeExercises } from '../core/utils.js';

const MUSCLE_ORDER = ['Pecho', 'Espalda', 'Hombros', 'Bíceps', 'Tríceps', 'Antebrazo',
  'Pierna', 'Piernas', 'Cuádriceps', 'Femoral', 'Glúteos', 'Pantorrilla', 'Core', 'Abdomen', 'Cardio', 'Otro'];

const SEARCH_ICON = '<svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><circle cx="11" cy="11" r="7"/><path d="m20 20-4-4"/></svg>';

const fold = s => String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().trim();

/**
 * @param {object} o
 * @param {string[]} o.already  ejercicios que ya están en la rutina
 * @param {(names:string[]) => void} o.onDone  recibe los nuevos, en el orden en que se tocaron
 * @param {() => void} [o.onSilhouette]  abre el selector de la silueta
 */
export function openExercisePicker({ already = [], onDone, onSilhouette } = {}) {
  const inRoutine = new Set(already.map(n => n.toLowerCase()));
  const picked = [];          // nombres, en orden de toque
  let muscle = '';
  let query = '';

  const all = activeExercises().slice().sort((a, b) => a.name.localeCompare(b.name, 'es'));
  const groups = [...new Set(all.map(e => e.muscle_group).filter(Boolean))]
    .sort((a, b) => {
      const ia = MUSCLE_ORDER.indexOf(a), ib = MUSCLE_ORDER.indexOf(b);
      return (ia < 0 ? 99 : ia) - (ib < 0 ? 99 : ib) || a.localeCompare(b, 'es');
    });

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
    <div class="xp-chips" role="tablist" aria-label="Filtrar por músculo">
      <button type="button" class="xp-chip on" data-m="">Todos</button>
      ${groups.map(g => `<button type="button" class="xp-chip" data-m="${esc(g)}">${esc(g)}</button>`).join('')}
      ${onSilhouette ? '<button type="button" class="xp-chip xp-sil">En la silueta</button>' : ''}
    </div>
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

  const close = () => {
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
      (!muscle || e.muscle_group === muscle) &&
      (!q || fold(e.name).includes(q))
    );
    if (!rows.length) {
      list.innerHTML = `<div class="xp-empty">No encontré ejercicios${q ? ` con «${esc(query.trim())}»` : ''}.</div>`;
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

  el.querySelectorAll('.xp-chip[data-m]').forEach(chip => {
    chip.addEventListener('click', () => {
      muscle = chip.dataset.m;
      el.querySelectorAll('.xp-chip[data-m]').forEach(c => c.classList.toggle('on', c === chip));
      list.scrollTop = 0;
      render();
    });
  });
  el.querySelector('.xp-sil')?.addEventListener('click', () => {
    const names = picked.slice();
    close();
    if (names.length) onDone?.(names);
    onSilhouette();
  });

  el.querySelector('.xp-cancel').addEventListener('click', close);
  el.querySelector('.xp-done').addEventListener('click', finish);
  add.addEventListener('click', finish);

  render();
  paintFoot();
  return { close };
}
