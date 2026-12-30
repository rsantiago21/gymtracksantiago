// =========================================================
// js/core/body-stage.js
// Teléfono: la silueta queda grande y centrada, del mismo tamaño y en el
// mismo lugar en Inicio, Entrenar, Progreso y Rutinas. Las secciones se
// cambian con la barra de abajo de siempre. Alrededor del cuerpo van datos
// rápidos y botones de cada sección (js/core/stage-widgets.js), y lo demás
// sube desde abajo en un panel semitransparente.
// El panel se sube o se baja arrastrándolo desde cualquier parte de su
// borde de arriba, tocando ese borde, tocando la sección activa en la
// barra o tocando el espacio libre alrededor de la silueta.
// En computadora y tablet todo queda como antes.
// =========================================================
import { icon } from './icons.js';
import { nav } from './nav.js';
import { renderSilHero, setStageMode, setStagePage } from '../features/body/hero.js';
import { renderStageWidgets, closePop } from './stage-widgets.js';

const MQ = '(max-width:640px)';
const TITLES = {
  dashboard: 'Inicio', workout: 'Entrenar', progress: 'Progreso',
  routines: 'Rutinas', exercises: 'Ejercicios'
};
const GRAB = 64;          // alto (px) de la franja de arriba del panel que sirve para arrastrar
const DRAG_MIN = 8;       // px antes de tomarlo como arrastre y no como toque

let stage = null;
let handle = null;
let on = false;
let page = 'dashboard';
let home = null;   // dónde estaban la silueta y los botones Frente/Espalda

function isUp() { return document.body.classList.contains('sheet-up'); }

function build() {
  stage = document.createElement('div');
  stage.id = 'bodyStage';
  stage.className = 'body-stage';
  stage.innerHTML = `
    <div class="stage-bar">
      <div class="brand stage-brand"><svg class="logo-mark" aria-hidden="true"><use href="#gt-logo"/></svg>GYM<span>TRACK</span></div>
      <span class="stage-timer" id="stageTimer" aria-label="Tiempo de entreno" hidden></span>
    </div>
    <div class="stage-body">
      <div class="stage-glow" aria-hidden="true"></div>
      <div class="stage-slot" id="stageSlot"></div>
      <div class="stage-widgets" id="stageWidgets">
        <div class="stage-widget tl" data-slot="tl" hidden></div>
        <div class="stage-widget tr" data-slot="tr" hidden></div>
        <div class="stage-widget ml" data-slot="ml" hidden></div>
        <div class="stage-widget mr" data-slot="mr" hidden></div>
        <div class="stage-widget bl" data-slot="bl" hidden></div>
        <div class="stage-widget br" data-slot="br" hidden></div>
      </div>
      <div class="stage-tip" id="stageTip" role="status" aria-live="polite"></div>
    </div>
    <div class="stage-foot">
      <span class="stage-lens" id="stageLens"></span>
      <span class="stage-views" id="stageViewsSlot"></span>
    </div>`;
  // Sin botón ⋯ arriba: «Más» ya está en la barra de abajo (lo pidió Santiago)

  // Con el panel arriba, tocar el espacio libre (no un músculo ni un botón) lo baja
  stage.addEventListener('click', e => {
    if (!isUp()) return;
    if (e.target.closest('.sil-piece[data-zone], button, .stage-widget, .stage-views')) return;
    setSheetUp(false);
  });

  const app = document.querySelector('.app') || document.body;
  app.insertBefore(stage, app.firstChild);

  handle = document.createElement('button');
  handle.type = 'button';
  handle.id = 'sheetHandle';
  handle.className = 'sheet-handle';
  handle.setAttribute('aria-expanded', 'false');
  handle.innerHTML = `<span class="sheet-grip" aria-hidden="true"></span><span class="sheet-chev" aria-hidden="true">${icon('up', 18)}</span><span class="sheet-text"><span class="sheet-title" id="sheetTitle">Inicio</span><small class="sheet-hint">Deslizá hacia arriba para ver más</small></span>`;
  handle.addEventListener('click', () => {
    if (handle._dragged) { handle._dragged = false; return; }
    setSheetUp(!isUp());
  });
  const main = document.querySelector('main');
  main?.insertBefore(handle, main.firstChild);
  if (main) bindDrag(main);

  // Tocar la sección activa en la barra de abajo sube o baja el panel
  document.querySelector('.bottom-nav')?.addEventListener('click', e => {
    const b = e.target.closest('button[data-page]');
    if (!on || !b || b.dataset.page === 'more') return;
    if (b.dataset.page === page) setSheetUp(!isUp());
  }, true);
}

// ---------------------------------------------------------
// Arrastrar el panel con el dedo
// - Abajo: se arrastra desde cualquier parte de lo que se ve.
// - Arriba: desde la franja de arriba, o desde cualquier parte si el
//   contenido ya está al principio y el dedo va hacia abajo.
// ---------------------------------------------------------
function bindDrag(main) {
  let y0 = 0, x0 = 0, t0 = 0, top0 = 0, dragging = false, armed = false, fromGrab = false;

  main.addEventListener('touchstart', e => {
    if (!on || e.touches.length !== 1) { armed = false; return; }
    const t = e.touches[0];
    const r = main.getBoundingClientRect();
    fromGrab = (t.clientY - r.top) <= GRAB;
    armed = !isUp() || fromGrab || main.scrollTop <= 0;
    dragging = false;
    if (handle) handle._dragged = false;
    y0 = t.clientY; x0 = t.clientX; t0 = Date.now(); top0 = r.top;
  }, { passive: true });

  main.addEventListener('touchmove', e => {
    if (!armed) return;
    const t = e.touches[0];
    const dy = t.clientY - y0, dx = t.clientX - x0;
    if (!dragging) {
      if (Math.abs(dy) < DRAG_MIN || Math.abs(dy) < Math.abs(dx)) return;
      // Arriba y con el dedo hacia arriba fuera de la franja: es scroll del contenido
      if (isUp() && !fromGrab && dy < 0) { armed = false; return; }
      dragging = true;
      main.classList.add('is-dragging');
    }
    e.preventDefault();
    const minTop = 40;
    const maxTop = window.innerHeight - 40;
    main.style.top = Math.max(minTop, Math.min(maxTop, top0 + dy)) + 'px';
  }, { passive: false });

  const end = e => {
    if (!armed) return;
    armed = false;
    if (!dragging) return;
    dragging = false;
    main.classList.remove('is-dragging');
    main.style.top = '';
    const t = e.changedTouches?.[0];
    const dy = t ? t.clientY - y0 : 0;
    const v = dy / Math.max(1, Date.now() - t0);          // px por ms
    const goUp = v < -0.3 ? true : v > 0.3 ? false : dy < 0;
    if (Math.abs(dy) > 24 || Math.abs(v) > 0.3) setSheetUp(goUp);
    if (handle) handle._dragged = true;
    setTimeout(() => { if (handle) handle._dragged = false; }, 350);
  };
  main.addEventListener('touchend', end, { passive: true });
  main.addEventListener('touchcancel', end, { passive: true });

  // Panel abajo: tocar cualquier parte de lo que se ve lo sube
  main.addEventListener('click', e => {
    // Solo un toque real: los botones alrededor de la silueta hacen .click() en
    // botones de la página, y eso no debe subir el panel (al cerrar quedaba arriba).
    if (!on || isUp() || !e.isTrusted || e.target.closest('#sheetHandle')) return;
    setSheetUp(true);
  });
}

function setSheetUp(up) {
  if (up) closePop();
  document.body.classList.toggle('sheet-up', !!up);
  handle?.setAttribute('aria-expanded', up ? 'true' : 'false');
  if (!up) document.querySelector('main')?.scrollTo?.({ top: 0 });
}

function moveIn() {
  const sil = document.getElementById('silHeroStage');
  const views = document.getElementById('silHeroViews');
  if (!sil || !views) return false;
  if (!home) home = { silParent: sil.parentNode, silNext: sil.nextSibling, viewsParent: views.parentNode, viewsNext: views.nextSibling };
  document.getElementById('stageSlot').appendChild(sil);
  document.getElementById('stageViewsSlot').appendChild(views);
  return true;
}

function moveOut() {
  if (!home) return;
  const sil = document.getElementById('silHeroStage');
  const views = document.getElementById('silHeroViews');
  if (sil) home.silParent.insertBefore(sil, home.silNext && home.silNext.parentNode === home.silParent ? home.silNext : null);
  if (views) home.viewsParent.insertBefore(views, home.viewsNext && home.viewsNext.parentNode === home.viewsParent ? home.viewsNext : null);
}

// Alto real de la barra de abajo, para que el escenario y el panel queden justo encima
function measureNav() {
  const bar = document.querySelector('.bottom-nav');
  const h = bar ? Math.round(bar.getBoundingClientRect().height) : 0;
  if (h > 0) document.documentElement.style.setProperty('--stage-nav-h', h + 'px');
}

function apply(match, { initial = false } = {}) {
  on = !!match;
  if (on) {
    if (!stage) build();
    if (!moveIn()) on = false;
  } else {
    moveOut();
    setSheetUp(false);
  }
  document.body.classList.toggle('stage-on', on);
  if (on) { measureNav(); window.requestAnimationFrame?.(measureNav); }
  setStageMode(on);
  paintPage();
  if (!initial) { try { renderSilHero(); } catch (e) { console.warn(e); } }
}

function paintPage() {
  const t = document.getElementById('sheetTitle');
  if (t) t.textContent = TITLES[page] || 'Inicio';
  if (on) renderStageWidgets(page);
}

// Llamar cada vez que cambia la sección
export function syncPage(p) {
  if (p === 'more') return;
  page = p;
  paintPage();
  setStagePage(p);
  // Secciones que se abren desde «Más» (como Ejercicios) no tienen datos alrededor
  // de la silueta: se muestran con el panel arriba para que se vea que abrieron.
  if (on && !['dashboard', 'workout', 'progress', 'routines'].includes(p)) setSheetUp(true);
}

// Mensaje corto encima de la silueta (por ejemplo, las series de un músculo)
export function showStageTip(text) {
  const tip = document.getElementById('stageTip');
  if (!tip || !on || !text) return;
  tip.textContent = text;
  tip.classList.add('show');
  clearTimeout(showStageTip._t);
  showStageTip._t = setTimeout(() => tip.classList.remove('show'), 2600);
}

export function stageActive() { return on; }

// Sube el panel y deja a la vista un elemento (por ejemplo, la ficha de un músculo)
export function revealInSheet(el) {
  if (!on) return;
  setSheetUp(true);
  const main = document.querySelector('main');
  if (!main || !el) return;
  setTimeout(() => {
    const top = el.getBoundingClientRect().top - main.getBoundingClientRect().top + main.scrollTop - 64;
    main.scrollTo?.({ top: Math.max(0, top), behavior: 'smooth' });
  }, 340);
}
document.addEventListener('gymtrack:reveal', e => revealInSheet(e.detail?.el));
// Abrir o cerrar el panel desde otro lado (por ejemplo, "Ver rutina" en el entreno)
document.addEventListener('gymtrack:sheet', e => {
  if (!on) return;
  const d = e.detail || {};
  setSheetUp(d.toggle ? !isUp() : !!d.up);
});

export function initBodyStage() {
  const mq = window.matchMedia ? window.matchMedia(MQ) : null;
  const active = document.querySelector('.page.active');
  page = active?.id || 'dashboard';
  setStagePage(page);
  apply(mq ? mq.matches : false, { initial: true });
  window.addEventListener('resize', () => { if (on) measureNav(); });
  const bar = document.querySelector('.bottom-nav');
  if (bar && typeof ResizeObserver === 'function') new ResizeObserver(() => { if (on) measureNav(); }).observe(bar);
  if (mq) {
    const onChange = e => apply(e.matches);
    if (mq.addEventListener) mq.addEventListener('change', onChange);
    else if (mq.addListener) mq.addListener(onChange);
  }
}
