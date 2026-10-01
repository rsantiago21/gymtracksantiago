// =========================================================
// js/charts/line.js
// Gráfica de línea SVG. Soporta una o varias series.
// =========================================================
import { state } from '../core/state.js';

export function drawLineChart(input, opts = {}) {
  // Detectar si es multi-series o serie única
  const isMulti = Array.isArray(input) && input.length > 0 && input[0]?.points;
  const series = isMulti
    ? input.map(s => ({
        points: s.points || [],
        color: s.color || state.settings.accent,
        label: s.label || ''
      }))
    : [{ points: input || [], color: opts.color || state.settings.accent, label: '' }];

  // Filtrar series vacías
  const validSeries = series.filter(s => s.points && s.points.length > 0);
  if (!validSeries.length) return '';
  const totalPoints = validSeries.reduce((a, s) => a + s.points.length, 0);
  if (totalPoints < 2) return '';

  const W = 400;
  const H = opts.height || 280;
  const padL = 20;
  const padR = 20;
  const padT = 36;
  const padB = 40;
  const target = opts.target;
  const valueFormat = opts.valueFormat || (v => String(Math.round(v)));
  const xFormat = opts.xFormat || (d => {
    const date = new Date(d);
    return `${date.getDate()}/${date.getMonth() + 1}`;
  });

  // Todas las x e y
  const allXs = validSeries.flatMap(s => s.points.map(p => new Date(p.x).getTime()));
  const allYs = validSeries.flatMap(s => s.points.map(p => p.y));
  const minX = Math.min(...allXs), maxX = Math.max(...allXs);
  const rawMinY = Math.min(...allYs, target != null ? target : Infinity);
  const rawMaxY = Math.max(...allYs, target != null ? target : -Infinity);
  const spanY = Math.max(0.001, rawMaxY - rawMinY);
  const minY = rawMinY - spanY * 0.15;
  const maxY = rawMaxY + spanY * 0.15;

  const innerW = W - padL - padR;
  const innerH = H - padT - padB;

  const xScale = t => padL + ((t - minX) / Math.max(1, maxX - minX)) * innerW;
  const yScale = v => padT + (1 - (v - minY) / (maxY - minY)) * innerH;

  // Construir paths y dots por serie
  let pathsHtml = '';
  let dotsHtml = '';
  validSeries.forEach((s, sIdx) => {
    const xs = s.points.map(p => new Date(p.x).getTime());
    const path = s.points.map((p, i) =>
      `${i === 0 ? 'M' : 'L'} ${xScale(xs[i]).toFixed(1)} ${yScale(p.y).toFixed(1)}`
    ).join(' ');
    pathsHtml += `<path d="${path}" fill="none" stroke="${s.color}" stroke-width="3"
      stroke-linejoin="round" stroke-linecap="round"/>`;

    s.points.forEach((p, i) => {
      dotsHtml += `<circle cx="${xScale(xs[i]).toFixed(1)}" cy="${yScale(p.y).toFixed(1)}" r="5"
        fill="${s.color}" stroke="${s.color}" stroke-width="2"/>`;
    });
  });

  // Línea objetivo
  let targetLine = '';
  if (target != null) {
    const yT = yScale(target);
    const labelText = `Objetivo ${valueFormat(target)}`;
    const labelW = labelText.length * 6.5;
    const labelX = W - padR - labelW - 6;
    const labelY = yT - 8;

    targetLine = `
      <line x1="${padL}" y1="${yT.toFixed(1)}" x2="${W - padR}" y2="${yT.toFixed(1)}"
        stroke="currentColor" stroke-width="1.5" stroke-dasharray="6 6" stroke-opacity="0.4"/>
      <rect x="${labelX}" y="${labelY - 11}" width="${labelW}" height="16"
        rx="4" fill="var(--panel2)" opacity="0.9"/>
      <text x="${labelX + 4}" y="${labelY}" fill="currentColor" font-size="12" font-weight="600">${labelText}</text>`;
  }

  // Etiquetas de valores (solo si hay una serie)
  let valueLabels = '';
  if (validSeries.length === 1) {
    const pts = validSeries[0].points;
    const xs = pts.map(p => new Date(p.x).getTime());
    const minDistPx = 40;
    const showValue = [];
    pts.forEach((p, i) => {
      if (pts.length === 1) { showValue.push(true); return; }
      if (i === 0 || i === pts.length - 1) { showValue.push(true); return; }
      const prevShown = showValue.lastIndexOf(true);
      if (prevShown === -1) { showValue.push(true); return; }
      const dx = xScale(xs[i]) - xScale(xs[prevShown]);
      showValue.push(dx >= minDistPx);
    });
    const color = validSeries[0].color;
    valueLabels = pts.map((p, i) => {
      if (!showValue[i]) return '';
      const x = xScale(xs[i]);
      const y = yScale(p.y) - 12;
      return `<text x="${x.toFixed(1)}" y="${y.toFixed(1)}"
        text-anchor="middle" fill="currentColor" font-size="14" font-weight="700">${valueFormat(p.y)}</text>`;
    }).join('');
  }

  // Fechas abajo (basadas en la primera serie, o todas las x únicas)
  const allXSorted = [...new Set(allXs)].sort((a,b) => a - b);
  const nPoints = allXSorted.length;
  const xLabelCount = nPoints <= 7 ? nPoints : 7;
  const step = (nPoints - 1) / Math.max(1, xLabelCount - 1);
  const xLabelIdx = new Set();
  for (let i = 0; i < xLabelCount; i++) {
    xLabelIdx.add(Math.round(i * step));
  }
  xLabelIdx.add(0);
  xLabelIdx.add(nPoints - 1);

  const xLabels = [...xLabelIdx].sort((a, b) => a - b).map(i => {
    const t = allXSorted[i];
    const x = xScale(t);
    const y = H - 12;
    const label = xFormat(new Date(t).toISOString());
    return `<text x="${x.toFixed(1)}" y="${y.toFixed(1)}"
      text-anchor="middle" fill="currentColor" fill-opacity="0.75" font-size="14">${label}</text>`;
  }).join('');

  // Leyenda (solo si hay más de una serie)
  let legend = '';
  if (validSeries.length > 1) {
    legend = validSeries.map((s, i) => {
      const x = padL + i * 110;
      return `
        <g transform="translate(${x}, 14)">
          <circle cx="6" cy="0" r="5" fill="${s.color}"/>
          <text x="18" y="4" fill="currentColor" font-size="12" font-weight="600">${s.label || `Serie ${i+1}`}</text>
        </g>`;
    }).join('');
  }

  return `
    <svg class="chart" viewBox="0 0 ${W} ${H}" preserveAspectRatio="xMidYMid meet"
         xmlns="http://www.w3.org/2000/svg" style="color:var(--text);width:100%;height:auto;display:block">
      ${legend}
      ${targetLine}
      ${pathsHtml}
      ${dotsHtml}
      ${valueLabels}
      ${xLabels}
    </svg>`;
}
