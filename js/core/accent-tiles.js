// =========================================================
// js/core/accent-tiles.js
// Cuadritos de los colores listos en Ajustes: medio cuerpo de la silueta con
// cada color sobre el tema puesto, y un punto con el color de los botones.
// =========================================================
import { SILHOUETTE_SVG } from '../features/body/silhouette-paths.js';
import { ACCENTS } from './accents.js';
import { accentColors } from './theme.js';

// Zonas "entrenadas" del dibujo, con distinta fuerza como en Inicio.
const HEAT = { chest: 1, front_delts: .55, biceps_short: .55, biceps_long: .55, abs: .2 };
let _body = null;
function bodySvg() {
  if (_body) return _body;
  const paths = [...SILHOUETTE_SVG.matchAll(/<path class="sil-piece([^"]*)"([^>]*?)id="front-[^"]*" d="([^"]+)"/g)]
    .map(([, cls, attrs, d]) => {
      const heat = HEAT[(attrs.match(/data-zone="([^"]+)"/) || [])[1]];
      const c = cls.includes('sil-decor') ? ' class="d"' : heat ? ` class="h" style="--heat:${heat}"` : '';
      return `<path${c} d="${d}"/>`;
    }).join('');
  _body = `<svg class="at-body" viewBox="26 34 324 290" preserveAspectRatio="xMidYMin slice" aria-hidden="true">${paths}</svg>`;
  return _body;
}

// Pone en `box` los colores del tema que se está viendo (con Auto, el que toque)
// y marca el que está en uso.
export function renderAccentTiles(box, accent) {
  const theme = document.documentElement.dataset.theme;
  const list = ACCENTS[theme] || ACCENTS.dark;
  const now = String(accent || '').toLowerCase();
  if (box.dataset.for !== theme) {
    box.dataset.for = theme;
    box.innerHTML = list.map(a => {
      const c = accentColors(a.hex, theme);
      return `
      <button type="button" class="accent-tile" data-accent="${a.hex}" style="--accent:${c.accent};--heat-color:${c.heat}">
        <span class="at-pv">${bodySvg()}<span class="at-dot"></span></span>
        <b>${a.name}</b>
      </button>`;
    }).join('');
  }
  box.querySelectorAll('.accent-tile').forEach(t => {
    const on = t.dataset.accent === now;
    t.classList.toggle('active', on);
    t.setAttribute('aria-pressed', String(on));
  });
}
