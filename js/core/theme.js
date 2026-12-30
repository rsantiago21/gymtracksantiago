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
  // El acento se ajusta al fondo de cada tema (un acento blanco no se ve en claro).
  if (state.settings?.accent) applyAccent(state.settings.accent);
}

// --- Contraste (WCAG) para que el acento siempre se lea sobre el fondo ---
const THEME_BG = { light: '#f2f4f7', dark: '#0e1116', black: '#000000' };
const THEME_TEXT = { light: '#0b0d10', dark: '#f2f4f7', black: '#f2f4f7' };
function rgbOf(hex) {
  const h = String(hex || '').replace('#', '');
  const f = h.length === 3 ? h.split('').map(c => c + c).join('') : h;
  return [0, 2, 4].map(i => parseInt(f.slice(i, i + 2), 16) || 0);
}
function hexOf([r, g, b]) {
  return '#' + [r, g, b].map(v => Math.round(Math.max(0, Math.min(255, v))).toString(16).padStart(2, '0')).join('');
}
function lum(rgb) {
  const [r, g, b] = rgb.map(v => { v /= 255; return v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4; });
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}
function contrast(a, b) {
  const [x, y] = [lum(a), lum(b)].sort((p, q) => q - p);
  return (x + 0.05) / (y + 0.05);
}
// Devuelve el acento tal cual si se lee bien sobre el fondo del tema; si no,
// lo oscurece (tema claro) o aclara (oscuro) manteniendo el tono. Un acento
// sin color (blanco, gris, negro) pasa a ser el color del texto.
export function readableAccent(hex, theme) {
  const bg = rgbOf(THEME_BG[theme] || THEME_BG.dark);
  const rgb = rgbOf(hex);
  const MIN = 3.6;
  if (contrast(rgb, bg) >= MIN) return hex;
  const max = Math.max(...rgb), min = Math.min(...rgb);
  const sat = max ? (max - min) / max : 0;
  if (sat < 0.25) return THEME_TEXT[theme] || THEME_TEXT.dark;
  const toward = theme === 'light' ? [0, 0, 0] : [255, 255, 255];
  for (let t = 0.05; t <= 1; t += 0.05) {
    const mix = rgb.map((v, i) => v + (toward[i] - v) * t);
    if (contrast(mix, bg) >= MIN) return hexOf(mix);
  }
  return THEME_TEXT[theme] || THEME_TEXT.dark;
}

// Los tres colores que salen de un acento en un tema: el acento ya legible,
// el texto que va encima y el de la silueta.
export function accentColors(hex, theme) {
  const accent = readableAccent(hex, theme);
  // Texto sobre botones de acento: oscuro si el acento es claro.
  const contrastTxt = lum(rgbOf(accent)) > 0.4 ? '#101500' : '#ffffff';
  // Color de la silueta: con un acento blanco, gris o negro la mezcla con el
  // gris de la silueta casi no se nota y todo parece gris. En ese caso se usa
  // un naranja fijo. Y si el color casi no se ve sobre este tema (uno oscuro en
  // Full black, uno claro en Claro), se usa la versión legible.
  const [r, g, b] = rgbOf(hex);
  const max = Math.max(r, g, b), min = Math.min(r, g, b);
  const sat = max ? (max - min) / max : 0;
  const seen = contrast([r, g, b], rgbOf(THEME_BG[theme] || THEME_BG.dark)) >= 2;
  return { accent, contrast: contrastTxt, heat: sat < 0.25 ? '#ff7a1a' : seen ? hex : accent };
}

export function applyAccent(hex) {
  const theme = document.documentElement.dataset.theme || resolveTheme(state.settings?.theme || 'dark');
  const c = accentColors(hex, theme);
  const st = document.documentElement.style;
  st.setProperty('--accent', c.accent);
  st.setProperty('--accent-contrast', c.contrast);
  st.setProperty('--heat-color', c.heat);
}
export function applyAllSettings() {
  applyTheme(state.settings.theme);
  applyAccent(state.settings.accent);
}

window.matchMedia('(prefers-color-scheme: dark)').addEventListener('change', () => {
  if (state.settings.theme !== 'auto') return;
  applyTheme('auto');
  window.dispatchEvent(new CustomEvent('gymtrack:theme')); // Ajustes abierto: cambia sus colores listos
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
  // Copia en el teléfono siempre: así el color elegido sale al abrir la app
  // aunque la nube tarde.
  try { saveLocalSettings(); } catch {}
  if (USE_SUPABASE) {
    try { await SB.upsertUserSettings(state.settings); }
    catch (e) { console.warn('No se pudo guardar settings', e); }
  } else {
    saveLocalSettings();
  }
}