// =========================================================
// js/charts/line.js
// Gráfica de línea SVG (sin dependencias externas).
// =========================================================
import { state } from '../core/state.js';

export function drawLineChart(points, opts = {}) {
  const W = 800, H = opts.height || 220;
  const padL = 44, padR = 16, padT = 20, padB = 36;
  const color = opts.color || state.settings.accent;
  const unit = opts.unit || '';
  const target = opts.target;

  if (points.length < 2) return '';

  const xs = points.map(p => new Date(p.x).getTime());
  const ys = points.map(p => p.y);
  const minX = Math.min(...xs), maxX = Math.max(...xs);
  const rawMinY = Math.min(...ys, target != null ? target : Infinity);
  const rawMaxY = Math.max(...ys, target != null ? target : -Infinity);
  const spanY = Math.max(1, rawMaxY - rawMinY);
  const minY = rawMinY - spanY * 0.1;
  const maxY = rawMaxY + spanY * 0.1;

  const xScale = t => padL + ((t - minX) / Math.max(1, maxX - minX)) * (W - padL - padR);
  const yScale = v => padT + (1 - (v - minY) / (maxY - minY)) * (H - padT - padB);

  const gridLines = 4;
  let grid = '';
  for (let i = 0; i <= gridLines; i++) {
    const v = minY + (maxY - minY) * (i / gridLines);
    const y = yScale(v);
    grid += `<line x1="${padL}" y1="${y}" x2="${W - padR}" y2="${y}" stroke="currentColor" stroke-opacity="0.12" stroke-width="1"/>`;
    grid += `<text x="${padL - 8}" y="${y + 4}" text-anchor="end" fill="currentColor" fill-opacity="0.5" font-size="11">${Math.round(v)}</text>`;
  }

  const path = points.map((p, i) =>
    `${i === 0 ? 'M' : 'L'} ${xScale(xs[i])} ${yScale(p.y)}`
  ).join(' ');

  const area = `${path} L ${xScale(xs[xs.length-1])} ${yScale(minY)} L ${xScale(xs[0])} ${yScale(minY)} Z`;

  const maxIdx = ys.indexOf(rawMaxY);
  const dots = points.map((p, i) => {
    const isMax = i === maxIdx;
    return `<circle cx="${xScale(xs[i])}" cy="${yScale(p.y)}" r="${isMax ? 5 : 3.5}"
      fill="${isMax ? color : 'var(--panel2)'}" stroke="${color}" stroke-width="2"/>`;
  }).join('');

  const targetLine = target != null
    ? `<line x1="${padL}" y1="${yScale(target)}" x2="${W - padR}" y2="${yScale(target)}"
        stroke="#7cc4ff" stroke-width="1.5" stroke-dasharray="6 6"/>
       <text x="${W - padR}" y="${yScale(target) - 6}" text-anchor="end" fill="#7cc4ff" font-size="11">objetivo ${target}${unit}</text>`
    : '';

  const gradId = 'grad-' + color.replace('#','');

  return `
    <svg class="chart" viewBox="0 0 ${W} ${H}" preserveAspectRatio="xMidYMid meet" xmlns="http://www.w3.org/2000/svg" style="color:var(--text)">
      <defs>
        <linearGradient id="${gradId}" x1="0" x2="0" y1="0" y2="1">
          <stop offset="0%" stop-color="${color}" stop-opacity="0.25"/>
          <stop offset="100%" stop-color="${color}" stop-opacity="0"/>
        </linearGradient>
      </defs>
      ${grid}
      ${targetLine}
      <path d="${area}" fill="url(#${gradId})"/>
      <path d="${path}" fill="none" stroke="${color}" stroke-width="2.5" stroke-linejoin="round" stroke-linecap="round"/>
      ${dots}
    </svg>`;
}