// =========================================================
// js/core/theme.js
// Tema, acento, unidades y persistencia de settings.
// =========================================================
import { state } from './state.js';
import { USE_SUPABASE } from '../../config.js';
import * as SB from '../../supabase-client.js';

const SETTINGS_KEY = 'gymtrack_settings_v1';

// =========================================================
// Aplicar tema + acento
// =========================================================
export function resolveTheme(theme) {
  if (theme !== 'auto') return theme;
  return window.matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light';
}
export function applyTheme(theme) {
  const resolved = resolveTheme(theme);
  document.documentElement.dataset.theme = resolved;
  const meta = document.querySelector('meta[name="theme-color"]');
  if (meta) {
    const bg = getComputedStyle(document.documentElement).getPropertyValue('--bg').trim();
    if (bg) meta.setAttribute('content', bg);
  }
}
export function applyAccent(hex) {
  document.documentElement.style.setProperty('--accent', hex);
  // Aproximar contraste (texto oscuro si accent es claro)
  const r = parseInt(hex.slice(1,3),16);
  const g = parseInt(hex.slice(3,5),16);
  const b = parseInt(hex.slice(5,7),16);
  const luminance = (0.299*r + 0.587*g + 0.114*b) / 255;
  const contrast = luminance > 0.5 ? '#101500' : '#ffffff';
  document.documentElement.style.setProperty('--accent-contrast', contrast);
  // Color de la silueta: con un acento blanco, gris o negro la mezcla con el
  // gris de la silueta casi no se nota y todo parece gris. En ese caso se usa
  // un naranja fijo.
  const max = Math.max(r, g, b), min = Math.min(r, g, b);
  const sat = max ? (max - min) / max : 0;
  document.documentElement.style.setProperty('--heat-color', sat < 0.25 ? '#ff7a1a' : hex);
}
export function applyAllSettings() {
  applyTheme(state.settings.theme);
  applyAccent(state.settings.accent);
}

window.matchMedia('(prefers-color-scheme: dark)').addEventListener('change', () => {
  if (state.settings.theme === 'auto') applyTheme('auto');
});

// =========================================================
// Persistencia local de settings
// =========================================================
export function loadLocalSettings() {
  try {
    const raw = JSON.parse(localStorage.getItem(SETTINGS_KEY) || 'null');
    return raw ? { ...state.settings, ...raw } : { ...state.settings };
  } catch { return { ...state.settings }; }
}
export function saveLocalSettings() {
  localStorage.setItem(SETTINGS_KEY, JSON.stringify(state.settings));
}

export async function saveSettings() {
  if (USE_SUPABASE) {
    try { await SB.upsertUserSettings(state.settings); }
    catch (e) { console.warn('No se pudo guardar settings', e); }
  } else {
    saveLocalSettings();
  }
}