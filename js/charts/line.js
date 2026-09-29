// =========================================================
// js/charts/line.js
// Gráfica de línea SVG (sin dependencias externas).
// Estilo: valores sobre los puntos, fechas abajo, sin grid ni eje Y.
// =========================================================
import { state } from '../core/state.js';

export function drawLineChart(points, opts = {}) {
  if (!points || points.length < 2) return '';

  const W = 400;
  const H = opts.height || 280;
  const padL = 20;
  const padR = 20;
  const padT = 36;
  const padB = 40;
  const color = opts.color || state.settings.accent;
  const target = opts.target;
  const valueFormat = opts.valueFormat || (v => String(Math.round(v)));
  const xFormat = opts.xFormat || (d => {
    const date = new Date(d);
    return `${date.getDate()}/${date.getMonth() + 1}`;
  });

  const xs = points.map(p => new Date(p.x).getTime());
  const ys = points.map(p => p.y);
  const minX = Math.min(...xs), maxX = Math.max(...xs);
  const rawMinY = Math.min(...ys, target != null ? target : Infinity);
  const rawMaxY = Math.max(...ys, target != null ? target : -Infinity);
  const spanY = Math.max(0.001, rawMaxY - rawMinY);
  const minY = rawMinY - spanY * 0.15;
  const maxY = rawMaxY + spanY * 0.15;

  const innerW = W - padL - padR;
  const innerH = H - padT - padB;

  const xScale = t => padL + ((t - minX) / Math.max(1, maxX - minX)) * innerW;
  const yScale = v => padT + (1 - (v - minY) / (maxY - minY)) * innerH;

  // ---------- Línea ----------
  const path = points.map((p, i) =>
    `${i === 0 ? 'M' : 'L'} ${xScale(xs[i]).toFixed(1)} ${yScale(p.y).toFixed(1)}`
  ).join(' ');

  // ---------- Puntos ----------
    const dots = points.map((p, i) =>
    `<circle cx="${xScale(xs[i]).toFixed(1)}" cy="${yScale(p.y).toFixed(1)}" r="6"
      fill="${color}" stroke="${color}" stroke-width="2"/>`
  ).join('');
  // ---------- Línea objetivo ----------
    let targetLine = '';
  if (target != null) {
    const yT = yScale(target);
    const labelText = `Objetivo ${valueFormat(target)}`;
    // Medir aproximado del texto para el fondo
    const labelW = labelText.length * 6.5;
    const labelX = W - padR - labelW - 6;
    const labelY = yT - 8;

    targetLine = `
      <line x1="${padL}" y1="${yT.toFixed(1)}" x2="${W - padR}" y2="${yT.toFixed(1)}"
        stroke="${color}" stroke-width="1.5" stroke-dasharray="6 6" stroke-opacity="0.5"/>
      <rect x="${labelX}" y="${labelY - 11}" width="${labelW}" height="16"
        rx="4" fill="var(--panel2)" opacity="0.9"/>
      <text x="${labelX + 4}" y="${labelY}" fill="${color}" font-size="12" font-weight="600">${labelText}</text>`;
  }

  // ---------- Valores sobre puntos (opción D) ----------
  const minDistPx = 40;
  const showValue = [];
  points.forEach((p, i) => {
    if (points.length === 1) { showValue.push(true); return; }
    if (i === 0 || i === points.length - 1) { showValue.push(true); return; }
    const prevShown = showValue.lastIndexOf(true);
    if (prevShown === -1) { showValue.push(true); return; }
    const dx = xScale(xs[i]) - xScale(xs[prevShown]);
    showValue.push(dx >= minDistPx);
  });

  const valueLabels = points.map((p, i) => {
    if (!showValue[i]) return '';
    const x = xScale(xs[i]);
    const y = yScale(p.y) - 12;
        return `<text x="${x.toFixed(1)}" y="${y.toFixed(1)}"
      text-anchor="middle" fill="currentColor" font-size="15" font-weight="700">${valueFormat(p.y)}</text>`;
  }).join('');

  // ---------- Fechas abajo ----------
  const nPoints = points.length;
  const xLabelCount = nPoints <= 7 ? nPoints : Math.min(7, nPoints);
  const step = (nPoints - 1) / Math.max(1, xLabelCount - 1);
  const xLabelIdx = new Set();
  for (let i = 0; i < xLabelCount; i++) {
    xLabelIdx.add(Math.round(i * step));
  }
  xLabelIdx.add(0);
  xLabelIdx.add(nPoints - 1);

  const xLabels = [...xLabelIdx].sort((a, b) => a - b).map(i => {
    const x = xScale(xs[i]);
    const y = H - 12;
        return `<text x="${x.toFixed(1)}" y="${y.toFixed(1)}"
      text-anchor="middle" fill="currentColor" fill-opacity="0.75" font-size="14">${xFormat(points[i].x)}</text>`;
  }).join('');

  return `
    <svg class="chart" viewBox="0 0 ${W} ${H}" preserveAspectRatio="xMidYMid meet"
         xmlns="http://www.w3.org/2000/svg" style="color:var(--text);width:100%;height:auto;display:block">
      ${targetLine}
           <path d="${path}" fill="none" stroke="${color}" stroke-width="3"
            stroke-linejoin="round" stroke-linecap="round"/>
      ${dots}
      ${valueLabels}
      ${xLabels}
    </svg>`;
}
