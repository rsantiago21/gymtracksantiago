// =========================================================
// js/core/pwa-install.js
// Pantalla de recomendación de instalación PWA.
// =========================================================
import { $ } from './utils.js';

const DISMISS_KEY = 'pwaInstallDismissedUntil';
const SEVEN_DAYS = 7 * 24 * 60 * 60 * 1000;

let deferredInstallPrompt = null;

// ---------------------------------------------------------
// Detección
// ---------------------------------------------------------
function isIOS() {
  return /iPad|iPhone|iPod/.test(navigator.userAgent) ||
    (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
}

function isStandalone() {
  return window.matchMedia('(display-mode: standalone)').matches ||
    (typeof navigator.standalone !== 'undefined' && navigator.standalone === true);
}

function isDismissed() {
  const until = localStorage.getItem(DISMISS_KEY);
  if (!until) return false;
  return Date.now() < Number(until);
}

function dismiss() {
  localStorage.setItem(DISMISS_KEY, String(Date.now() + SEVEN_DAYS));
}

// ---------------------------------------------------------
// Mostrar / ocultar pantalla
// ---------------------------------------------------------
function showScreen() {
  const screen = $('#pwaInstallScreen');
  if (!screen) return;

  if (isIOS()) {
    $('#pwaInstallIOS')?.classList.remove('hidden');
    $('#pwaInstallNative')?.classList.add('hidden');
  } else if (deferredInstallPrompt) {
    $('#pwaInstallIOS')?.classList.add('hidden');
    $('#pwaInstallNative')?.classList.remove('hidden');
  } else {
    return; // No hay forma de instalar
  }

  screen.classList.remove('hidden');
  // Ocultar auth y app mientras la pantalla está visible
  $('#auth')?.classList.add('hidden');
  const app = document.querySelector('.app');
  if (app) app.style.display = 'none';
}

function hideScreen() {
  $('#pwaInstallScreen')?.classList.add('hidden');
}

// ---------------------------------------------------------
// Init
// ---------------------------------------------------------
export function initPWAInstall() {
  // Capturar el prompt nativo (Android/Edge/Chrome)
  window.addEventListener('beforeinstallprompt', (e) => {
    e.preventDefault();
    deferredInstallPrompt = e;
    if (!isStandalone() && !isDismissed()) {
      showScreen();
    }
  });

  // Cuando se instala, ocultar
  window.addEventListener('appinstalled', () => {
    deferredInstallPrompt = null;
    hideScreen();
  });

  // Botón "Instalar app" (nativo)
  $('#pwaInstallBtn')?.addEventListener('click', async () => {
    if (!deferredInstallPrompt) return;
    deferredInstallPrompt.prompt();
    const { outcome } = await deferredInstallPrompt.userChoice;
    if (outcome === 'accepted') hideScreen();
    deferredInstallPrompt = null;
  });

  // "Seguir en el navegador"
  $('#pwaInstallSkip')?.addEventListener('click', () => {
    dismiss();
    hideScreen();
    window.dispatchEvent(new CustomEvent('pwa-install-dismissed'));
  });

  // Botón X
  $('#pwaInstallClose')?.addEventListener('click', () => {
    dismiss();
    hideScreen();
    window.dispatchEvent(new CustomEvent('pwa-install-dismissed'));
  });

  // Al arrancar, comprobar si hay que mostrar
  if (!isStandalone() && !isDismissed()) {
    if (isIOS()) {
      showScreen();
    } else if (deferredInstallPrompt) {
      showScreen();
    }
  }
}

// ---------------------------------------------------------
// ¿Está bloqueada la app por la pantalla de instalación?
// ---------------------------------------------------------
export function isInstallScreenVisible() {
  const screen = $('#pwaInstallScreen');
  return screen && !screen.classList.contains('hidden');
}
