// =========================================================
// js/core/nav.js
// Navegación de páginas + bottom nav + sheet "Más".
// =========================================================
import { $, $$, esc } from './utils.js';
import { state } from './state.js';
import { applyTheme, applyAccent, saveSettings } from './theme.js';

let _onPageChange = null;

export function initNav({ onPageChange } = {}) {
  _onPageChange = onPageChange || null;F

  buildBottomNav();

  $$('.nav').forEach(b => b.onclick = () => nav(b.dataset.page));

  $$('#moreSheet [data-close-sheet]').forEach(el => el.onclick = closeMoreSheet);
}

export function nav(page) {
  if (page === 'more') {
    openMoreSheet();
    return;
  }
  $$('.page').forEach(x => x.classList.toggle('active', x.id === page));
  $$('.nav').forEach(x => x.classList.toggle('active', x.dataset.page === page));
  $$('.bottom-nav button').forEach(x => x.classList.toggle('active', x.dataset.page === page));
  $('#title').textContent = {
    dashboard:'Dashboard', workout:'Entrenamiento', progress:'Progreso',
    routines:'Rutinas', exercises:'Ejercicios'
  }[page] || 'Dashboard';

  // Ocultar botón "Registrar entrenamiento" del header excepto en Dashboard
  const quickStart = $('#quickStart');
  if (quickStart) quickStart.style.display = (page === 'dashboard') ? '' : 'none';

  // Scroll al tope del contenedor scrolleable (main)
  const main = document.querySelector('main');
  if (main) main.scrollTo({ top: 0, behavior: 'auto' });

  if (_onPageChange) _onPageChange(page);
  updateCalcFab();
}

export function currentPage() {
  const active = $('.page.active');
  return active ? active.id : 'dashboard';
}

export function updateCalcFab() {
  const fab = $('#calcFab');
  if (!fab) return;
  const onWorkout = $('#workout').classList.contains('active');
  fab.classList.toggle('visible', onWorkout);
}

function buildBottomNav() {
  if ($('.bottom-nav')) return;
  const items = [
    { page:'dashboard', ico:'⌂', label:'Inicio' },
    { page:'workout',   ico:'＋', label:'Entrenar' },
    { page:'progress', ico:'↗', label:'Progreso' },
    { page:'routines', ico:'▦', label:'Rutinas' },
    { page:'more',     ico:'⋮', label:'Más' }
  ];
  const bnav = document.createElement('nav');
  bnav.className = 'bottom-nav';
  bnav.innerHTML = items.map(i =>
    `<button data-page="${i.page}"><span class="ico">${i.ico}</span>${i.label}</button>`
  ).join('');
  document.body.appendChild(bnav);
  bnav.querySelectorAll('button').forEach(b => b.onclick = () => nav(b.dataset.page));
}

// =========================================================
// Sheet "Más"
// =========================================================
function openMoreSheet() {
  const sheet = $('#moreSheet');
  sheet.classList.remove('hidden');
  renderMoreMenu();
}
function closeMoreSheet() {
  $('#moreSheet').classList.add('hidden');
}
function renderMoreMenu() {
  $('#moreTitle').textContent = 'Más';
  $('#moreBody').innerHTML = `
    <div class="sheet-nav">
      <button class="sheet-item" data-more-action="history">
        <span class="si-ico">◷</span>
        <span class="si-label">Historial</span>
        <span class="si-chev">›</span>
      </button>
      <button class="sheet-item" data-more-action="exercises">
        <span class="si-ico">◇</span>
        <span class="si-label">Ejercicios</span>
        <span class="si-chev">›</span>
      </button>
      <button class="sheet-item" data-more-action="settings">
        <span class="si-ico">⚙</span>
        <span class="si-label">Ajustes</span>
        <span class="si-chev">›</span>
      </button>
      <button class="sheet-item" data-more-action="about">
        <span class="si-ico">ℹ</span>
        <span class="si-label">Acerca de</span>
        <span class="si-chev">›</span>
      </button>
    </div>`;

  $$('#moreBody [data-more-action]').forEach(b => {
    b.onclick = () => {
      const action = b.dataset.moreAction;
      if (action === 'history') {
        closeMoreSheet();
        // Lazy import para evitar dependencia circular
        import('../features/history.js').then(m => m.openHistoryDrawer('dashboard'));
      } else if (action === 'exercises') {
        closeMoreSheet();
        $$('.nav, .bottom-nav button').forEach(x => x.classList.remove('active'));
        nav('exercises');
      } else if (action === 'settings') {
        renderSettingsPanel();
      } else if (action === 'about') {
        renderAboutPanel();
      }
    };
  });
}

function renderSettingsPanel() {
  $('#moreTitle').textContent = 'Ajustes';
  $('#moreBody').innerHTML = `
    <div class="settings-section">
      <h3>Tema</h3>
      <div class="theme-options">
        <button class="theme-opt ${state.settings.theme === 'dark' ? 'active' : ''}" data-theme="dark">
          <span class="swatch"></span> Oscuro
        </button>
        <button class="theme-opt ${state.settings.theme === 'light' ? 'active' : ''}" data-theme="light">
          <span class="swatch"></span> Claro
        </button>
        <button class="theme-opt ${state.settings.theme === 'auto' ? 'active' : ''}" data-theme="auto">
          <span class="swatch"></span> Auto
        </button>
        <button class="theme-opt ${state.settings.theme === 'black' ? 'active' : ''}" data-theme="black">
          <span class="swatch"></span> Full black
        </button>
      </div>
    </div>

    <div class="settings-section">
      <h3>Color de acento</h3>
      <div class="settings-row">
        <div>
          <b>Color</b>
          <small>Elige el color principal de la app</small>
        </div>
        <div class="color-picker-row">
          <input type="color" id="accentPicker" value="${state.settings.accent}">
        </div>
      </div>
      <div class="settings-row">
        <div><b>Hex actual</b></div>
        <span class="hex" id="accentHex">${state.settings.accent}</span>
      </div>
    </div>

    <div class="settings-section">
      <h3>Unidades</h3>
      <div class="settings-row">
        <div>
          <b>Sistema</b>
          <small>Los datos se guardan siempre en kg</small>
        </div>
        <div class="units-toggle">
          <button class="${state.settings.units === 'kg' ? 'active' : ''}" data-units="kg">kg</button>
          <button class="${state.settings.units === 'lb' ? 'active' : ''}" data-units="lb">lb</button>
        </div>
      </div>
    </div>
  <div class="settings-section">
        <h3>Cuenta</h3>
        <div class="settings-row">
          <div>
            <b>Cerrar sesión</b>
            <small id="settingsEmail">—</small>
          </div>
          <button class="danger" id="settingsLogout">Salir</button>
        </div>
      </div>
    <button class="secondary" id="settingsBack" style="width:100%;margin-top:8px">← Volver</button>
  `;
  $('#settingsEmail').textContent = state.session?.user?.email || '—';
    $('#settingsLogout').onclick = async () => {
      const SB = await import('../../supabase-client.js');
      await SB.signOut();
    };
  
  $$('#moreBody [data-theme]').forEach(b => {
    b.onclick = async () => {
      state.settings.theme = b.dataset.theme;
      applyTheme(state.settings.theme);
      await saveSettings();
      $$('#moreBody [data-theme]').forEach(x => x.classList.toggle('active', x.dataset.theme === state.settings.theme));
    };
  });

  const picker = $('#accentPicker');
  const hexLbl = $('#accentHex');
  picker.oninput = () => {
    state.settings.accent = picker.value;
    hexLbl.textContent = picker.value;
    applyAccent(picker.value);
  };
  picker.onchange = async () => { await saveSettings(); };

  $$('#moreBody [data-units]').forEach(b => {
    b.onclick = async () => {
      state.settings.units = b.dataset.units;
      await saveSettings();
      $$('#moreBody [data-units]').forEach(x => x.classList.toggle('active', x.dataset.units === state.settings.units));
      if (_onPageChange) _onPageChange(currentPage(), { rerenderAll: true });
    };
  });

  $('#settingsBack').onclick = renderMoreMenu;
}

function renderAboutPanel() {
  $('#moreTitle').textContent = 'Acerca de';
  $('#moreBody').innerHTML = `
    <div class="about">
      <div class="about-logo">GYM<span>TRACK</span></div>
      <p class="muted" style="text-align:center">Control de entrenamiento personal</p>
      <div class="about-meta">
        <div><span>Versión</span><span>2.0.0</span></div>
        <div><span>Santiago Rojas Doza</span><span>rojasdozasantiago@gmail.com </span></div>
        <div><span>Deploy</span><span>Vercel</span></div>
      </div>
      <p class="muted" style="margin-top:20px;font-size:12px;text-align:center">
        Hecho para uso personal :)
      </p>
      <button class="secondary" id="aboutBack" style="width:100%;margin-top:16px">← Volver</button>
    </div>
  `;
  $('#aboutBack').onclick = renderMoreMenu;
}
