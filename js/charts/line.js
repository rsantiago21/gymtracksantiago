// =========================================================
// js/charts/line.js
// Gráfica de línea SVG. Soporta una o varias series.
//
// Con muchos puntos la gráfica se mantiene legible:
// - los puntos se achican y, si están muy juntos, solo se dibujan
//   los clave (primero, último, mínimo y máximo);
// - los números solo aparecen en esos puntos clave y se colocan
//   arriba o abajo según dónde no choquen con la línea ni entre sí;
// - al tocar o arrastrar el dedo sobre la gráfica se ve el valor y la
//   fecha del punto más cercano.
// =========================================================
import { state } from '../core/state.js';

const FONT_VALUE = 13;   // tamaño de los números sobre la línea
const FONT_AXIS = 13;    // tamaño de las fechas de abajo

// Ancho aproximado de un texto en unidades del viewBox
function textWidth(str, size) {
  return String(str).length * size * 0.6;
}

function escapeAttr(s) {
  return String(s)
    .replace(/&/g, '&amp;').replace(/"/g, '&quot;')
    .replace(/</g, '&lt;').replace(/>/g, '&gt;');
}

function defaultTipDate(t) {
  return new Date(t).toLocaleDateString('es-CR', { day: 'numeric', month: 'short', year: 'numeric' });
}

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

  // Filtrar series vacías y ordenar por fecha
  const validSeries = series
    .filter(s => s.points && s.points.length > 0)
    .map(s => ({
      ...s,
      points: [...s.points]
        .map(p => ({ ...p, t: new Date(p.x).getTime() }))
        .filter(p => Number.isFinite(p.t) && Number.isFinite(p.y))
        .sort((a, b) => a.t - b.t)
    }))
    .filter(s => s.points.length > 0);
  if (!validSeries.length) return '';
  const totalPoints = validSeries.reduce((a, s) => a + s.points.length, 0);
  if (totalPoints < 2) return '';

  const W = 400;
  const H = opts.height || 280;
  const isSingle = validSeries.length === 1;
  const padL = 22;
  const padR = 22;
  const padT = isSingle ? 30 : 36;
  const padB = 40;
  const target = opts.target;
  const valueFormat = opts.valueFormat || (v => String(Math.round(v)));
  const xFormat = opts.xFormat || (d => {
    const date = new Date(d);
    return `${date.getDate()}/${date.getMonth() + 1}`;
  });
  const tipDate = opts.tipDateFormat || defaultTipDate;

  // Todas las x e y
  const allXs = validSeries.flatMap(s => s.points.map(p => p.t));
  const allYs = validSeries.flatMap(s => s.points.map(p => p.y));
  const minX = Math.min(...allXs), maxX = Math.max(...allXs);
  const rawMinY = Math.min(...allYs, target != null ? target : Infinity);
  const rawMaxY = Math.max(...allYs, target != null ? target : -Infinity);
  const spanY = Math.max(0.001, rawMaxY - rawMinY);
  // Espacio arriba y abajo para que quepan los números
  const minY = rawMinY - spanY * 0.2;
  const maxY = rawMaxY + spanY * 0.2;

  const innerW = W - padL - padR;
  const innerH = H - padT - padB;
  const plotBottom = padT + innerH;

  const xScale = t => maxX === minX
    ? padL + innerW / 2
    : padL + ((t - minX) / (maxX - minX)) * innerW;
  const yScale = v => padT + (1 - (v - minY) / (maxY - minY)) * innerH;

  // Puntos ya en coordenadas del dibujo
  validSeries.forEach(s => {
    s.px = s.points.map(p => ({ x: xScale(p.t), y: yScale(p.y), v: p.y, t: p.t }));
  });

  // Separación media entre puntos
  const maxLen = Math.max(...validSeries.map(s => s.points.length));
  const spacing = innerW / Math.max(1, maxLen - 1);
  const strokeW = spacing < 8 ? 2 : 2.5;
  // Pocos puntos: todos con punto. Muchos: solo los clave.
  const dotR = spacing >= 30 ? 4 : spacing >= 14 ? 3 : 0;

  // Índices clave de una serie: primero, último, máximo y mínimo
  function keyIndexes(px) {
    const n = px.length;
    let iMin = 0, iMax = 0;
    px.forEach((p, i) => {
      if (p.v < px[iMin].v) iMin = i;
      if (p.v > px[iMax].v) iMax = i;
    });
    return { list: [...new Set([n - 1, 0, iMax, iMin])], iMin, iMax };
  }

  // Altura de la línea (de cualquier serie) en una x dada
  function lineYsAt(x) {
    const ys = [];
    validSeries.forEach(s => {
      const px = s.px;
      for (let i = 1; i < px.length; i++) {
        const a = px[i - 1], b = px[i];
        if (x >= a.x && x <= b.x) {
          const f = b.x === a.x ? 0 : (x - a.x) / (b.x - a.x);
          ys.push(a.y + (b.y - a.y) * f);
        }
      }
    });
    return ys;
  }

  // ¿La caja choca con la línea o con otra caja?
  function boxHitsLine(box) {
    const steps = 10;
    for (let k = 0; k <= steps; k++) {
      const x = box.x0 + (box.x1 - box.x0) * (k / steps);
      for (const y of lineYsAt(x)) {
        if (y >= box.y0 - 2 && y <= box.y1 + 2) return true;
      }
    }
    return false;
  }
  function boxesOverlap(a, b) {
    return a.x0 < b.x1 + 3 && b.x0 < a.x1 + 3 && a.y0 < b.y1 + 2 && b.y0 < a.y1 + 2;
  }

  // Construir paths y puntos por serie
  let pathsHtml = '';
  let dotsHtml = '';
  validSeries.forEach(s => {
    const path = s.px.map((p, i) =>
      `${i === 0 ? 'M' : 'L'} ${p.x.toFixed(1)} ${p.y.toFixed(1)}`
    ).join(' ');
    pathsHtml += `<path d="${path}" fill="none" stroke="${s.color}" stroke-width="${strokeW}"
      stroke-linejoin="round" stroke-linecap="round"/>`;

    if (dotR > 0) {
      s.px.forEach(p => {
        dotsHtml += `<circle cx="${p.x.toFixed(1)}" cy="${p.y.toFixed(1)}" r="${dotR}" fill="${s.color}"/>`;
      });
    } else {
      keyIndexes(s.px).list.forEach(i => {
        const p = s.px[i];
        dotsHtml += `<circle cx="${p.x.toFixed(1)}" cy="${p.y.toFixed(1)}" r="3.5"
          fill="${s.color}" stroke-width="1.5" style="stroke:var(--panel2)"/>`;
      });
    }
  });

  // Cajas de texto ya colocadas (para evitar choques)
  const placed = [];

  // Línea objetivo
  let targetLine = '';
  if (target != null) {
    const yT = yScale(target);
    const labelText = `Objetivo ${valueFormat(target)}`;
    const labelW = textWidth(labelText, 12) + 8;
    const labelX = W - padR - labelW;
    // Arriba de la línea si cabe; si no, abajo
    let labelTop = yT - 20;
    if (labelTop < 2) labelTop = yT + 4;
    placed.push({ x0: labelX, x1: labelX + labelW, y0: labelTop, y1: labelTop + 16 });

    targetLine = `
      <line x1="${padL}" y1="${yT.toFixed(1)}" x2="${W - padR}" y2="${yT.toFixed(1)}"
        stroke="currentColor" stroke-width="1.2" stroke-dasharray="5 5" stroke-opacity="0.35"/>
      <rect x="${labelX.toFixed(1)}" y="${labelTop.toFixed(1)}" width="${labelW.toFixed(1)}" height="16"
        rx="4" opacity="0.9" style="fill:var(--panel2)"/>
      <text x="${(labelX + 4).toFixed(1)}" y="${(labelTop + 12).toFixed(1)}" fill="currentColor"
        fill-opacity="0.8" font-size="12" font-weight="600">${labelText}</text>`;
  }

  // Etiquetas de valores (solo si hay una serie)
  let valueLabels = '';
  if (isSingle) {
    const px = validSeries[0].px;
    const keys = keyIndexes(px);
    const lastIdx = px.length - 1;
    // Con pocos puntos se intenta mostrar todos; con muchos, solo los clave.
    const candidates = px.length <= 8
      ? [...keys.list, ...px.map((_, i) => i).filter(i => !keys.list.includes(i))]
      : keys.list;

    candidates.forEach(i => {
      const p = px[i];
      const text = valueFormat(p.v);
      const w = textWidth(text, FONT_VALUE);
      const h = FONT_VALUE;
      // Que no se salga por los bordes
      let x0 = p.x - w / 2;
      if (x0 < 2) x0 = 2;
      if (x0 + w > W - 2) x0 = W - 2 - w;
      const gap = 7;
      const above = { x0, x1: x0 + w, y0: p.y - gap - h, y1: p.y - gap };
      const below = { x0, x1: x0 + w, y0: p.y + gap, y1: p.y + gap + h };

      // El mínimo prefiere ir abajo; el resto, arriba
      const order = (i === keys.iMin && i !== lastIdx) ? [below, above] : [above, below];
      const inBounds = b => b.y0 >= 0 && b.y1 <= plotBottom + 6;
      const free = b => inBounds(b) && !placed.some(o => boxesOverlap(o, b));

      let box = order.find(b => free(b) && !boxHitsLine(b));
      // El último siempre se muestra aunque roce la línea
      if (!box && i === lastIdx) box = order.find(free);
      if (!box) return;
      placed.push(box);

      const isLast = i === lastIdx;
      valueLabels += `<text x="${((box.x0 + box.x1) / 2).toFixed(1)}" y="${(box.y1 - 2).toFixed(1)}"
        text-anchor="middle" fill="currentColor" fill-opacity="${isLast ? 1 : 0.8}"
        font-size="${FONT_VALUE}" font-weight="${isLast ? 700 : 600}"
        paint-order="stroke" stroke-width="3" stroke-linejoin="round" style="stroke:var(--panel2)">${text}</text>`;
    });
  }

  // Fechas abajo: repartidas en el tiempo, sin encimarse
  const allXSorted = [...new Set(allXs)].sort((a, b) => a - b);
  const maxLabels = 5;
  const wanted = [];
  if (allXSorted.length <= maxLabels) {
    wanted.push(...allXSorted);
  } else {
    for (let k = 0; k < maxLabels; k++) {
      const tt = minX + (maxX - minX) * (k / (maxLabels - 1));
      let best = allXSorted[0];
      allXSorted.forEach(t => { if (Math.abs(t - tt) < Math.abs(best - tt)) best = t; });
      if (!wanted.includes(best)) wanted.push(best);
    }
  }
  const xLabelItems = [];
  wanted.forEach((t, idx) => {
    const label = xFormat(new Date(t).toISOString());
    const w = textWidth(label, FONT_AXIS);
    const cx = Math.max(w / 2 + 2, Math.min(W - w / 2 - 2, xScale(t)));
    const item = { cx, w, label };
    const prev = xLabelItems[xLabelItems.length - 1];
    if (prev && cx - w / 2 < prev.cx + prev.w / 2 + 8) {
      // Se enciman: la última fecha gana, salvo que choque con la primera
      if (idx !== wanted.length - 1 || xLabelItems.length < 2) return;
      xLabelItems.pop();
    }
    xLabelItems.push(item);
  });
  const xLabels = xLabelItems.map(it => `<text x="${it.cx.toFixed(1)}" y="${(H - 12).toFixed(1)}"
      text-anchor="middle" fill="currentColor" fill-opacity="0.6" font-size="${FONT_AXIS}">${it.label}</text>`).join('');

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

  // Datos para tocar y ver el valor de un punto
  const tipData = validSeries.flatMap(s => s.px.map(p => [
    +p.x.toFixed(1), +p.y.toFixed(1), valueFormat(p.v), tipDate(p.t), s.color
  ]));

  ensureTouchHandler();

  return `
    <svg class="chart chart-touch" viewBox="0 0 ${W} ${H}" preserveAspectRatio="xMidYMid meet"
         xmlns="http://www.w3.org/2000/svg"
         data-tip="${escapeAttr(JSON.stringify({ w: W, top: padT, bottom: plotBottom, p: tipData }))}"
         style="color:var(--text);width:100%;height:auto;display:block;touch-action:pan-y;-webkit-user-select:none;user-select:none;-webkit-touch-callout:none">
      ${legend}
      ${targetLine}
      ${pathsHtml}
      ${dotsHtml}
      <g class="chart-static-labels">${valueLabels}</g>
      ${xLabels}
      <g class="chart-tip" style="display:none;pointer-events:none"></g>
    </svg>`;
}

// ---------------------------------------------------------
// Tocar / arrastrar sobre la gráfica: muestra el punto más cercano.
// Un solo listener para todas las gráficas de la app.
// ---------------------------------------------------------
let touchReady = false;
let activeSvg = null;

function ensureTouchHandler() {
  if (touchReady || typeof document === 'undefined') return;
  touchReady = true;

  document.addEventListener('pointerdown', (e) => {
    const svg = e.target?.closest?.('svg.chart-touch');
    if (activeSvg && activeSvg !== svg) hideTip(activeSvg);
    activeSvg = svg || null;
    if (svg) showTipAt(svg, e.clientX, e.clientY);
  }, { passive: true });

  document.addEventListener('pointermove', (e) => {
    if (!activeSvg || !activeSvg.isConnected) return;
    // Con mouse, solo mientras el botón esté presionado o encima de la gráfica
    const svg = e.target?.closest?.('svg.chart-touch');
    if (e.pointerType === 'mouse' && svg !== activeSvg && !e.buttons) return;
    showTipAt(activeSvg, e.clientX, e.clientY);
  }, { passive: true });
}

function readTipData(svg) {
  if (svg._tipData) return svg._tipData;
  try { svg._tipData = JSON.parse(svg.getAttribute('data-tip') || 'null'); }
  catch { svg._tipData = null; }
  return svg._tipData;
}

function hideTip(svg) {
  const g = svg.querySelector('.chart-tip');
  if (g) g.style.display = 'none';
  const labels = svg.querySelector('.chart-static-labels');
  if (labels) labels.style.opacity = '';
}

function showTipAt(svg, clientX, clientY) {
  const data = readTipData(svg);
  const g = svg.querySelector('.chart-tip');
  if (!data || !g || !data.p?.length) return;
  const ctm = svg.getScreenCTM?.();
  if (!ctm) return;
  const pt = svg.createSVGPoint();
  pt.x = clientX; pt.y = clientY;
  const loc = pt.matrixTransform(ctm.inverse());

  // Punto más cercano en horizontal (la altura solo desempata)
  let best = null, bestD = Infinity;
  data.p.forEach(p => {
    const d = Math.abs(p[0] - loc.x) * 3 + Math.abs(p[1] - loc.y) * 0.2;
    if (d < bestD) { bestD = d; best = p; }
  });
  if (!best) return;
  const [x, y, val, date, color] = best;

  const valW = String(val).length * 14 * 0.6;
  const dateW = String(date).length * 11 * 0.58;
  const boxW = Math.max(valW, dateW) + 16;
  const boxH = 38;
  const bx = Math.max(2, Math.min(data.w - boxW - 2, x - boxW / 2));
  // Arriba del punto si cabe; si no, abajo
  let by = y - boxH - 10;
  if (by < 2) by = y + 10;

  const esc = s => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;');
  g.innerHTML = `
    <line x1="${x}" y1="${data.top}" x2="${x}" y2="${data.bottom}"
      stroke="currentColor" stroke-opacity="0.25" stroke-width="1"/>
    <circle cx="${x}" cy="${y}" r="5" fill="${color}" stroke-width="2" style="stroke:var(--panel2)"/>
    <rect x="${bx.toFixed(1)}" y="${by.toFixed(1)}" width="${boxW.toFixed(1)}" height="${boxH}" rx="7"
      stroke-width="1" style="fill:var(--panel);stroke:var(--line)"/>
    <text x="${(bx + boxW / 2).toFixed(1)}" y="${(by + 17).toFixed(1)}" text-anchor="middle"
      fill="currentColor" font-size="14" font-weight="700">${esc(val)}</text>
    <text x="${(bx + boxW / 2).toFixed(1)}" y="${(by + 31).toFixed(1)}" text-anchor="middle"
      fill="currentColor" fill-opacity="0.65" font-size="11">${esc(date)}</text>`;
  g.style.display = '';
  // Atenuar los números fijos para que no compitan con el globo
  const labels = svg.querySelector('.chart-static-labels');
  if (labels) labels.style.opacity = '0.25';
}
