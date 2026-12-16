// =========================================================
// js/core/body-stage.js
// Teléfono: la silueta queda grande y centrada, del mismo tamaño y en el
// mismo lugar en Inicio, Entrenar, Progreso y Rutinas. Los botones de las
// secciones van alrededor del cuerpo (en vez de la barra de abajo) y lo de
// cada sección sube desde abajo en un panel semitransparente.
// Tocar la sección que ya está activa (o la manija) sube o baja el panel.
// La silueta es la misma de Inicio (body/hero.js): este módulo solo la
// cambia de lugar. Cada sección le pone su "lente" (qué se pinta).
// En computadora y tablet todo queda como antes.
// =========================================================
import { nav } from './nav.js';
import { renderSilHero, setStageMode, setStagePage } from '../features/body/hero.js';

const MQ = '(max-width:640px)';
const TITLES = {
  dashboard: 'Inicio', workout: 'Entrenar', progress: 'Progreso',
  routines: 'Rutinas', exercises: 'Ejercicios'
};
const ORBIT = [
  { page: 'dashboard', ico: '⌂', label: 'Inicio',   pos: 'p1' },
  { page: 'workout',   ico: '＋', label: 'Entrenar', pos: 'p2' },
  { page: 'progress',  ico: '↗', label: 'Progreso', pos: 'p3' },
  { page: 'routines',  ico: '▦', label: 'Rutinas',  pos: 'p4' }
];

let stage = null;
let handle = null;
let on = false;
let page = 'dashboard';
let home = null;   // dónde estaban la silueta y los botones Frente/Espalda

function build() {
  stage = document.createElement('div');
  stage.id = 'bodyStage';
  stage.className = 'body-stage';
  stage.innerHTML = `
    <div class="stage-bar">
      <div class="brand stage-brand"><svg class="logo-mark" aria-hidden="true"><use href="#gt-logo"/></svg>GYM<span>TRACK</span></div>
      <button type="button" class="stage-more" data-page="more" aria-label="Más">⋯</button>
    </div>
    <div class="stage-body">
      <div class="stage-orbit" aria-hidden="true"></div>
      <div class="stage-glow" aria-hidden="true"></div>
      <div class="stage-slot" id="stageSlot"></div>
      ${ORBIT.map(o => `
        <button type="button" class="stage-btn ${o.pos}" data-page="${o.page}">
          <i aria-hidden="true">${o.ico}</i><span>${o.label}</span>
        </button>`).join('')}
      <div class="stage-tip" id="stageTip" role="status" aria-live="polite"></div>
    </div>
    <div class="stage-foot">
      <span class="stage-lens" id="stageLens"></span>
      <span class="stage-views" id="stageViewsSlot"></span>
    </div>`;
  stage.querySelectorAll('[data-page]').forEach(b => {
    b.onclick = () => {
      if (b.dataset.page === page && b.classList.contains('stage-btn')) {
        setSheetUp(!document.body.classList.contains('sheet-up'));
      } else {
        nav(b.dataset.page);
      }
    };
  });

  const app = document.querySelector('.app') || document.body;
  app.insertBefore(stage, app.firstChild);

  handle = document.createElement('button');
  handle.type = 'button';
  handle.id = 'sheetHandle';
  handle.className = 'sheet-handle';
  handle.setAttribute('aria-expanded', 'false');
  handle.innerHTML = `<span class="sheet-grip" aria-hidden="true"></span><span class="sheet-title" id="sheetTitle">Inicio</span><span class="sheet-chev" aria-hidden="true">⌃</span>`;
  handle.onclick = () => setSheetUp(!document.body.classList.contains('sheet-up'));
  const main = document.querySelector('main');
  main?.insertBefore(handle, main.firstChild);

  // Deslizar la hoja con el dedo: hacia arriba la sube, hacia abajo la baja
  let y0 = null;
  handle.addEventListener('touchstart', e => { y0 = e.touches[0].clientY; }, { passive: true });
  handle.addEventListener('touchend', e => {
    if (y0 == null) return;
    const dy = e.changedTouches[0].clientY - y0;
    y0 = null;
    if (Math.abs(dy) > 30) {
      setSheetUp(dy < 0);
      handle._skipClick = true;
      setTimeout(() => { handle._skipClick = false; }, 400);
    }
  }, { passive: true });
  const click = handle.onclick;
  handle.onclick = (e) => { if (!handle._skipClick) click(e); };
}

function setSheetUp(up) {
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
  setStageMode(on);
  paintPage();
  if (!initial) { try { renderSilHero(); } catch (e) { console.warn(e); } }
}

function paintPage() {
  if (!stage) return;
  stage.querySelectorAll('.stage-btn').forEach(b => b.classList.toggle('active', b.dataset.page === page));
  const t = document.getElementById('sheetTitle');
  if (t) t.textContent = TITLES[page] || 'Inicio';
}

// Llamar cada vez que cambia la sección
export function syncPage(p) {
  if (p === 'more') return;
  page = p;
  paintPage();
  setStagePage(p);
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

export function initBodyStage() {
  const mq = window.matchMedia ? window.matchMedia(MQ) : null;
  const active = document.querySelector('.page.active');
  page = active?.id || 'dashboard';
  setStagePage(page);
  apply(mq ? mq.matches : false, { initial: true });
  if (mq) {
    const onChange = e => apply(e.matches);
    if (mq.addEventListener) mq.addEventListener('change', onChange);
    else if (mq.addListener) mq.addListener(onChange);
  }
}
