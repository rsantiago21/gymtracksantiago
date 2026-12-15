// =========================================================
// js/features/body/silhouette-female.js
// Silueta femenina: las mismas piezas (mismos ids, zonas y nombres) que la
// silueta de siempre, con el contorno cambiado: hombros y cintura más
// angostos, cadera y glúteos más anchos, piernas algo más finas.
// Así el mapa de calor, los toques y el degradado del pecho funcionan igual.
// =========================================================
import { SILHOUETTE_SVG } from './silhouette-paths.js';

// Eje del cuerpo (centro de la cabeza) en cada vista.
const CENTER_X = { front: 187, back: 188 };

// Ancho relativo del tronco y las piernas según la altura (y del dibujo).
// Entre dos puntos se interpola en línea recta.
const BODY_WIDTH = [
  [0,   0.93],  // cabeza
  [95,  0.90],  // cuello
  [140, 0.86],  // hombros
  [200, 0.88],  // pecho
  [260, 0.84],
  [310, 0.78],  // cintura
  [350, 0.90],
  [385, 1.10],  // cadera
  [440, 1.12],  // glúteos
  [500, 1.04],  // muslos
  [560, 0.96],  // rodillas
  [750, 0.93],  // pantorrillas
];

// Los brazos no siguen la cintura: se acercan al cuerpo como los hombros
// y quedan un poco más finos.
const ARM_WIDTH = [
  [0,   0.87],
  [400, 0.89],
  [750, 0.89],
];
const ARM_PIECE = /(upper-arm|forearm|shoulder|back-arm-)/;

function widthAt(table, y) {
  if (y <= table[0][0]) return table[0][1];
  for (let i = 1; i < table.length; i++) {
    const [y1, w1] = table[i];
    if (y <= y1) {
      const [y0, w0] = table[i - 1];
      return w0 + (w1 - w0) * (y - y0) / (y1 - y0);
    }
  }
  return table[table.length - 1][1];
}

// Las rutas del dibujo solo usan M, L y Z con coordenadas absolutas.
function warpPath(d, cx, table) {
  return d.replace(/(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)/g, (_, xs, ys) => {
    const x = +xs, y = +ys;
    const nx = cx + (x - cx) * widthAt(table, y);
    return `${Math.round(nx * 10) / 10} ${y}`;
  });
}

function warpView(svg, view) {
  const re = new RegExp(`(<g class="sil-view[^"]*" data-view="${view}">)([\\s\\S]*?)(</g>)`);
  return svg.replace(re, (_, open, body, close) => {
    const warped = body.replace(/<path\b[^>]*>/g, tag => {
      const id = (tag.match(/\bid="([^"]*)"/) || [])[1] || '';
      const table = ARM_PIECE.test(id) ? ARM_WIDTH : BODY_WIDTH;
      return tag.replace(/\bd="([^"]*)"/, (m, d) => `d="${warpPath(d, CENTER_X[view], table)}"`);
    });
    return open + hair(view) + warped + close;
  });
}

// Pelo recogido detrás de la cabeza: solo decoración, no se toca ni se pinta.
function hair(view) {
  const cx = CENTER_X[view];
  const pts = view === 'front'
    ? [[-30, 2], [-42, 22], [-44, 60], [-46, 104], [-40, 128], [-26, 118], [-24, 84],
       [24, 84], [26, 118], [40, 128], [46, 104], [44, 60], [42, 22], [30, 2], [0, -4]]
    : [[-30, 0], [-42, 22], [-44, 64], [-46, 108], [-34, 132], [-12, 126], [0, 130],
       [12, 126], [34, 132], [46, 108], [44, 64], [42, 22], [30, 0], [0, -4]];
  const d = 'M ' + pts.map(([dx, y]) => `${cx + dx} ${Math.max(0, y)}`).join(' L ') + ' Z';
  return `
    <path class="sil-piece sil-decor sil-hair" id="${view}-hair" d="${d}"/>`;
}

let cached = null;
export function femaleSilhouetteSvg() {
  if (!cached) cached = warpView(warpView(SILHOUETTE_SVG, 'front'), 'back');
  return cached;
}
