// =========================================================
// js/features/rutas/weather.js
// Pronóstico de los próximos días en el inicio de una ruta.
// Servicio: Open-Meteo (sin cuenta ni clave, gratis para uso no comercial,
// datos CC BY 4.0: hay que mostrar el crédito). Solo se le manda el punto de
// inicio redondeado a ~1 km y la altura; nada de la ruta ni de la cuenta.
// =========================================================
const API = 'https://api.open-meteo.com/v1/forecast';
const KEY = 'gymtrack_rutas_clima';
const FRESH_MS = 60 * 60 * 1000;
const KEEP = 12;                    // lugares guardados
export const DAYS = 5;

function readAll() { try { return JSON.parse(localStorage.getItem(KEY) || '{}') || {}; } catch { return {}; } }
function writeOne(k, v) {
  try {
    const all = { ...readAll(), [k]: v };
    const keys = Object.keys(all).sort((a, b) => all[b].t - all[a].t).slice(0, KEEP);
    localStorage.setItem(KEY, JSON.stringify(Object.fromEntries(keys.map(x => [x, all[x]]))));
  } catch {}
}

// Días que todavía sirven (de hoy en adelante, con la hora de ese lugar).
function usable(entry) {
  if (!entry) return null;
  const today = new Date(Date.now() + entry.off * 1000).toISOString().slice(0, 10);
  const days = entry.days.filter(d => d.date >= today).map(d => ({ ...d, today: d.date === today }));
  return days.length ? { t: entry.t, days } : null;
}

// Devuelve { t, days: [{ date, today, code, max, min, rain }], old } o null.
export async function forecastFor(lat, lon, ele) {
  const la = lat.toFixed(2), lo = lon.toFixed(2);
  const el = ele != null && Number.isFinite(ele) ? Math.round(ele / 10) * 10 : null;
  const k = `${la},${lo},${el ?? ''}`;
  const saved = readAll()[k];
  if (saved && Date.now() - saved.t < FRESH_MS) { const u = usable(saved); if (u) return u; }
  const ctl = new AbortController();
  const timer = setTimeout(() => ctl.abort(), 8000);
  try {
    const q = new URLSearchParams({
      latitude: la, longitude: lo, ...(el != null ? { elevation: el } : {}),
      daily: 'weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max',
      timezone: 'auto', forecast_days: DAYS,
    });
    const r = await fetch(`${API}?${q}`, { signal: ctl.signal, credentials: 'omit', referrerPolicy: 'no-referrer' });
    if (!r.ok) throw new Error('clima ' + r.status);
    const j = await r.json();
    const D = j.daily;
    const num = v => Number.isFinite(v) ? v : null;
    const days = D.time.map((date, i) => ({
      date, code: num(D.weather_code?.[i]), max: num(D.temperature_2m_max?.[i]),
      min: num(D.temperature_2m_min?.[i]), rain: num(D.precipitation_probability_max?.[i]),
    })).filter(d => d.max != null && d.min != null);
    if (!days.length) throw new Error('clima vacío');
    const entry = { t: Date.now(), off: j.utc_offset_seconds || 0, days };
    writeOne(k, entry);
    return usable(entry);
  } catch {
    const u = usable(saved);          // sin señal: el último, con su hora
    return u ? { ...u, old: true } : null;
  } finally { clearTimeout(timer); }
}

// ---------- Íconos ----------
const CLOUD = '<path d="M7 18h10a4 4 0 00.6-7.96A6 6 0 006.2 11.1 3.5 3.5 0 007 18z"/>';
const CLOUD_UP = '<path d="M7 14.5h10a3.8 3.8 0 00.6-7.55A5.8 5.8 0 006.3 7.8 3.4 3.4 0 007 14.5z"/>';
const ICONS = {
  sol: '<g class="rt-wx-sun"><circle cx="12" cy="12" r="4.2"/><path d="M12 2.5v2.2M12 19.3v2.2M2.5 12h2.2M19.3 12h2.2M5.3 5.3l1.5 1.5M17.2 17.2l1.5 1.5M5.3 18.7l1.5-1.5M17.2 6.8l1.5-1.5"/></g>',
  parcial: '<g class="rt-wx-sun"><path d="M8.2 9.4a3.6 3.6 0 016.6-1.9M9.6 2.8l.4 1.6M4.3 6l1.4.9M16.4 4.2l-1.1 1.2M3.6 11.4l1.6-.2"/></g><path d="M8 19h9a3.6 3.6 0 00.5-7.16A5.3 5.3 0 007.4 12.9 3.1 3.1 0 008 19z"/>',
  nube: CLOUD,
  niebla: CLOUD_UP + '<path d="M5 18h14M8 21h8"/>',
  lluvia: CLOUD_UP + '<path class="rt-wx-drop" d="M8.5 17.5l-1 3M12.5 17.5l-1 3M16.5 17.5l-1 3"/>',
  tormenta: CLOUD_UP + '<path class="rt-wx-sun" d="M12.5 16l-2.2 3.2h3L11.2 22"/>',
  nieve: CLOUD_UP + '<path d="M8 18.5h.01M12 18.5h.01M16 18.5h.01M10 21.3h.01M14 21.3h.01"/>',
};
// Códigos WMO que usa Open-Meteo.
export function weatherKind(code) {
  if (code == null) return ['nube', ''];
  if (code <= 1) return ['sol', 'Despejado'];
  if (code === 2) return ['parcial', 'Parcialmente nublado'];
  if (code === 3) return ['nube', 'Nublado'];
  if (code <= 48) return ['niebla', 'Niebla'];
  if (code <= 57) return ['lluvia', 'Llovizna'];
  if (code <= 67) return ['lluvia', 'Lluvia'];
  if (code <= 77) return ['nieve', 'Nieve'];
  if (code <= 82) return ['lluvia', 'Aguaceros'];
  if (code <= 86) return ['nieve', 'Nieve'];
  return ['tormenta', 'Tormenta'];
}
export function weatherIcon(code) {
  const [k, label] = weatherKind(code);
  return `<svg viewBox="0 0 24 24" width="30" height="30" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" role="img" aria-label="${label}">${ICONS[k]}</svg>`;
}
export function dayName(d) {
  if (d.today) return 'Hoy';
  const n = new Date(d.date + 'T12:00:00').toLocaleDateString('es-CR', { weekday: 'short' }).replace('.', '');
  return n.charAt(0).toUpperCase() + n.slice(1);
}
