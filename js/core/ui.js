// =========================================================
// js/core/ui.js
// Componentes UI genéricos (modal, etc.).
// =========================================================
import { $ } from './utils.js';

export function modal(title, html, submit) {
  // Cada ventana empieza con el estilo normal (la de agregar ejercicio al
  // entreno se pone a pantalla completa después de abrirse).
  $('#modal').classList.remove('modal-top', 'modal-no-x');
  $('#modalTitle').textContent = title;
  $('#modalBody').innerHTML = html;
  $('#modal').classList.remove('hidden');
  const box = $('#modalBody').closest('.modal-box');
  if (box) box.scrollTop = 0;   // antes abría por donde había quedado la anterior
  submit();
}

// Convierte un <select> corto en botones para tocar (el select queda oculto y
// sincronizado, así el resto del código sigue leyendo su valor igual).
export function segmentSelect(select) {
  if (!select || select.dataset.seg) return;
  select.dataset.seg = '1';
  const opts = [...select.options].filter(o => o.value !== '');
  const seg = document.createElement('div');
  seg.className = 'seg';
  seg.setAttribute('role', 'radiogroup');
  const paint = () => seg.querySelectorAll('button').forEach(b => {
    const on = b.dataset.v === select.value;
    b.classList.toggle('on', on);
    b.setAttribute('aria-checked', String(on));
  });
  opts.forEach(o => {
    const b = document.createElement('button');
    b.type = 'button';
    b.dataset.v = o.value;
    b.setAttribute('role', 'radio');
    b.textContent = o.textContent;
    b.onclick = () => {
      select.value = select.value === o.value && select.querySelector('option[value=""]') ? '' : o.value;
      paint();
      select.dispatchEvent(new Event('change', { bubbles: true }));
    };
    seg.appendChild(b);
  });
  select.hidden = true;
  select.after(seg);
  paint();
}

export function closeModal() {
  $('#modal').classList.add('hidden');
  $('#modalBody').innerHTML = '';
}

export function initUI() {
  $('#closeModal').onclick = closeModal;
  $('#modal').onclick = e => { if (e.target.id === 'modal') closeModal(); };
}
