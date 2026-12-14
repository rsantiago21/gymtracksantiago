// iPhone con la app instalada: en algunas versiones de iOS la ventana de la
// app termina antes del borde de abajo (no llega hasta la rayita de inicio),
// pero la zona segura de abajo igual se suma. Resultado: la barra de abajo
// queda flotando con un hueco debajo. Aquí se mide ese hueco y se descuenta
// de la zona segura; además la barra pinta su fondo hacia abajo para tapar
// cualquier resto.
function readSafeAreas() {
  const el = document.createElement('div');
  el.style.cssText = 'position:fixed;visibility:hidden;pointer-events:none;' +
    'padding-top:env(safe-area-inset-top,0px);padding-bottom:env(safe-area-inset-bottom,0px)';
  document.body.appendChild(el);
  const cs = getComputedStyle(el);
  const out = { top: parseFloat(cs.paddingTop) || 0, bottom: parseFloat(cs.paddingBottom) || 0 };
  el.remove();
  return out;
}

export function bottomGapInfo() {
  const standalone = window.navigator.standalone === true ||
    window.matchMedia('(display-mode: standalone)').matches;
  const safe = readSafeAreas();
  const portrait = window.innerHeight >= window.innerWidth;
  const screenH = portrait
    ? Math.max(window.screen?.height || 0, window.screen?.width || 0)
    : Math.min(window.screen?.height || 0, window.screen?.width || 0);
  const gap = Math.round(screenH - window.innerHeight);
  return { standalone, safe, screenH, innerH: window.innerHeight, gap };
}

(function fixBottomGap(){
  function update() {
    const root = document.documentElement;
    const info = bottomGapInfo();
    // Solo instalada y con la app dibujando bajo la barra de estado (zona
    // segura de arriba > 0): entonces lo que falta de alto falta abajo.
    if (info.standalone && info.safe.top > 0 && info.gap > 4 && info.gap < 140) {
      // iOS dibuja la app a pantalla completa pero reporta un alto menor
      // (le resta la barra de estado), así que "bottom:0" queda ese tanto
      // más arriba. Se bajan la barra y lo que va pegado a ella.
      // Bajar la barra cortó los nombres: el área visible sí termina
      // antes. Solo se pinta el fondo hacia abajo.
      root.style.setProperty('--safe-bottom', Math.max(0, info.safe.bottom - info.gap) + 'px');
      root.style.setProperty('--nav-gap', info.gap + 'px');
    } else {
      root.style.removeProperty('--safe-bottom');
      root.style.removeProperty('--nav-gap');
    }
  }
  const run = () => { if (document.body) update(); };
  run();
  window.addEventListener('resize', run);
  window.addEventListener('orientationchange', () => setTimeout(run, 300));
  [50, 300, 1000, 2500].forEach(t => setTimeout(run, t));
})();
