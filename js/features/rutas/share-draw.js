// =========================================================
// js/features/rutas/share-draw.js
// Dibuja lo que se comparte de una ruta (Santiago, 30 dic):
//  - Sticker: PNG con fondo transparente, la línea y tres números, para
//    ponerlo sobre una foto propia (como el de Strava).
//  - Imagen: 1080×1920 con el satélite, para una historia de Instagram.
//  - Video: los cuadros del recorrido, plano o con la vista de dron de
//    share-3d.js (el archivo lo arma share-video.js).
// No usa otro mapa de MapLibre (memoria del iPhone).
// En el sticker y la imagen la línea va con los mismos colores por pendiente
// que el mapa. En el video va de un solo color, el de la app (look.color), y él
// marca qué datos salen (look.data, ver share-data.js).
// =========================================================
import { IS_NATIVE } from '../../core/native.js';
import { distM, sportOf, fmtKm, fmtM, fmtDuration, fmtPaceOrSpeed, usesPace } from './geo.js';
import { hasElevation, slopeRuns, SLOPE_CLASSES, SAT_URL, SAT_URL_APP } from './map.js';
import { thinProfile, fmtDate } from './route-stats.js';
import { cellsAt, rowsOf } from './share-data.js';

export const W = 1080, H = 1920;
const FONT = '-apple-system, system-ui, Inter, "Segoe UI", Roboto, sans-serif';
const PLAIN = '#ff9f4a';          // rutas sin alturas: un solo color, igual que en el mapa
const DARK = '#0b0d10';
const PAD = 76;

// ---------- La ruta lista para dibujar ----------
// x, y en Web Mercator con el mundo de 0 a 1; d = metros desde el inicio.
const mercX = lon => (lon + 180) / 360;
const mercY = lat => { const s = Math.sin(lat * Math.PI / 180); return .5 - Math.log((1 + s) / (1 - s)) / (4 * Math.PI); };

export function sceneOf(route, info) {
  const colored = hasElevation(route.segments);
  const runs = colored ? slopeRuns(route.segments).map(r => ({ color: SLOPE_CLASSES[r.c].color, pts: r.pts }))
    : route.segments.filter(s => s.length > 1).map(pts => ({ color: PLAIN, pts }));
  // path: { x, y, d, t, ele, c: color del tramo que LLEGA a este punto, gap: empieza otro tramo }
  const path = [];
  let last = null, d = 0, moving = 0, up = 0, ref = null;
  for (const run of runs) run.pts.forEach((p, i) => {
    if (i === 0 && p === last) return;          // el tramo de color sigue donde terminó el anterior
    const gap = i === 0;
    if (!gap) {
      const m = distM(last, p), dt = (p[3] - last[3]) / 1000;
      d += m;
      // La misma regla de "en movimiento" que routeStats (geo.js).
      if (p[3] != null && last[3] != null && dt > 0 && dt <= 120 && m / dt > .3) moving += dt;
    }
    if (p[2] != null) { if (ref == null) ref = p[2]; else if (p[2] - ref >= 3) { up += p[2] - ref; ref = p[2]; } else if (ref - p[2] >= 3) ref = p[2]; }
    path.push({ x: mercX(p[1]), y: mercY(p[0]), d, t: moving, up, ele: p[2], c: run.color, gap });
    last = p;
  });
  let x0 = Infinity, x1 = -Infinity, y0 = Infinity, y1 = -Infinity;
  for (const p of path) { x0 = Math.min(x0, p.x); x1 = Math.max(x1, p.x); y0 = Math.min(y0, p.y); y1 = Math.max(y1, p.y); }
  // Menos puntos: en 1080 px no se nota, y el video dibuja la línea en cada cuadro.
  const eps = Math.max(x1 - x0, y1 - y0) / 1100;
  const thin = [];
  path.forEach((p, i) => {
    const q = path[i + 1], k = thin.at(-1);
    if (!k || !q || p.gap || q.gap || q.c !== p.c || Math.hypot(p.x - k.x, p.y - k.y) >= eps) thin.push(p);
  });
  let top = null;                                        // lo más alto hasta cada punto
  for (const p of thin) { if (p.ele != null && (top == null || p.ele > top)) top = p.ele; p.top = top; }
  const lat = route.segments.flat()[0]?.[0] || 0;
  const { st, time, avg, prof } = info;
  const val = {
    dist: ['Distancia', fmtKm(st.distance)],
    up: info.hasEle ? ['Subida', fmtM(st.gain)] : null,
    time: time?.moving > 0 ? ['Tiempo', fmtDuration(time.moving)] : null,
    pace: avg ? [usesPace(route.sport) ? 'Ritmo' : 'Velocidad', fmtPaceOrSpeed(st.distance, time.moving, route.sport)] : null,
    top: info.hasEle && st.maxEle != null ? ['Altura máx.', fmtM(st.maxEle)] : null,
  };
  const name = route.name || 'Ruta';
  return {
    path: thin, box: { x0, x1, y0, y1 }, total: d || 1, prof, val, st,
    movingTotal: time?.moving || 0,
    worldM: 40075016.7 * Math.cos(lat * Math.PI / 180),   // metros del ancho del mundo a esta latitud
    title: titleOf(name),
    sport: sportOf(route.sport).label, sportKey: route.sport,
    // La fecha de la ruta de prueba no es de verdad: no se pone.
    date: time?.start && !route.demo ? fmtDate(time.start) : '',
  };
}

// ---------- Vista: dónde cae cada punto del mundo en el lienzo ----------
function viewFor(scene, { x, y, w, h, minMpp = 0 }) {
  const b = scene.box;
  let k = Math.min(w / Math.max(b.x1 - b.x0, 1e-9), h / Math.max(b.y1 - b.y0, 1e-9));
  if (minMpp) k = Math.min(k, scene.worldM / minMpp);
  return { k, cx: (b.x0 + b.x1) / 2, cy: (b.y0 + b.y1) / 2, ox: x + w / 2, oy: y + h / 2 };
}
const px = (v, p) => (p.x - v.cx) * v.k + v.ox;
const py = (v, p) => (p.y - v.cy) * v.k + v.oy;

// Un punto intermedio a `d` metros del inicio.
function at(scene, d) {
  const { path } = scene;
  let lo = 0, hi = path.length - 1;
  while (hi - lo > 1) { const m = (lo + hi) >> 1; if (path[m].d <= d) lo = m; else hi = m; }
  const a = path[lo], b = path[hi];
  const f = b.d > a.d ? Math.max(0, Math.min(1, (d - a.d) / (b.d - a.d))) : 0;
  const mix = k => a[k] + (b[k] - a[k]) * f;
  return { x: mix('x'), y: mix('y'), up: mix('up'), t: mix('t'), d, c: b.c, i: lo };
}

// Traza la línea hasta `end` (o toda). Devuelve los trazos por color.
function strokes(scene, v, end) {
  const out = [];
  let cur = null, prev = null;
  const n = end ? end.i + 1 : scene.path.length;
  const push = p => {
    if (p.gap || !prev) { cur = null; prev = p; return; }
    if (!cur || cur.c !== p.c) { cur = { c: p.c, pts: [prev] }; out.push(cur); }
    cur.pts.push(p);
    prev = p;
  };
  for (let i = 0; i < n; i++) push(scene.path[i]);
  if (end) push({ ...end, gap: false });
  return out;
}
function drawLine(ctx, scene, v, { width, casing = 8, casingColor = 'rgba(11,13,16,.82)', end = null, color = null, glow = 0 }) {
  const parts = strokes(scene, v, end);
  ctx.save();
  ctx.lineJoin = ctx.lineCap = 'round';
  const trace = s => s.pts.forEach((p, i) => i ? ctx.lineTo(px(v, p), py(v, p)) : ctx.moveTo(px(v, p), py(v, p)));
  if (casing) {
    ctx.save();
    if (glow) { ctx.shadowColor = 'rgba(0,0,0,.45)'; ctx.shadowBlur = glow; }
    ctx.strokeStyle = casingColor;
    ctx.lineWidth = width + casing * 2;
    ctx.beginPath(); parts.forEach(trace); ctx.stroke();
    ctx.restore();
  }
  ctx.lineWidth = width;
  if (color) { ctx.strokeStyle = color; ctx.beginPath(); parts.forEach(trace); ctx.stroke(); }
  // Dos pasadas: redonda para que no queden huecos en las curvas y recta para
  // que cada color termine parejo.
  else for (const cap of ['round', 'butt']) { ctx.lineCap = cap; for (const s of parts) { ctx.strokeStyle = s.c; ctx.beginPath(); trace(s); ctx.stroke(); } }
  ctx.restore();
}
function dot(ctx, x, y, r, fill, ring = '#fff', rw = 5) {
  ctx.beginPath(); ctx.arc(x, y, r, 0, 7); ctx.fillStyle = fill; ctx.fill();
  ctx.lineWidth = rw; ctx.strokeStyle = ring; ctx.stroke();
}

// ---------- Texto ----------
// Blanco con borde y sombra oscuros: se lee sobre fotos claras y oscuras.
function text(ctx, str, x, y, { size, weight = 800, align = 'left', color = '#fff', halo = 0, max = 0, alpha = 1 } = {}) {
  ctx.save();
  ctx.textAlign = align;
  ctx.textBaseline = 'alphabetic';
  ctx.globalAlpha = alpha;
  let s = size;
  ctx.font = `${weight} ${s}px ${FONT}`;
  if (max) { const w = ctx.measureText(str).width; if (w > max) { s = Math.floor(s * max / w); ctx.font = `${weight} ${s}px ${FONT}`; } }
  if (halo) {
    ctx.lineJoin = 'round';
    ctx.shadowColor = 'rgba(0,0,0,.55)';
    ctx.shadowBlur = s * .22 * halo;
    ctx.strokeStyle = 'rgba(11,13,16,.62)';
    ctx.lineWidth = Math.max(3, s * .1) * halo;
    ctx.strokeText(str, x, y);
    ctx.shadowBlur = 0;
  }
  ctx.fillStyle = color;
  ctx.fillText(str, x, y);
  ctx.restore();
}
// Nombre en una o dos líneas: se achica un poco para que quepa entero y, si ni
// así cabe, termina en puntos.
function titleOf(name) {
  const c = newCanvas(1, 1), ctx = c.getContext('2d');
  let best;
  for (const size of [68, 60, 52]) {
    best = { size, lines: wrap(ctx, name, size, W - PAD * 2) };
    if (!best.lines.at(-1).endsWith('…')) break;
  }
  return best;
}
function wrap(ctx, str, size, max, lines = 2) {
  ctx.save();
  ctx.font = `800 ${size}px ${FONT}`;
  const fits = s => ctx.measureText(s).width <= max;
  const cut = s => { while (s && !fits(s + '…')) s = s.slice(0, -1).trimEnd(); return s + '…'; };
  const out = [];
  let words = String(str).trim().split(/\s+/);
  while (words.length && out.length < lines) {
    let n = words.length;
    while (n > 1 && !fits(words.slice(0, n).join(' '))) n--;
    let line = words.slice(0, n).join(' ');
    words = words.slice(n);
    if (out.length === lines - 1 && words.length) line = cut([line, ...words].join(' '));
    else if (!fits(line)) line = cut(line);
    out.push(line);
  }
  ctx.restore();
  return out;
}

// El logo de GymTrack, la mancuerna con picos que eligió Santiago (30 dic), sin
// fondo, y el nombre. Es el único lugar donde se dibuja: si cambia, se cambia acá.
const LOGO = {
  x: 106, y: 312, w: 812, h: 420,                        // lo que ocupa el dibujo en su cuadro de 1024
  discs: [[106, 412, 64, 200, 28], [194, 318, 88, 388, 34], [854, 412, 64, 200, 28], [742, 318, 88, 388, 34]],
  peaks: 'M322 486 L430 320 Q452 288 474 320 L540 420 L580 362 Q600 334 620 362 L702 486 Z',
  water: 'M322 538 L430 704 Q452 736 474 704 L540 604 L580 662 Q600 690 620 662 L702 538 Z',
};
function brand(ctx, cx, y, h, halo = 0) {
  ctx.save();
  ctx.font = `800 ${h}px ${FONT}`;
  const lw = h * 1.95, k = lw / LOGO.w, gap = h * .4, tw = ctx.measureText('GymTrack').width;
  const x = cx - (lw + gap + tw) / 2;
  const discs = new Path2D(), peaks = new Path2D(LOGO.peaks), water = new Path2D(LOGO.water);
  for (const [a, b, w, hh, r] of LOGO.discs) {
    discs.moveTo(a + r, b); discs.arcTo(a + w, b, a + w, b + hh, r); discs.arcTo(a + w, b + hh, a, b + hh, r); discs.arcTo(a, b + hh, a, b, r); discs.arcTo(a, b, a + w, b, r); discs.closePath();
  }
  ctx.save();
  ctx.translate(x, y - h * .36 - LOGO.h * k / 2); ctx.scale(k, k); ctx.translate(-LOGO.x, -LOGO.y);
  ctx.lineJoin = 'round';
  if (halo) {
    ctx.strokeStyle = 'rgba(11,13,16,.62)'; ctx.shadowColor = 'rgba(0,0,0,.55)'; ctx.shadowBlur = 8; ctx.lineWidth = 4.5 / k;
    ctx.stroke(discs); ctx.stroke(peaks); ctx.stroke(water); ctx.shadowBlur = 0;
  }
  const paint = (path, y0, c0, y1, c1, line) => {
    const g = ctx.createLinearGradient(0, y0, 0, y1);
    g.addColorStop(0, c0); g.addColorStop(1, c1);
    ctx.fillStyle = ctx.strokeStyle = g;
    ctx.fill(path);
    if (line) { ctx.lineWidth = line; ctx.stroke(path); }
  };
  paint(discs, 318, '#ffffff', 706, '#c9d4ff');
  paint(peaks, 300, '#ffd766', 490, '#ff5f7a', 16);
  paint(water, 530, '#5b8cff', 728, '#3a4fd6', 16);
  ctx.restore();
  text(ctx, 'GymTrack', x + lw + gap, y, { size: h, halo });
  ctx.restore();
}

const newCanvas = (w, h) => { const c = document.createElement('canvas'); c.width = Math.round(w); c.height = Math.round(h); return c; };
export const freeCanvas = c => { if (c) { c.width = c.height = 0; } };   // el iPhone tarda en soltar la memoria si no
export const toBlob = (c, type = 'image/png') => new Promise((res, rej) => c.toBlob(b => b ? res(b) : rej(new Error('sin imagen')), type, .92));

// ---------- Sticker transparente ----------
export function drawSticker(scene) {
  const M = 48;                                        // aire para la sombra
  const b = scene.box, ratio = (b.y1 - b.y0) / Math.max(b.x1 - b.x0, 1e-9);
  const lineW = W - M * 2 - 40;
  const lineH = Math.round(Math.max(150, Math.min(760, lineW * ratio)));
  const c = newCanvas(W, M + 20 + lineH + 70 + 190 + 84 + M);
  const ctx = c.getContext('2d');
  const v = viewFor(scene, { x: M + 20, y: M + 20, w: lineW, h: lineH });
  drawLine(ctx, scene, v, { width: 15, casing: 7, glow: 16 });
  const cells = [scene.val.dist, scene.val.up, scene.val.time, scene.val.top].filter(Boolean).slice(0, 3);
  const colW = (W - M * 2) / cells.length;
  const y = M + 20 + lineH + 70;
  cells.forEach(([label, value], i) => {
    const x = M + colW * (i + .5);
    text(ctx, label, x, y + 40, { size: 38, weight: 700, align: 'center', halo: 1, max: colW - 40 });
    text(ctx, value, x, y + 118, { size: 76, align: 'center', halo: 1, max: colW - 40 });
  });
  brand(ctx, W / 2, c.height - M - 14, 34, 1);
  return c;
}

// ---------- Satélite de fondo ----------
// Los mismos pedazos que el mapa, dibujados en un lienzo. Si falta alguno, no
// se usa ninguno (mejor un fondo liso que uno con huecos) y no va el crédito.
async function tile(url, signal) {
  const res = await fetch(url, { mode: 'cors', signal });
  if (!res.ok) throw new Error('mapa ' + res.status);
  return createImageBitmap(await res.blob());
}
export function satBackground(scene, view, scaleUp = 1) {
  const x0 = view.cx - view.ox / view.k, y0 = view.cy - view.oy / view.k;     // mundo en la esquina
  return satCanvas({ x0, y0, x1: x0 + W / view.k, y1: y0 + H / view.k }, W * scaleUp, H * scaleUp, 60);
}
// rect: pedazo del mundo (Web Mercator, de 0 a 1). Devuelve el lienzo o null.
export async function satCanvas({ x0, y0, x1, y1 }, w, h, maxTiles) {
  const k = w / (x1 - x0);
  let z = Math.max(0, Math.min(14, Math.ceil(Math.log2(k / 256) - .35))), list;
  for (; ; z--) {
    const n = 2 ** z;
    list = [];
    for (let ty = Math.max(0, Math.floor(y0 * n)); ty <= Math.min(n - 1, Math.floor(y1 * n)); ty++) {
      for (let tx = Math.floor(x0 * n); tx <= Math.floor(x1 * n); tx++) list.push([tx, ty]);
    }
    if (list.length <= maxTiles || z === 0) break;
  }
  const n = 2 ** z, ctl = new AbortController();
  const timer = setTimeout(() => ctl.abort(), 15000);
  const c = newCanvas(w, h);
  const ctx = c.getContext('2d', { alpha: false });
  ctx.fillStyle = '#0e1116';
  ctx.fillRect(0, 0, c.width, c.height);
  ctx.imageSmoothingQuality = 'high';
  try {
    const queue = list.slice();
    const one = async () => {
      while (queue.length) {
        const [tx, ty] = queue.shift();
        const url = (IS_NATIVE ? SAT_URL_APP : SAT_URL).replace('{z}', z).replace('{y}', ty).replace('{x}', ((tx % n) + n) % n);
        const img = await tile(url, ctl.signal).catch(() => tile(url, ctl.signal));   // un segundo intento
        const X = t => Math.round((t / n - x0) * k), Y = t => Math.round((t / n - y0) * k);
        ctx.drawImage(img, X(tx), Y(ty), X(tx + 1) - X(tx), Y(ty + 1) - Y(ty));
        img.close?.();
      }
    };
    await Promise.all(Array.from({ length: 6 }, one));
    return c;
  } catch {
    ctl.abort();
    freeCanvas(c);
    return null;
  } finally { clearTimeout(timer); }
}
function plainBackground(ctx) {
  const g = ctx.createLinearGradient(0, 0, 0, H);
  g.addColorStop(0, '#14202a'); g.addColorStop(.55, '#0e1116'); g.addColorStop(1, '#0a0c10');
  ctx.fillStyle = g;
  ctx.fillRect(0, 0, W, H);
}

// ---------- Marco común de la imagen y el video (1080×1920) ----------
// Instagram pone sus botones en los ~250 px de arriba y los ~220 de abajo:
// ahí no va nada que haya que leer.
const MAP_BOTTOM = 1130;
const mapTop = scene => scene.title.lines.length > 1 ? 328 + scene.title.size * 2 + 10 + 58 + 56 : 540;
export const storyView = scene => viewFor(scene, { x: 110, y: mapTop(scene), w: W - 220, h: MAP_BOTTOM - mapTop(scene), minMpp: 1.2 });

// look: solo en el video. Con pocos datos marcados se oscurece menos mapa.
function shade(ctx, look = null, empty = false) {
  const h = !look || look.data.has('name') || look.data.has('sub') ? 620 : 400;
  const top = ctx.createLinearGradient(0, 0, 0, h);
  top.addColorStop(0, 'rgba(8,10,13,.86)'); top.addColorStop(.7, 'rgba(8,10,13,.6)'); top.addColorStop(1, 'rgba(8,10,13,0)');
  ctx.fillStyle = top; ctx.fillRect(0, 0, W, h);
  if (empty) {                                           // abajo solo va el crédito
    const low = ctx.createLinearGradient(0, 1700, 0, H);
    low.addColorStop(0, 'rgba(8,10,13,0)'); low.addColorStop(1, 'rgba(8,10,13,.7)');
    ctx.fillStyle = low; ctx.fillRect(0, 1700, W, H - 1700);
    return;
  }
  const bot = ctx.createLinearGradient(0, 1080, 0, H);
  bot.addColorStop(0, 'rgba(8,10,13,0)'); bot.addColorStop(.22, 'rgba(8,10,13,.6)'); bot.addColorStop(.4, 'rgba(8,10,13,.88)'); bot.addColorStop(1, 'rgba(8,10,13,.95)');
  ctx.fillStyle = bot; ctx.fillRect(0, 1080, W, H - 1080);
}
function header(ctx, scene, look = null) {
  brand(ctx, W / 2, 292, 30);
  const { size, lines } = scene.title, lh = size + 10, named = !look || look.data.has('name');
  if (named) lines.forEach((l, i) => text(ctx, l, W / 2, 328 + size + i * lh, { size, align: 'center' }));
  if (look && !look.data.has('sub')) return;
  text(ctx, [scene.sport, scene.date].filter(Boolean).join(' · '), W / 2, named ? 328 + size + (lines.length - 1) * lh + 58 : 368, { size: 36, weight: 600, align: 'center', color: 'rgba(255,255,255,.78)' });
}
// El crédito que piden los dueños de las fotos y del relieve: completo, chico y
// en el borde de abajo (Santiago, 30 dic). Se puede quitar en Ajustes; en ese
// caso Compartir lo copia para ponerlo en el texto de la publicación.
function credit(ctx, lines) {
  lines.forEach((l, i) => text(ctx, l, W / 2, H - 16 - (lines.length - 1 - i) * 25, { size: 19, weight: 500, align: 'center', color: 'rgba(255,255,255,.72)', max: W - 64 }));
}

// Perfil de altura: la silueta y la línea, con los colores por pendiente o de
// uno solo (color, en el video).
const PROF = { x: PAD, y: 1196, w: W - PAD * 2, h: 150 };
function profilePath(scene) {
  const p = scene.prof;
  if (!p) return null;
  const span = Math.max(20, p.max - p.min);
  return thinProfile(p, 260).map(q => [PROF.x + q[0] / p.total * PROF.w, PROF.y + PROF.h - (q[1] - p.min) / span * PROF.h, q[0]]);
}
function drawProfile(ctx, scene, pts, { faint = false, color = null } = {}) {
  if (!pts) return;
  ctx.save();
  ctx.lineJoin = ctx.lineCap = 'round';
  const base = PROF.y + PROF.h + 14;
  ctx.beginPath();
  ctx.moveTo(pts[0][0], base);
  pts.forEach(p => ctx.lineTo(p[0], p[1]));
  ctx.lineTo(pts.at(-1)[0], base);
  ctx.closePath();
  ctx.fillStyle = `rgba(255,255,255,${faint ? .1 : .2})`;
  ctx.fill();
  ctx.lineWidth = 6;
  if (faint || color) {
    ctx.strokeStyle = faint ? 'rgba(255,255,255,.4)' : color;
    ctx.beginPath(); pts.forEach((p, i) => i ? ctx.lineTo(p[0], p[1]) : ctx.moveTo(p[0], p[1])); ctx.stroke();
  } else {
    // El color de cada pedazo sale de la línea, a la misma distancia.
    let j = 1, prev = pts[0], c = null;
    for (let i = 1; i < pts.length; i++) {
      const mid = (pts[i][2] + prev[2]) / 2;
      while (j < scene.path.length - 1 && scene.path[j].d < mid) j++;
      const col = scene.path[j].c;
      if (col !== c) { if (c) ctx.stroke(); c = col; ctx.strokeStyle = c; ctx.beginPath(); ctx.moveTo(prev[0], prev[1]); }
      ctx.lineTo(pts[i][0], pts[i][1]);
      prev = pts[i];
    }
    if (c) ctx.stroke();
  }
  ctx.restore();
}

// ---------- Imagen para la historia ----------
export function drawCard(scene, bg, { credits = [] } = {}) {
  const c = newCanvas(W, H);
  const ctx = c.getContext('2d', { alpha: false });
  if (bg) { ctx.imageSmoothingQuality = 'high'; ctx.drawImage(bg, 0, 0, W, H); ctx.fillStyle = 'rgba(8,10,13,.16)'; ctx.fillRect(0, 0, W, H); }
  else plainBackground(ctx);
  shade(ctx);
  const v = storyView(scene);
  drawLine(ctx, scene, v, { width: 13, casing: 6, glow: 12 });
  const a = scene.path[0], z = scene.path.at(-1);
  dot(ctx, px(v, a), py(v, a), 15, '#4ade80');
  dot(ctx, px(v, z), py(v, z), 15, '#ff6464');
  header(ctx, scene);
  drawProfile(ctx, scene, profilePath(scene));
  const cells = [scene.val.dist, scene.val.up, scene.val.time, scene.val.pace || scene.val.top].filter(Boolean);
  const cols = cells.length > 1 ? 2 : 1, colW = (W - PAD * 2) / cols;
  cells.forEach(([label, value], i) => {
    const x = PAD + (i % cols) * colW, y = (scene.prof ? 1430 : 1330) + Math.floor(i / cols) * 140;
    text(ctx, label, x, y, { size: 34, weight: 600, color: 'rgba(255,255,255,.72)' });
    text(ctx, value, x, y + 72, { size: 74, max: colW - 30 });
  });
  if (bg) credit(ctx, credits);
  return c;
}

// ---------- Video ----------
// La cámara arranca viendo toda la ruta, se acerca al inicio, sigue el punto
// mientras los números suben, y al final se aleja con los totales.
// Con `drone` (share-3d.js) es la vista de dron; sin él, el mapa plano.
const ease = t => { t = Math.max(0, Math.min(1, t)); return t * t * (3 - 2 * t); };
const INTRO = .8, OUTRO = 2.4;

export function videoScene(scene, { bg = null, drone = null, credits = [], look }) {
  const base = storyView(scene);
  const mpp = scene.worldM / base.k;                     // metros por píxel viendo toda la ruta
  const zoom = Math.max(1, Math.min(1.9, mpp / 1.6));    // en rutas cortas el satélite ya no da más
  const pts = look.data.has('profile') ? profilePath(scene) : null;
  // Lo que no cambia se dibuja una sola vez.
  const over = newCanvas(W, H), o = over.getContext('2d');
  shade(o, look, !pts && !cellsAt(scene, 1, look.data, at).length); header(o, scene, look); drawProfile(o, scene, pts, { faint: true });
  if (bg || drone) credit(o, credits);
  const prof = newCanvas(W, H), p = prof.getContext('2d');
  drawProfile(p, scene, pts, { color: look.color });
  // Camino de la cámara: el punto, suavizado para que no tiemble en las curvas.
  const N = 240, raw = Array.from({ length: N + 1 }, (_, i) => at(scene, scene.total * i / N));
  const R = 14;
  const cam = raw.map((_, i) => {
    let x = 0, y = 0, n = 0;
    for (let j = i - R; j <= i + R; j++) { const q = raw[Math.max(0, Math.min(N, j))]; x += q.x; y += q.y; n++; }
    return { x: x / n, y: y / n };
  });
  return { scene, bg, drone, look, base, zoom, over, prof, pts, cam, free() { freeCanvas(over); freeCanvas(prof); } };
}

// Mapa plano: dibuja la ruta hasta el segundo t y devuelve cuánto va (0 a 1).
function flatFrame(ctx, vs, t, seconds) {
  const { scene, bg, base, cam } = vs;
  const t1 = seconds - OUTRO;
  const run = Math.max(0, Math.min(1, (t - INTRO) / (t1 - INTRO)));
  const p = run * .85 + ease(run) * .15;                 // arranca y termina suave
  const head = at(scene, scene.total * p);
  const near = ease((t - .3) / 1.5) * (1 - ease((t - t1 + .2) / 1.4));
  const z = 1 + (vs.zoom - 1) * near;
  // Centro de la cámara en el lienzo de la vista completa, sin salirse de la foto.
  const f = p * (cam.length - 1), i = Math.min(cam.length - 2, Math.floor(f)), g = f - i;
  const cx0 = px(base, { x: cam[i].x + (cam[i + 1].x - cam[i].x) * g }), cy0 = py(base, { y: cam[i].y + (cam[i + 1].y - cam[i].y) * g });
  const midY = (mapTop(scene) + MAP_BOTTOM) / 2;
  const lim = (v, a, b) => Math.max(a, Math.min(b, v));
  const ox = lim(W / 2 - cx0 * z, W - W * z, 0), oy = lim(midY - cy0 * z, H - H * z, 0);
  if (bg) {
    ctx.drawImage(bg, ox, oy, W * z, H * z);
    ctx.fillStyle = 'rgba(8,10,13,.16)'; ctx.fillRect(0, 0, W, H);
  } else plainBackground(ctx);
  const v = { k: base.k * z, cx: base.cx, cy: base.cy, ox: base.ox * z + ox, oy: base.oy * z + oy };
  const w = 12 + 3 * near;
  drawLine(ctx, scene, v, { width: w * .55, casing: 0, color: 'rgba(255,255,255,.42)' });
  if (p > 0) drawLine(ctx, scene, v, { width: w, casing: 6, end: p < 1 ? head : null, color: vs.look.color });
  dot(ctx, px(v, scene.path[0]), py(v, scene.path[0]), 13, '#4ade80');
  headDot(ctx, px(v, head), py(v, head), vs.look.color);
  return p;
}
function headDot(ctx, x, y, color) {
  ctx.beginPath(); ctx.arc(x, y, 34, 0, 7); ctx.fillStyle = 'rgba(255,255,255,.28)'; ctx.fill();
  dot(ctx, x, y, 17, color, '#fff', 7);
}
// Vista de dron: el relieve y la línea salen de WebGL; los puntos van encima.
function droneFrame(ctx, vs, t, seconds) {
  const { drone } = vs, r = drone.draw(t, seconds, vs.look.color);
  ctx.drawImage(drone.canvas, 0, 0, W, H);
  const put = (q, fn) => { if (q) fn(q[0] * W, q[1] * H); };
  put(r.start, (x, y) => dot(ctx, x, y, 13, '#4ade80'));
  put(r.head, (x, y) => headDot(ctx, x, y, vs.look.color));
  return r.p;
}

export function drawVideoFrame(ctx, vs, t, seconds) {
  const { scene } = vs;
  ctx.setTransform(ctx.canvas.width / W, 0, 0, ctx.canvas.height / H, 0, 0);
  const p = (vs.drone ? droneFrame : flatFrame)(ctx, vs, t, seconds);
  ctx.drawImage(vs.over, 0, 0);
  if (vs.pts) {
    const x = PROF.x + PROF.w * p;
    if (x > PROF.x + 1) { ctx.save(); ctx.beginPath(); ctx.rect(0, PROF.y - 20, x, PROF.h + 60); ctx.clip(); ctx.drawImage(vs.prof, 0, 0); ctx.restore(); }
    let j = 1;
    const d = scene.prof.total * p;
    while (j < vs.pts.length - 1 && vs.pts[j][2] < d) j++;
    const a = vs.pts[j - 1], b = vs.pts[j], u = b[2] > a[2] ? Math.max(0, Math.min(1, (d - a[2]) / (b[2] - a[2]))) : 1;
    dot(ctx, x, a[1] + (b[1] - a[1]) * u, 12, '#fff', DARK, 5);
  }
  // Los números marcados suben con el punto: hasta tres por fila, en dos filas alineadas.
  const cells = cellsAt(scene, p, vs.look.data, at), rows = rowsOf(cells.length), colW = (W - PAD * 2) / (rows[0] || 1);
  let n = 0;
  rows.forEach((count, r) => {
    const y = (vs.pts ? 1452 : 1360) + r * 134;
    for (let k = 0; k < count; k++) {
      const [label, value] = cells[n++], x = PAD + k * colW;
      text(ctx, label, x, y, { size: 34, weight: 600, color: 'rgba(255,255,255,.72)', max: colW - 24 });
      text(ctx, value, x, y + 74, { size: 68, max: colW - 24 });
    }
  });
}
