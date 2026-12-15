// =========================================================
// js/features/body/recap.js
// Al terminar un entreno: la silueta de frente y de espalda con los
// músculos de ese entreno encendiéndose uno tras otro, y un resumen corto.
// =========================================================
import { esc } from '../../core/utils.js';
import { workSets } from '../../core/set-kind.js';
import { state } from '../../core/state.js';
import { renderSilhouette } from './silhouette.js';
import { setsByZoneForBlocks, normalizeHeat, heatSummaryHtml } from './heatmap.js';

const reduceMotion = () => {
  try { return window.matchMedia('(prefers-reduced-motion: reduce)').matches; } catch { return false; }
};

function lightOrder(handles) {
  // Un solo orden para las dos vistas: de más a menos trabajado
  const lit = handles.flatMap(h => Object.values(h.pieceMap).filter(el => el.classList.contains('is-heat')));
  const zones = [...new Set(
    lit.sort((a, b) => (+b.style.getPropertyValue('--heat') || 0) - (+a.style.getPropertyValue('--heat') || 0))
       .map(el => el.dataset.zone)
  )];
  lit.forEach(el => el.style.setProperty('--i', String(zones.indexOf(el.dataset.zone))));
  return zones.length;
}

export function showWorkoutRecap({ name = 'Entrenamiento', blocks = [], durationMinutes = null } = {}) {
  const totals = setsByZoneForBlocks(blocks, state.db.exerciseAnatomy, state.db.exercises);
  if (!Object.keys(totals).length) return;   // nada que pintar (p. ej. solo cardio sin músculos)
  const heat = normalizeHeat(totals);
  const sets = blocks.reduce((a, b) => a + workSets(b).length, 0);
  const mins = durationMinutes ? Math.round(durationMinutes) : null;

  document.querySelector('.sil-recap')?.remove();
  const box = document.createElement('div');
  box.className = 'sil-recap';
  box.setAttribute('role', 'dialog');
  box.setAttribute('aria-label', 'Entreno terminado');
  box.innerHTML = `
    <div class="sil-recap-box">
      <p class="sil-recap-eyebrow">Entreno terminado</p>
      <h2>${esc(name)}</h2>
      <p class="muted sil-recap-meta">${blocks.length} ${blocks.length === 1 ? 'ejercicio' : 'ejercicios'} · ${sets} ${sets === 1 ? 'serie' : 'series'}${mins ? ` · ${mins} min` : ''}</p>
      <div class="sil-recap-bodies">
        <div class="sil-container" data-recap="front"></div>
        <div class="sil-container" data-recap="back"></div>
      </div>
      ${heatSummaryHtml(totals)}
      <button type="button" class="primary sil-recap-done">Listo</button>
    </div>`;
  document.body.appendChild(box);

  const handles = ['front', 'back'].map(view =>
    renderSilhouette(box.querySelector(`[data-recap="${view}"]`), { view, mode: 'heat', heat, showToggle: false })
  );
  if (!reduceMotion()) {
    lightOrder(handles);
    handles.forEach(h => h.svg.classList.add('sil-lighting', 'sil-lighting-slow'));
  }

  const close = () => {
    box.classList.add('closing');
    setTimeout(() => box.remove(), reduceMotion() ? 0 : 180);
  };
  box.querySelector('.sil-recap-done').onclick = close;
  box.onclick = e => { if (e.target === box) close(); };
  requestAnimationFrame(() => box.classList.add('open'));
}
