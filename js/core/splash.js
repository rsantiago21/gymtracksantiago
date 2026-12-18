// =========================================================
// js/core/splash.js
// Intro al abrir la app: la silueta aparece y se enciende de pies a
// cabeza, y luego se desvanece hacia Inicio.
//  - Solo al abrir la app (el #splash se quita al terminar).
//  - No frena la carga: los datos cargan en paralelo; la intro dura
//    como mínimo ~0,85 s y un toque la salta en cuanto la app está lista.
//  - Con "reducir movimiento" no se anima.
// Se importa primero en app.js para que corra antes que lo demás.
// =========================================================
import { SILHOUETTE_SVG } from '../features/body/silhouette-paths.js';
import { femaleSilhouetteSvg } from '../features/body/silhouette-female.js';

const LOOK_KEY = 'gymtrack_splash_look';
const DEFAULT_ACCENT = '#0ee8e1';
const reduced = window.matchMedia?.('(prefers-reduced-motion: reduce)').matches;
const MIN_MS = reduced ? 250 : 850;

const start = performance.now();
let ready = false;
let skipped = false;
let done = false;

function readLook() {
  try { return JSON.parse(localStorage.getItem(LOOK_KEY) || 'null') || {}; }
  catch { return {}; }
}

// El fondo de la intro siempre es negro: un acento muy oscuro no se vería.
function visibleOnBlack(hex) {
  const h = String(hex || '').replace('#', '');
  if (!/^[0-9a-f]{6}$/i.test(h)) return false;
  const [r, g, b] = [0, 2, 4].map(i => parseInt(h.slice(i, i + 2), 16) / 255)
    .map(c => (c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4));
  return 0.2126 * r + 0.7152 * g + 0.0722 * b > 0.08;
}

function mount() {
  const splash = document.getElementById('splash');
  const holder = splash?.querySelector('.splash-body');
  if (!holder) return;

  const look = readLook();
  splash.style.setProperty('--splash-accent', visibleOnBlack(look.accent) ? look.accent : DEFAULT_ACCENT);

  holder.innerHTML = look.body === 'female' ? femaleSilhouetteSvg() : SILHOUETTE_SVG;
  const svg = holder.querySelector('svg');
  if (!svg) return;
  svg.removeAttribute('id'); // no chocar con la silueta real de Inicio
  svg.querySelectorAll('[id]').forEach(el => el.removeAttribute('id'));
  svg.querySelector('[data-view="back"]')?.remove();
  svg.querySelector('[data-view="front"]')?.classList.remove('hidden');

  // Cada pieza se enciende según su altura: de los pies a la cabeza.
  svg.querySelectorAll('.sil-piece').forEach(el => {
    let y = 375;
    try { const b = el.getBBox(); y = b.y + b.height / 2; } catch {}
    const t = Math.max(0, Math.min(1, 1 - y / 750));
    el.style.setProperty('--d', (0.18 + t * 0.32).toFixed(3) + 's');
  });

  splash.classList.add('splash-go');
  splash.addEventListener('click', () => { skipped = true; splash.classList.add('splash-skip'); tryHide(); });
}

function tryHide() {
  if (done || !ready) return;
  const wait = skipped ? 0 : Math.max(0, MIN_MS - (performance.now() - start));
  setTimeout(hideNow, wait);
}

function hideNow() {
  if (done) return;
  done = true;
  const s = document.getElementById('splash');
  if (!s) return;
  s.classList.add('hidden');
  setTimeout(() => s.remove(), 450);
}

// La app ya pintó Inicio con el tema correcto: la intro puede irse.
// Guarda cuerpo y acento para que la próxima intro salga igual.
export function splashReady({ body, accent } = {}) {
  try { localStorage.setItem(LOOK_KEY, JSON.stringify({ body, accent })); } catch {}
  ready = true;
  tryHide();
}

// Si algo falla al arrancar, quitar la intro de inmediato.
export function removeSplash() {
  done = true;
  document.getElementById('splash')?.remove();
}

try { mount(); } catch (e) { console.warn('splash', e); }
