// =========================================================
// js/features/workout/set-kind-menu.js
// Menú chico para marcar el tipo de una serie (normal, calentamiento,
// drop set, al fallo). Se abre al tocar el número de la serie en la
// tabla o el botón de tipo del panel de abajo.
// =========================================================
import { esc } from '../../core/utils.js';
import { SET_KINDS, normKind, kindInfo } from '../../core/set-kind.js';

let menu = null;

export function rowKind(row) {
  return normKind(row?.dataset.kind);
}

// Cambia el tipo de una fila y renumera su tarjeta. Dispara "input" para
// que se guarde el borrador y se actualicen el resumen y el panel.
export function setRowKind(row, kind) {
  if (!row) return;
  const k = normKind(kind);
  SET_KINDS.forEach(x => row.classList.remove('kind-' + x.id));
  if (k === 'normal') delete row.dataset.kind;
  else { row.dataset.kind = k; row.classList.add('kind-' + k); }
  const card = row.closest('.exercise-card');
  if (card) paintSetNumbers(card);
  row.dispatchEvent(new Event('input', { bubbles: true }));
}

// Número de cada serie: calentamiento "C", drop "D", al fallo "F";
// las normales se numeran sin contar los calentamientos.
export function paintSetNumbers(card) {
  let n = 0;
  card.querySelectorAll('.set-row').forEach(r => {
    const info = kindInfo(r.dataset.kind);
    if (info.id !== 'warmup') n++;
    const el = r.querySelector('.set-num');
    if (!el) return;
    el.textContent = info.short || String(n);
    el.title = info.id === 'normal' ? 'Tocá para cambiar el tipo de serie' : info.label;
    el.setAttribute('aria-label', `Serie ${n}${info.id === 'normal' ? '' : ', ' + info.label}. Cambiar tipo`);
  });
}

export function closeSetKindMenu() {
  if (!menu) return;
  menu.remove();
  menu = null;
  document.removeEventListener('pointerdown', onOutside, true);
  document.removeEventListener('keydown', onKey, true);
}

function onOutside(e) {
  if (menu && !menu.contains(e.target)) closeSetKindMenu();
}
function onKey(e) {
  if (e.key === 'Escape') closeSetKindMenu();
}

export function openSetKindMenu(row, anchor, { onPick } = {}) {
  closeSetKindMenu();
  if (!row) return;
  const current = rowKind(row);
  menu = document.createElement('div');
  menu.className = 'set-kind-menu';
  menu.setAttribute('role', 'menu');
  menu.innerHTML = SET_KINDS.map(k => `
    <button type="button" role="menuitemradio" aria-checked="${k.id === current}"
      class="skm-item${k.id === current ? ' on' : ''}" data-kind="${k.id}">
      <span class="skm-badge kind-${k.id}">${esc(k.short || '#')}</span>
      <span class="skm-text"><b>${esc(k.label)}</b><small>${esc(k.hint)}</small></span>
    </button>`).join('');
  document.body.appendChild(menu);

  // Junto al botón; si no cabe abajo, arriba.
  const r = (anchor || row).getBoundingClientRect();
  const mh = menu.offsetHeight, mw = menu.offsetWidth;
  const vh = window.innerHeight, vw = window.innerWidth;
  let top = r.bottom + 6;
  if (top + mh > vh - 8) top = Math.max(8, r.top - mh - 6);
  const left = Math.min(Math.max(8, r.left), Math.max(8, vw - mw - 8));
  menu.style.top = top + 'px';
  menu.style.left = left + 'px';

  menu.querySelectorAll('.skm-item').forEach(b => {
    b.onclick = (e) => {
      e.stopPropagation();
      setRowKind(row, b.dataset.kind);
      if (navigator.vibrate) navigator.vibrate(8);
      closeSetKindMenu();
      if (onPick) onPick(b.dataset.kind);
    };
  });
  setTimeout(() => {
    document.addEventListener('pointerdown', onOutside, true);
    document.addEventListener('keydown', onKey, true);
  }, 0);
  menu.querySelector('.skm-item.on')?.focus({ preventScroll: true });
}
