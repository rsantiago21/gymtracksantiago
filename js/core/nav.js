// =========================================================
// js/core/nav.js
// Navegación de páginas + bottom nav + sheet "Más".
// =========================================================
import { icon } from './icons.js';
import { $, $$, esc } from './utils.js';
import { state } from './state.js';
import { applyTheme, applyAccent, saveSettings } from './theme.js';
import { renderAccentTiles } from './accent-tiles.js';
import { modal } from './ui.js';
import { webOrigin, IS_NATIVE } from './native.js';
import { voiceOn, voiceWho, setVoiceWho } from './voice.js';

let _onPageChange = null;

export function initNav({ onPageChange } = {}) {
  _onPageChange = onPageChange || null;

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
    // Guardar pestaña si hay entreno activo
  if (page !== 'dashboard' && page !== 'workout' && page !== 'progress' && page !== 'routines') {
    // no guardar más (Más, etc.)
  } else {
    if (page === 'workout' && document.querySelectorAll('#exerciseLog .exercise-card').length > 0) {
      localStorage.setItem('gymtrack_lastPage', 'workout');
    } else {
      localStorage.setItem('gymtrack_lastPage', 'dashboard');
    }
  }
  $('#title').textContent = {
    dashboard:'Inicio', workout:'Entrenamiento', progress:'Progreso',
    routines:'Rutinas', exercises:'Ejercicios'
  }[page] || 'Inicio';

  const quickStart = $('#quickStart');
  if (quickStart) quickStart.style.display = (page === 'dashboard') ? '' : 'none';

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
    { page:'dashboard', ico:icon('home', 24), label:'Inicio' },
    { page:'workout',   ico:icon('plus', 24), label:'Entrenar' },
    { page:'progress', ico:icon('trend', 24), label:'Progreso' },
    { page:'routines', ico:icon('grid', 24), label:'Rutinas' },
    { page:'more',     ico:icon('dots', 24), label:'Más' }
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

function isAdmin() {
  const myId = state.session?.user?.id;
  if (!myId) return false;
  return (state.db.adminUsers || []).some(a => a.user_id === myId);
}

// Íconos de línea (sin emojis) para el menú «Más»
const MORE_ICONS = {
  clock: '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
  list: '<path d="M9 6h11M9 12h11M9 18h11"/><circle cx="4.5" cy="6" r="1"/><circle cx="4.5" cy="12" r="1"/><circle cx="4.5" cy="18" r="1"/>',
  user: '<circle cx="12" cy="8" r="4"/><path d="M4 21c1.5-4 4.5-6 8-6s6.5 2 8 6"/>',
  gear: '<circle cx="12" cy="12" r="3"/><path d="M12 2v3M12 19v3M4.2 4.2l2.1 2.1M17.7 17.7l2.1 2.1M2 12h3M19 12h3M4.2 19.8l2.1-2.1M17.7 6.3l2.1-2.1"/>',
  key: '<circle cx="8" cy="15" r="4"/><path d="M11 12l9-9M17 6l3 3M15 8l2 2"/>',
  info: '<circle cx="12" cy="12" r="9"/><path d="M12 11v6M12 7.5v.5"/>',
};
function moreIcon(name) {
  return `<svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${MORE_ICONS[name]}</svg>`;
}

function renderMoreMenu() {
  $('#moreTitle').textContent = 'Más';
  const adminItem = isAdmin()
    ? `<button class="sheet-item" data-more-action="admin">
         <span class="si-ico">${moreIcon('key')}</span>
         <span class="si-label">Admin</span>
         <span class="si-chev">›</span>
       </button>`
    : '';
  $('#moreBody').innerHTML = `
    <div class="sheet-nav">
      <button class="sheet-item" data-more-action="history">
        <span class="si-ico">${moreIcon('clock')}</span>
        <span class="si-label">Historial</span>
        <span class="si-chev">›</span>
      </button>
      <button class="sheet-item" data-more-action="exercises">
        <span class="si-ico">${moreIcon('list')}</span>
        <span class="si-label">Ejercicios</span>
        <span class="si-chev">›</span>
      </button>
      <button class="sheet-item" data-more-action="profile">
        <span class="si-ico">${moreIcon('user')}</span>
        <span class="si-label">Perfil</span>
        <span class="si-chev">›</span>
      </button>
      <button class="sheet-item" data-more-action="settings">
        <span class="si-ico">${moreIcon('gear')}</span>
        <span class="si-label">Ajustes</span>
        <span class="si-chev">›</span>
      </button>
      ${adminItem}
      <button class="sheet-item" data-more-action="about">
        <span class="si-ico">${moreIcon('info')}</span>
        <span class="si-label">Acerca de</span>
        <span class="si-chev">›</span>
      </button>
    </div>`;

  $$('#moreBody [data-more-action]').forEach(b => {
    b.onclick = () => {
      const action = b.dataset.moreAction;
      if (action === 'history') {
        closeMoreSheet();
        import('../features/history.js').then(m => m.openHistoryDrawer('dashboard'));
      } else if (action === 'exercises') {
        closeMoreSheet();
        $$('.nav, .bottom-nav button').forEach(x => x.classList.remove('active'));
        nav('exercises');
      } else if (action === 'profile') {
        closeMoreSheet();
        import('../features/progress/profile.js').then(m => m.openProfileModal());
      } else if (action === 'settings') {
        renderSettingsPanel();
      } else if (action === 'admin') {
        renderAdminPanel();
      } else if (action === 'about') {
        renderAboutPanel();
      }
    };
  });
}

// =========================================================
// Panel Ajustes
// =========================================================
function renderSettingsPanel() {
  $('#moreTitle').textContent = 'Ajustes';
  $('#moreBody').innerHTML = `
    <div class="settings-section">
      <h3>Tema</h3>
      <div class="theme-options">
        <button class="theme-opt ${state.settings.theme === 'dark' ? 'active' : ''}" data-theme-opt="dark">
          <span class="swatch"></span> Oscuro
        </button>
        <button class="theme-opt ${state.settings.theme === 'light' ? 'active' : ''}" data-theme-opt="light">
          <span class="swatch"></span> Claro
        </button>
        <button class="theme-opt ${state.settings.theme === 'auto' ? 'active' : ''}" data-theme-opt="auto">
          <span class="swatch"></span> Auto
        </button>
        <button class="theme-opt ${state.settings.theme === 'black' ? 'active' : ''}" data-theme-opt="black">
          <span class="swatch"></span> Full black
        </button>
      </div>
    </div>

    <div class="settings-section">
      <h3>Color de acento</h3>
      <div class="accent-tiles" id="accentTiles"></div>
      <div class="settings-row">
        <div><b>Otro color</b></div>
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
      <h3>Ayuda</h3>
      <div class="settings-row">
        <div><b>Tutorial</b><small>Te muestra dónde está cada botón, con voz</small></div>
        <button type="button" class="secondary" id="replayTour">Ver tutorial</button>
      </div>
    </div>

    <div class="settings-section">
      <h3>Durante el entreno</h3>
      <label class="settings-switch"><span><b>Mantener pantalla encendida</b></span><input type="checkbox" role="switch" data-wpref="awake"></label>
      <label class="settings-switch"><span><b>Voz</b><small>En el descanso, la apnea, correr y el tutorial. Apagada: quedan los pitidos y la vibración</small></span><input type="checkbox" role="switch" data-wpref="voice"></label>
      <div class="settings-row" id="voiceWhoRow" hidden>
        <div><b>Quién habla</b><small>Voces hechas con IA. Tocá una para oírla</small></div>
        <div class="units-toggle"><button type="button" data-who="mujer">Mujer</button><button type="button" data-who="hombre">Hombre</button></div>
      </div>
      <label class="settings-switch"><span><b>Sonido continuo con pantalla bloqueada</b><small>Para descanso y apnea. Más exacto que la notificación, pero pausa tu música y puede cortar una llamada</small></span><input type="checkbox" role="switch" data-wpref="lockAlarm"></label>
      <label class="settings-switch"><span><b>Aviso de entreno en curso</b><small>Notificación al salir de la app y número en el ícono</small></span><input type="checkbox" role="switch" data-wpref="activeNotice"></label>
    </div>

    <div class="settings-section">
      <h3>Rutas</h3>
      <label class="settings-switch"><span><b>Crédito en el video</b><small>También en la imagen. Apagado: al compartir se copia, para pegarlo en el texto de tu publicación</small></span><input type="checkbox" role="switch" id="routeCredit"></label>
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

    <div id="backupSection"></div>

    <div class="settings-section">
      <h3>Cuenta</h3>
      <div class="settings-row" style="flex-direction:column;align-items:stretch;gap:12px">
        <div style="text-align:center;padding:6px 0">
          <b style="font-size:14px">${esc(state.session?.user?.email || '—')}</b>
        </div>
        <div style="display:flex;gap:10px">
          <button class="secondary" id="changePasswordBtn" style="flex:1">Cambiar contraseña</button>
          <button class="danger" id="logoutBtnSettings" style="flex:1;min-height:44px;background:var(--panel2);border:1px solid var(--line);color:var(--danger);border-radius:8px;font-weight:700">Salir</button>
        </div>
      </div>
    </div>

    <button class="secondary" id="settingsBack" style="width:100%;margin-top:8px">${icon('back', 18)} Volver</button>
  `;

  // Tema. Los botones usan data-theme-opt: con data-theme tomaban los colores de
  // ESE tema y su texto no se veía sobre el tema puesto.
  $$('#moreBody [data-theme-opt]').forEach(b => {
    b.onclick = async () => {
      state.settings.theme = b.dataset.themeOpt;
      applyTheme(state.settings.theme);
      showAccent();
      await saveSettings();
      $$('#moreBody [data-theme-opt]').forEach(x => x.classList.toggle('active', x.dataset.themeOpt === state.settings.theme));
    };
  });

  // Color de acento
  const picker = $('#accentPicker');
  const hexLbl = $('#accentHex');
  const tiles = $('#accentTiles');
  const showAccent = () => {
    hexLbl.textContent = state.settings.accent;
    renderAccentTiles(tiles, state.settings.accent);
  };
  showAccent();
  window.addEventListener('gymtrack:theme', function again() {
    if (tiles.isConnected) showAccent();
    else window.removeEventListener('gymtrack:theme', again);
  });
  // Colores listos: un toque (los cuadritos se rehacen al cambiar de tema)
  tiles.onclick = async (e) => {
    const hex = e.target.closest('[data-accent]')?.dataset.accent;
    if (!hex) return;
    state.settings.accent = hex;
    picker.value = hex;
    applyAccent(hex);
    showAccent();
    await saveSettings();
  };
  picker.oninput = () => {
    state.settings.accent = picker.value;
    applyAccent(picker.value);
    showAccent();
  };
  picker.onchange = async () => { await saveSettings(); };

  // Unidades
  $$('#moreBody [data-units]').forEach(b => {
    b.onclick = async () => {
      state.settings.units = b.dataset.units;
      await saveSettings();
      $$('#moreBody [data-units]').forEach(x => x.classList.toggle('active', x.dataset.units === state.settings.units));
      if (_onPageChange) _onPageChange(currentPage(), { rerenderAll: true });
    };
  });

  // Durante el entreno (pantalla encendida, aviso bloqueado, aviso en curso)
  import('../features/workout/gym-dock.js').then(m => {
    const prefs = m.workoutPrefs();
    $$('#moreBody [data-wpref]').forEach(inp => {
      inp.checked = !!prefs[inp.dataset.wpref];
      inp.onchange = () => { m.setWorkoutPref(inp.dataset.wpref, inp.checked); paintWho(); };
    });
  });
  // Mujer u hombre. En la app de iPhone vieja (ios/) habla la voz del teléfono.
  const paintWho = () => {
    const row = $('#voiceWhoRow');
    if (!row) return;
    row.hidden = IS_NATIVE || !voiceOn();
    row.querySelectorAll('[data-who]').forEach(b => {
      b.classList.toggle('active', b.dataset.who === voiceWho());
      b.setAttribute('aria-pressed', String(b.dataset.who === voiceWho()));
      b.onclick = () => { setVoiceWho(b.dataset.who); paintWho(); };
    });
  };
  paintWho();

  // Copia de seguridad de lo que vive solo en este teléfono
  import('../features/backup.js').then(m => {
    const box = $('#backupSection');
    if (!box) return;
    box.innerHTML = m.backupSectionHtml();
    m.bindBackup();
  });

  // Rutas: crédito del satélite en lo que se comparte
  import('../features/rutas/geo.js').then(m => {
    const inp = $('#routeCredit');
    if (!inp) return;
    inp.checked = m.creditOn();
    inp.onchange = () => m.setCreditOn(inp.checked);
  });

  // Cambiar contraseña
  $('#changePasswordBtn').onclick = () => openChangePasswordModal();

  // Cerrar sesión (con confirmación)
  $('#logoutBtnSettings').onclick = () => openLogoutConfirmModal();

  // Volver
  $('#settingsBack').onclick = renderMoreMenu;
  $('#replayTour')?.addEventListener('click', () => {
    import('../features/tour.js').then(m => m.startTour()).catch(() => {});
  });
}

// =========================================================
// Modal: cambiar contraseña
// El cambio se hace por correo: mandamos el enlace de Supabase al
// correo de la cuenta y la nueva contraseña se pone en
// reset-password.html (la misma página de "¿Olvidaste tu contraseña?").
// Así nadie con el teléfono desbloqueado puede cambiarla sin el correo.
// =========================================================
function openChangePasswordModal() {
  const email = state.session?.user?.email || '';
  modal(
    'Cambiar contraseña',
    `<div class="form">
       <p style="margin:0">Te mandamos un enlace a tu correo para poner la contraseña nueva.</p>
       <p style="margin:0;text-align:center"><b>${esc(email || '—')}</b></p>

       <p id="cpMsg" class="muted" style="min-height:16px;margin:0;font-size:12px"></p>

       <button class="primary" id="cpSend">Enviar enlace</button>
     </div>`,
    () => {
      const btn = $('#cpSend');
      btn.onclick = async () => {
        const msg = $('#cpMsg');
        msg.textContent = '';
        msg.style.color = '';

        if (!email) {
          msg.textContent = 'No hay sesión activa';
          msg.style.color = 'var(--danger)';
          return;
        }
        if (typeof navigator !== 'undefined' && navigator.onLine === false) {
          msg.textContent = 'Sin señal. Intenta de nuevo cuando tengas conexión.';
          msg.style.color = 'var(--danger)';
          return;
        }

        btn.disabled = true;
        btn.textContent = 'Enviando…';
        try {
          const SB = await import('../../supabase-client.js');
          const { error } = await SB.supabase.auth.resetPasswordForEmail(email, {
            redirectTo: webOrigin() + '/reset-password.html'
          });
          if (error) throw error;

          msg.textContent = 'Listo. Revisa tu correo (y la carpeta de spam) y abre el enlace para poner la contraseña nueva.';
          msg.style.color = 'var(--green)';
          btn.textContent = 'Enlace enviado';
        } catch (e) {
          const tooMany = e?.status === 429 || /rate limit|seconds/i.test(e?.message || '');
          msg.textContent = tooMany
            ? 'Ya te mandamos un enlace hace poco. Espera un minuto e intenta de nuevo.'
            : 'Error: ' + (e?.message || e);
          msg.style.color = 'var(--danger)';
          btn.disabled = false;
          btn.textContent = 'Enviar enlace';
        }
      };
    }
  );
}

// =========================================================
// Modal: confirmar cierre de sesión
// =========================================================
function openLogoutConfirmModal() {
  modal(
    'Cerrar sesión',
    `<div class="form">
       <p class="muted" style="text-align:center;margin:0 0 8px">¿Seguro que quieres cerrar sesión?</p>
       <button class="danger" id="logoutConfirm" style="min-height:44px;background:var(--danger);color:#fff;border-radius:8px;font-weight:700;border:0">Cerrar sesión</button>
     </div>`,
    () => {
      $('#logoutConfirm').onclick = async () => {
        const SB = await import('../../supabase-client.js');
        await SB.signOut();
      };
    }
  );
}

// =========================================================
// Panel Admin
// =========================================================
function renderAdminPanel() {
  $('#moreTitle').textContent = 'Admin';
  $('#moreBody').innerHTML = `
    <div class="settings-section">
      <h3>Datos de prueba</h3>
      <div class="settings-row" style="flex-direction:column;align-items:stretch;gap:10px">
        <p class="muted" style="margin:0;font-size:12px">
          Llena tu cuenta con unos 4 meses de entrenos (empuje, jalón y pierna), peso corporal,
          medidas, perfil, rutinas con plan por ciclos y apnea, para revisar todas las pantallas.
          Solo toca tu cuenta y se borra sin tocar lo demás.
        </p>
        <p id="testDataInfo" class="muted" style="margin:0;font-size:12px"></p>
        <button class="primary" id="testDataLoad" style="min-height:44px">Cargar datos de prueba</button>
        <button class="secondary" id="testDataClear" style="min-height:44px">Borrar datos de prueba</button>
        <p id="testDataMsg" class="muted" style="min-height:16px;margin:0;font-size:12px"></p>
      </div>
    </div>
  `;
  initTestDataButtons();
}

// Botones de Datos de prueba (Admin)
async function initTestDataButtons() {
  const TD = await import('../features/test-data.js');
  const info = $('#testDataInfo'), msg = $('#testDataMsg');
  const loadBtn = $('#testDataLoad'), clearBtn = $('#testDataClear');
  if (!info || !loadBtn) return;
  const showInfo = () => {
    const i = TD.testDataInfo();
    info.textContent = i.exists
      ? `Hay datos de prueba cargados${i.createdAt ? ' desde el ' + new Date(i.createdAt).toLocaleDateString('es-CR') : ''}: ${i.workouts} entrenos.`
      : 'No hay datos de prueba cargados.';
    clearBtn.disabled = !i.exists;
  };
  showInfo();
  const busy = (on, text = '') => {
    loadBtn.disabled = on; clearBtn.disabled = on;
    msg.style.color = '';
    msg.textContent = text;
  };
  const done = () => window.dispatchEvent(new CustomEvent('gymtrack:data-changed'));

  loadBtn.onclick = async () => {
    const i = TD.testDataInfo();
    if (i.exists) {
      if (!confirm('Ya hay datos de prueba. ¿Borrarlos y crear unos nuevos?')) return;
    } else if (!confirm('Se van a crear unos 4 meses de entrenos y registros de prueba en TU cuenta. ¿Seguir?')) return;
    try {
      busy(true, 'Preparando…');
      if (i.exists) await TD.clearTestData(t => busy(true, 'Borrando ' + t));
      const r = await TD.loadTestData(t => busy(true, 'Guardando ' + t));
      done();
      busy(false);
      msg.style.color = 'var(--green)';
      msg.textContent = `Listo: ${r.workouts} entrenos, ${r.bodyweight} pesos, ${r.measurements} medidas, ${r.routines} rutinas y ${r.apnea} registros de apnea.`;
    } catch (e) {
      console.error(e);
      busy(false);
      msg.style.color = 'var(--danger)';
      msg.textContent = 'Error: ' + e.message + ' (lo que alcanzó a crearse se borra con "Borrar datos de prueba").';
      done();
    }
    setTimeout(showInfo, 1500);
  };

  clearBtn.onclick = async () => {
    if (!confirm('¿Borrar todos los datos de prueba? Lo demás no se toca.')) return;
    try {
      busy(true, 'Borrando…');
      const r = await TD.clearTestData(t => busy(true, 'Borrando ' + t));
      done();
      busy(false);
      msg.style.color = 'var(--green)';
      msg.textContent = `Borrado: ${r.workouts} entrenos, ${r.routines} rutinas y ${r.apnea} registros de apnea, más pesos y medidas de prueba.`;
    } catch (e) {
      console.error(e);
      busy(false);
      msg.style.color = 'var(--danger)';
      msg.textContent = 'Error: ' + e.message;
    }
    setTimeout(showInfo, 1500);
  };
}

// =========================================================
// Panel Acerca de
// =========================================================
function renderAboutPanel() {
  $('#moreTitle').textContent = 'Acerca de';
  $('#moreBody').innerHTML = `
    <div class="about">
      <div class="about-logo">GYM<span>TRACK</span></div>
      <p class="muted" style="text-align:center">Control de entrenamiento personal</p>
      <div class="about-meta">
        <div><span>Versión</span><span>2.0</span></div>
        <div><span>Santiago Rojas Doza</span><span>rojasdozasantiago@gmail.com</span></div>
        <div><span>Deploy</span><span>Vercel</span></div>
      </div>
      <p class="muted" style="margin-top:20px;font-size:12px;text-align:center">
        Hecho para uso personal :)
      </p>
      <button class="secondary" id="aboutBack" style="width:100%;margin-top:16px">${icon('back', 18)} Volver</button>
    </div>
  `;
  $('#aboutBack').onclick = renderMoreMenu;
}
