// =========================================================
// js/features/rutas/sample-photos.js
// Fotos de ejemplo para las rutas de prueba. Son paisajes dibujados en el
// momento (no son fotos reales ni ocupan espacio en la app).
// =========================================================
const W = 1200, H = 800;
const cache = new Map();

export const SAMPLE_SCENES = ['bosque', 'rio', 'niebla', 'mirador', 'cascada', 'atardecer'];

function rng(seed) { let s = seed; return () => (s = (s * 16807) % 2147483647) / 2147483647; }

// Mancha suave (Safari no tiene filtros de desenfoque en canvas).
function soft(x, cx, cy, rx, ry, rgb, a) {
  x.save(); x.translate(cx, cy); x.scale(1, ry / rx);
  const g = x.createRadialGradient(0, 0, 0, 0, 0, rx);
  g.addColorStop(0, `rgba(${rgb},${a})`); g.addColorStop(.5, `rgba(${rgb},${a * .55})`); g.addColorStop(1, `rgba(${rgb},0)`);
  x.fillStyle = g; x.beginPath(); x.arc(0, 0, rx, 0, 7); x.fill(); x.restore();
}
function band(x, y, h, rgb, a) {
  const g = x.createLinearGradient(0, y - h, 0, y + h);
  g.addColorStop(0, `rgba(${rgb},0)`); g.addColorStop(.5, `rgba(${rgb},${a})`); g.addColorStop(1, `rgba(${rgb},0)`);
  x.fillStyle = g; x.fillRect(0, y - h, W, h * 2);
}

function draw(x, scene, r) {
  const sky = { bosque: ['#8ec5e8', '#dff0ef'], rio: ['#7db9e2', '#e5f2ea'], niebla: ['#b9c7cc', '#e6ecec'], mirador: ['#4f9ddb', '#cfe8f3'], cascada: ['#93b9c4', '#dbe9e4'], atardecer: ['#3b4a86', '#f7a65a'] }[scene];
  const g = x.createLinearGradient(0, 0, 0, H * .7);
  g.addColorStop(0, sky[0]); g.addColorStop(1, sky[1]);
  x.fillStyle = g; x.fillRect(0, 0, W, H);
  if (scene === 'atardecer') { const s = x.createRadialGradient(780, 380, 10, 780, 380, 260); s.addColorStop(0, 'rgba(255,240,190,1)'); s.addColorStop(.2, 'rgba(255,205,120,.8)'); s.addColorStop(1, 'rgba(255,170,90,0)'); x.fillStyle = s; x.fillRect(0, 0, W, H); }
  // Nubes
  for (let i = 0; i < 16; i++) soft(x, r() * W, 50 + r() * 200, 110 + r() * 190, 20 + r() * 36, '255,255,255', .6);
  // Montañas, de lejos a cerca
  const hue = scene === 'atardecer' ? 250 : 145, layers = 6;
  for (let k = 0; k < layers; k++) {
    const near = k / (layers - 1), base = H * (.36 + near * .36), amp = 95 - near * 35;
    const ph = r() * 9, y = i => base - amp * (Math.sin(i / 190 + ph) * .55 + Math.sin(i / 83 + ph * 2) * .28 + Math.sin(i / 31 + ph * 3) * .09);
    x.fillStyle = `hsl(${hue - near * 30} ${16 + near * 26}% ${62 - near * 43}%)`;
    x.beginPath(); x.moveTo(0, H);
    for (let i = 0; i <= W; i += 6) x.lineTo(i, y(i) - (near > .5 ? r() * 9 * near : 0));
    x.lineTo(W, H); x.fill();
    if (near >= .6) for (let i = 0; i < W; i += 7) {   // copas de árboles
      const h = (10 + r() * 26) * near; x.fillStyle = `hsl(${100 + r() * 38} ${28 + r() * 20}% ${12 + r() * 16}%)`;
      x.beginPath(); x.ellipse(i, y(i) + r() * 70, h * .8, h, 0, 0, 7); x.fill();
    }
    if (scene === 'niebla' || k === 2) band(x, base + 30, 80, '240,245,245', scene === 'niebla' ? .6 : .3);
  }
  // Primer plano
  for (let i = 0; i < 900; i++) { x.fillStyle = `hsl(${88 + r() * 45} ${30 + r() * 25}% ${10 + r() * 20}%)`; const yy = H * .78 + r() * H * .24; x.beginPath(); x.ellipse(r() * W, yy, 8 + r() * 20, 5 + r() * 13, r() * 3, 0, 7); x.fill(); }
  if (scene === 'rio' || scene === 'cascada') {
    const water = (pts, a) => { const w = x.createLinearGradient(0, H * .4, 0, H); w.addColorStop(0, `rgba(236,248,250,${a})`); w.addColorStop(1, `rgba(120,175,185,${a})`); x.fillStyle = w; x.beginPath(); pts.forEach((p, i) => i ? x.lineTo(...p) : x.moveTo(...p)); x.fill(); };
    if (scene === 'cascada') {
      x.fillStyle = '#2b302c'; x.beginPath(); x.moveTo(430, H); x.lineTo(470, 250); x.lineTo(560, 215); x.lineTo(700, 225); x.lineTo(770, 300); x.lineTo(800, H); x.fill();
      for (let i = 0; i < 260; i++) {   // plantas en la roca, a los lados del agua
        const s = r() < .5, d = r() ** 1.6 * 85;
        const yy = 225 + r() * 560, e = s ? 430 + (H - yy) * .07 + d : 800 - (H - yy) * .06 - d;
        x.fillStyle = `hsl(${95 + r() * 40} ${28 + r() * 22}% ${13 + r() * 17}%)`; x.beginPath(); x.ellipse(e, yy, 9 + r() * 20, 7 + r() * 16, r() * 3, 0, 7); x.fill();
      }
      water([[585, 232], [665, 232], [690, 690], [560, 690]], .95);
      x.strokeStyle = 'rgba(255,255,255,.75)'; for (let i = 0; i < 70; i++) { const a = 580 + r() * 90; x.lineWidth = 1 + r() * 2; x.beginPath(); x.moveTo(a, 235 + r() * 160); x.lineTo(a + (a - 625) * .25, 480 + r() * 200); x.stroke(); }
      soft(x, 625, 690, 190, 56, '255,255,255', .85);
      water([[520, 700], [735, 700], [900, H], [330, H]], .85);
    } else water([[600, 520], [640, 520], [720, 600], [690, 660], [980, H], [240, H], [560, 670], [650, 600]], .92);
    for (let i = 0; i < 46; i++) { x.fillStyle = `hsl(150 5% ${24 + r() * 30}%)`; x.beginPath(); x.ellipse(300 + r() * 640, 690 + r() * 110, 10 + r() * 30, 6 + r() * 15, 0, 0, 7); x.fill(); }
  }
  if (scene === 'mirador' || scene === 'bosque' || scene === 'atardecer') {   // sendero
    x.fillStyle = scene === 'atardecer' ? '#5b4636' : '#a98a63'; x.beginPath(); x.moveTo(470, H); x.bezierCurveTo(560, 720, 690, 700, 640, 620); x.lineTo(660, 620); x.bezierCurveTo(740, 700, 690, 730, 720, H); x.fill();
  }
}

// Paisaje n como JPEG (siempre el mismo para el mismo número).
export function samplePhoto(n) {
  if (!cache.has(n)) cache.set(n, new Promise(res => {
    const c = document.createElement('canvas'); c.width = W; c.height = H;
    draw(c.getContext('2d'), SAMPLE_SCENES[n % SAMPLE_SCENES.length], rng(1234 + n * 777));
    c.toBlob(b => res(b), 'image/jpeg', .84);
  }));
  return cache.get(n);
}
