// =========================================================
// js/charts/radar.js
// Radar hexagonal SVG (6 ejes). Sin dependencias externas.
// =========================================================

/**
 * @param {Object} opts
 * @param {string[]} opts.labels           Nombres de los ejes (6).
 * @param {number[]} opts.current           Valores normalizados 0..1 (actual).
 * @param {number[]} opts.previous          Valores normalizados 0..1 (anterior).
 * @param {string}  opts.color              Color del polígono actual.
 * @param {string}  [opts.previousColor]    Color del polígono anterior.
 * @param {number}  [opts.size]             Tamaño en px (lado del viewBox).
 */
export function drawRadar({
  labels,
  current,
  previous,
  color,
  previousColor = 'var(--muted)',
  size = 320
}) {
  const W = size, H = size;
  const cx = W / 2, cy = H / 2;
  const R = Math.min(W, H) / 2 - 44;   // margen para labels
  const N = labels.length;
  if (N < 3) return '';

  const angle = i => -Math.PI / 2 + (2 * Math.PI * i) / N;
  const pt = (i, r) => {
    const a = angle(i);
    return [cx + Math.cos(a) * r, cy + Math.sin(a) * r];
  };

  // Grid: 4 anillos concéntricos
  const rings = 4;
  let grid = '';
  for (let k = 1; k <= rings; k++) {
    const r = (R * k) / rings;
    const pts = labels.map((_, i) => pt(i, r).join(',')).join(' ');
    grid += `<polygon points="${pts}" fill="none" stroke="currentColor" stroke-opacity="0.15" stroke-width="1"/>`;
  }
  // Ejes radiales
  for (let i = 0; i < N; i++) {
    const [x, y] = pt(i, R);
    grid += `<line x1="${cx}" y1="${cy}" x2="${x}" y2="${y}" stroke="currentColor" stroke-opacity="0.15" stroke-width="1"/>`;
  }

  // Labels
  const labelsHtml = labels.map((label, i) => {
    const [x, y] = pt(i, R + 22);
    const anchor = Math.abs(x - cx) < 4 ? 'middle' : (x > cx ? 'start' : 'end');
    return `<text x="${x}" y="${y + 4}" text-anchor="${anchor}" fill="currentColor" fill-opacity="0.7" font-size="12">${label}</text>`;
  }).join('');

  const poly = (values, stroke, fill, opacity) => {
    const pts = values.map((v, i) => pt(i, R * clamp01(v)).join(',')).join(' ');
    return `<polygon points="${pts}" fill="${fill}" fill-opacity="${opacity}" stroke="${stroke}" stroke-width="2" stroke-linejoin="round"/>`;
  };

  const prevHtml = previous
    ? poly(previous, previousColor, previousColor, 0.08)
    : '';
  const currHtml = poly(current, color, color, 0.18);

  return `
    <svg class="radar-chart" viewBox="0 0 ${W} ${H}" xmlns="http://www.w3.org/2000/svg" style="color:var(--text);width:100%;height:auto;display:block">
      ${grid}
      ${labelsHtml}
      ${prevHtml}
      ${currHtml}
    </svg>`;
}

function clamp01(v) { return Math.max(0, Math.min(1, v || 0)); }
