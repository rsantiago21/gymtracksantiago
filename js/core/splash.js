// =========================================================
// js/core/splash.js
// Intro al abrir la app (teléfono): la misma silueta de la app se arma
// pieza por pieza, en su lugar y a su tamaño de siempre, y después
// aparece lo demás (barra, datos, panel, menú) alrededor. Sin cortes: el
// cuerpo que se arma es el que se queda en la app.
//  - Mientras carga, #splash es solo el fondo del tema (sin logo ni nombre).
//  - No frena la carga: arranca cuando la app ya está lista.
//  - Un toque lo termina al instante.
//  - Con "reducir movimiento", sin animación.
//  - En computadora, sesión cerrada o si algo falla: el fondo se desvanece.
// Se importa primero en app.js para que corra antes que lo demás.
// =========================================================
const LOOK_KEY = 'gymtrack_splash_look';
const reduced = !!window.matchMedia?.('(prefers-reduced-motion: reduce)').matches;

const BUILD_MS = 620;     // reparto de los arranques de las piezas
const PIECE_MS = 520;     // lo que tarda cada pieza en llegar
const UI_AT = 700;        // cuándo empieza a aparecer lo demás
const UI_MS = 420;

let done = false;

function readLook() {
  try { return JSON.parse(localStorage.getItem(LOOK_KEY) || 'null') || {}; }
  catch { return {}; }
}

// Fondo del splash = fondo del tema guardado, así no hay salto de color.
(function paintSplash() {
  const s = document.getElementById('splash');
  if (!s) return;
  const { bg } = readLook();
  if (typeof bg === 'string' && /^(#|rgb)/.test(bg)) s.style.background = bg;
})();

function removeSplashSoon(fade = true) {
  const s = document.getElementById('splash');
  if (!s) return;
  if (!fade) { s.remove(); return; }
  s.classList.add('hidden');
  setTimeout(() => s.remove(), 320);
}

// La silueta que se queda en pantalla (teléfono)
function stageSvg() {
  if (!document.body.classList.contains('stage-on')) return null;
  const svg = document.querySelector('#stageSlot #dashboardSilhouette svg');
  if (!svg) return null;
  const r = svg.getBoundingClientRect();
  return r.width > 0 && r.height > 0 ? svg : null;
}

// Cada pieza llega desde un poco más afuera del centro del cuerpo, chica y
// transparente; primero el tronco, al final manos, pies y cabeza.
function animatePieces(svg, elapsed) {
  const pieces = [...svg.querySelectorAll('.sil-view:not(.hidden) .sil-piece')];
  if (!pieces.length) return [];
  const CX = 188, CY = 330;
  const info = pieces.map(el => {
    let x = CX, y = CY;
    try { const b = el.getBBox(); x = b.x + b.width / 2; y = b.y + b.height / 2; } catch {}
    return { el, dx: x - CX, dy: y - CY, dist: Math.hypot(x - CX, y - CY) };
  });
  const maxDist = Math.max(1, ...info.map(i => i.dist));
  return info.map(({ el, dx, dy, dist }) => {
    const k = dist / maxDist;
    el.style.transformBox = 'fill-box';
    el.style.transformOrigin = 'center';
    const a = el.animate([
      { opacity: 0, transform: `translate(${(dx * 0.22).toFixed(1)}px, ${(dy * 0.22).toFixed(1)}px) scale(.55)` },
      { opacity: 1, transform: 'translate(0px, 0px) scale(1)' }
    ], {
      duration: PIECE_MS,
      delay: Math.round(k * BUILD_MS),
      easing: 'cubic-bezier(.2,.8,.25,1)',
      fill: 'both'
    });
    if (elapsed > 0) a.currentTime = elapsed;
    a.onfinish = () => { a.cancel(); el.style.transformBox = ''; el.style.transformOrigin = ''; };
    return a;
  });
}

function runIntro(svg) {
  const root = document.documentElement;
  const t0 = performance.now();
  let anims = [];
  let uiTimer = 0, endTimer = 0, observer = null;

  const finish = () => {
    clearTimeout(uiTimer); clearTimeout(endTimer);
    observer?.disconnect();
    document.removeEventListener('pointerdown', skip, true);
    anims.forEach(a => { try { a.finish(); } catch {} });
    root.classList.remove('gt-intro', 'gt-intro-out');
  };
  const showUI = () => {
    if (!root.classList.contains('gt-intro')) return;
    root.classList.add('gt-intro-out');
    root.classList.remove('gt-intro');
    clearTimeout(endTimer);
    endTimer = setTimeout(finish, UI_MS + 60);
  };
  const skip = () => {
    anims.forEach(a => { try { a.finish(); } catch {} });
    showUI();
  };

  root.classList.add('gt-intro');
  anims = animatePieces(svg, 0);
  removeSplashSoon(false);   // mismo color de fondo: no se nota

  // Si la app vuelve a pintar la silueta durante el intro, la nueva sigue
  // la animación en el mismo punto, sin volver a empezar.
  const holder = document.getElementById('dashboardSilhouette');
  if (holder && typeof MutationObserver === 'function') {
    observer = new MutationObserver(() => {
      const el = performance.now() - t0;
      const s = holder.querySelector('svg');
      if (!s || el >= BUILD_MS + PIECE_MS) return;
      anims = anims.concat(animatePieces(s, el));
    });
    observer.observe(holder, { childList: true });
  }

  document.addEventListener('pointerdown', skip, true);
  uiTimer = setTimeout(showUI, UI_AT);
}

// La app ya pintó con el tema correcto. Guarda cuerpo y fondo para que la
// próxima apertura salga igual, y arranca el intro.
export function splashReady({ body, accent, intro = true } = {}) {
  if (done) return;
  done = true;
  try {
    const bg = getComputedStyle(document.body).backgroundColor;
    localStorage.setItem(LOOK_KEY, JSON.stringify({ body, accent, bg }));
  } catch {}

  const canAnimate = !reduced && typeof Element !== 'undefined' && typeof Element.prototype.animate === 'function';
  const svg = intro && canAnimate ? stageSvg() : null;
  if (!svg) { removeSplashSoon(!reduced); return; }
  try { runIntro(svg); }
  catch (e) {
    console.warn('intro', e);
    document.documentElement.classList.remove('gt-intro', 'gt-intro-out');
    removeSplashSoon(false);
  }
}

// Si algo falla al arrancar, quitar el splash de inmediato.
export function removeSplash() {
  done = true;
  document.documentElement.classList.remove('gt-intro', 'gt-intro-out');
  removeSplashSoon(false);
}
