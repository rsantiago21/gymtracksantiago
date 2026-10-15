// =========================================================
// js/core/ui.js
// Componentes UI genéricos (modal, etc.).
// =========================================================
import { $ } from './utils.js';

export function modal(title, html, submit) {
  $('#modalTitle').textContent = title;
  $('#modalBody').innerHTML = html;
  $('#modal').classList.remove('hidden');
  submit();
}

export function closeModal() {
  $('#modal').classList.add('hidden');
  $('#modalBody').innerHTML = '';
}

export function initUI() {
  $('#closeModal').onclick = closeModal;
  $('#modal').onclick = e => { if (e.target.id === 'modal') closeModal(); };
}
