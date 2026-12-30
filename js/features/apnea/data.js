// =========================================================
// js/features/apnea/data.js
// Datos de apnea: récords, sesiones de tablas y ajustes.
//
// Se guardan en user_settings.settings.apnea (sin tablas nuevas en
// Supabase) y además en el teléfono, para no perder una sesión hecha sin
// señal. Al leer se juntan las dos copias por id.
// =========================================================
import { state } from '../../core/state.js';
import { normalizePrefs } from './tables.js';
import { normalizePlan, newestPlan } from './plan.js';

const LOCAL_PREFIX = 'gymtrack_apnea_v1_';
const MAX_ITEMS = 400;

function localKey() {
  return LOCAL_PREFIX + (state.session?.user?.id || 'local');
}

function emptyData() {
  return { prefs: normalizePrefs(), plan: normalizePlan(), records: [], sessions: [], deleted: [] };
}

function readLocal() {
  try { return JSON.parse(localStorage.getItem(localKey()) || 'null'); }
  catch { return null; }
}

function writeLocal(data) {
  try { localStorage.setItem(localKey(), JSON.stringify(data)); } catch {}
}

function mergeById(a = [], b = [], deleted) {
  const map = new Map();
  [...a, ...b].forEach(x => { if (x && x.id && !deleted.has(x.id)) map.set(x.id, { ...map.get(x.id), ...x }); });
  return [...map.values()]
    .sort((x, y) => new Date(x.date) - new Date(y.date))
    .slice(-MAX_ITEMS);
}

export function getApnea() {
  const remote = state.settings.apnea || {};
  const local = readLocal() || {};
  const deleted = new Set([...(remote.deleted || []), ...(local.deleted || [])]);
  return {
    prefs: normalizePrefs({ ...(remote.prefs || {}), ...(local.prefs || {}) }),
    plan: newestPlan(remote.plan, local.plan),
    records: mergeById(remote.records, local.records, deleted),
    sessions: mergeById(remote.sessions, local.sessions, deleted),
    deleted: [...deleted].slice(-MAX_ITEMS)
  };
}

// Guarda los datos de apnea completos (lo usan los datos de prueba).
export async function saveApnea(data) { return persist(data); }

async function persist(data) {
  writeLocal(data);
  state.settings.apnea = data;
  try {
    const { saveSettings, saveLocalSettings } = await import('../../core/theme.js');
    saveLocalSettings();
    await saveSettings();
  } catch (e) { console.warn('No se pudo guardar apnea', e); }
}

const newId = () => 'ap_' + Date.now().toString(36) + Math.random().toString(36).slice(2, 7);

export async function addRecord({ sec, contraction = null, manual = false, date = new Date().toISOString() }) {
  const data = getApnea();
  const rec = { id: newId(), date, sec: Math.round(sec), contraction: contraction != null ? Math.round(contraction) : null, manual };
  data.records.push(rec);
  await persist(data);
  return rec;
}

export async function addSession(session) {
  const data = getApnea();
  const s = { id: newId(), date: new Date().toISOString(), ...session };
  data.sessions.push(s);
  await persist(data);
  return s;
}

export async function deleteItem(id) {
  const data = getApnea();
  data.records = data.records.filter(r => r.id !== id);
  data.sessions = data.sessions.filter(r => r.id !== id);
  data.deleted.push(id);
  await persist(data);
}

export async function savePrefs(prefs) {
  const data = getApnea();
  data.prefs = normalizePrefs({ ...data.prefs, ...prefs });
  await persist(data);
  return data.prefs;
}

// Días de la semana para hacer apnea. Lista vacía = sin plan.
export async function savePlanDays(days) {
  const data = getApnea();
  data.plan = normalizePlan({ days, at: Date.now() });
  await persist(data);
  return data.plan;
}

// Récord que usan las tablas: el mejor de los últimos 60 días (o el
// último registrado si no hay ninguno reciente).
export function currentRecord(data = getApnea()) {
  const recs = data.records;
  if (!recs.length) return null;
  const since = Date.now() - 60 * 86400000;
  const recent = recs.filter(r => new Date(r.date).getTime() >= since);
  const pool = recent.length ? recent : [recs[recs.length - 1]];
  return pool.reduce((best, r) => (r.sec > best.sec ? r : best), pool[0]);
}

export function bestRecord(data = getApnea()) {
  return data.records.reduce((best, r) => (!best || r.sec > best.sec ? r : best), null);
}
