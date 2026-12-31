// =========================================================
// js/features/rutas/sync.js
// Copia las rutas a Supabase (tabla routes + GPX en Storage "rutas").
// Si falta correr sql/2026-12-29-rutas.sql, todo sigue en el teléfono.
// =========================================================
import { USE_SUPABASE } from '../../../config.js';
import { state } from '../../core/state.js';
import { buildGpx, parseGpx } from './gpx.js';
import { routeStats, bounds, simplify } from './geo.js';
import { saveRoute, getRoute, getPhoto, savePhoto } from './store.js';

let _sb = null;
async function sb() {
  if (!USE_SUPABASE) return null;
  if (!_sb) _sb = (await import('../../../supabase-client.js')).supabase;
  return _sb;
}
function uid() { return state.session?.user?.id || null; }

// Estado para mostrar en pantalla: 'off' | 'ok' | 'missing' | 'offline' | 'error'
export const syncState = { status: 'off', message: '' };

function explain(error) {
  const msg = String(error?.message || error || '');
  const code = error?.code || '';
  if (code === '42P01' || code === 'PGRST205' || /routes.*(does not exist|not find)|Bucket not found/i.test(msg)) {
    syncState.status = 'missing';
    syncState.message = 'Falta correr sql/2026-12-29-rutas.sql en Supabase. Mientras tanto, las rutas quedan en este teléfono.';
  } else if (!navigator.onLine || /fetch|network|Load failed/i.test(msg)) {
    syncState.status = 'offline';
    syncState.message = 'Sin conexión: se copian a tu cuenta cuando vuelva la señal.';
  } else {
    syncState.status = 'error';
    syncState.message = 'No se pudo copiar a tu cuenta: ' + msg;
  }
}

export function toRow(route) {
  const st = route.stats || routeStats(route.segments);
  const flat = route.segments.flat();
  return {
    id: route.id,
    user_id: uid(),
    name: (route.name || 'Ruta').slice(0, 120),
    sport: route.sport || 'senderismo',
    source: route.source === 'imported' ? 'imported' : 'recorded',
    started_at: route.startedAt ? new Date(route.startedAt).toISOString() : null,
    distance_m: Math.round(st.distance * 10) / 10,
    moving_s: Math.round(st.movingTime),
    total_s: Math.round(st.totalTime),
    gain_m: Math.round(st.gain * 10) / 10,
    loss_m: Math.round(st.loss * 10) / 10,
    bbox: bounds(route.segments, route.waypoints),
    preview: simplify(flat, 8).map(p => [+p[1].toFixed(6), +p[0].toFixed(6)]),
    waypoints: (route.waypoints || []).map(w => ({
      id: w.id, lat: w.lat, lon: w.lon, ele: w.ele ?? null, time: w.time ?? null,
      name: w.name || '', desc: w.desc || '', type: w.type || 'otro', photo: !!w.photo
    })),
    gpx_path: `${uid()}/${route.id}.gpx`,
    updated_at: new Date().toISOString(),
  };
}

// Sube una ruta. Devuelve true si quedó en la cuenta.
export async function pushRoute(route) {
  const client = await sb();
  if (!client || !uid()) return false;
  // Con solo la línea simplificada no se sube: borraría el archivo completo.
  if (route.light) return false;
  try {
    const row = toRow(route);
    const file = new Blob([buildGpx(route, { photos: true })], { type: 'application/gpx+xml' });
    const up = await client.storage.from('rutas').upload(row.gpx_path, file, { upsert: true, contentType: 'application/gpx+xml' });
    if (up.error) throw up.error;
    // Fotos (de los puntos y de la galería): rutas/<tu id>/<ruta>/<foto>.jpg
    for (const w of [...(route.waypoints || []), ...(route.photos || [])]) {
      if (!w.photo || w.photoSynced) continue;
      const blob = await getPhoto(w.id).catch(() => null);
      if (!blob) continue;
      const ph = await client.storage.from('rutas').upload(`${uid()}/${route.id}/${w.id}.jpg`, blob, { upsert: true, contentType: 'image/jpeg' });
      if (ph.error) throw ph.error;
      w.photoSynced = true;
    }
    const { error } = await client.from('routes').upsert(row);
    if (error) throw error;
    route.synced = true;
    await saveRoute(route);
    syncState.status = 'ok';
    syncState.message = '';
    return true;
  } catch (e) {
    explain(e);
    return false;
  }
}

export async function deleteRemote(route) {
  const client = await sb();
  if (!client || !uid()) return;
  try {
    const photos = [...(route.waypoints || []), ...(route.photos || [])].filter(w => w.photo).map(w => `${uid()}/${route.id}/${w.id}.jpg`);
    await client.storage.from('rutas').remove([`${uid()}/${route.id}.gpx`, ...photos]);
    await client.from('routes').delete().eq('id', route.id);
  } catch (e) { explain(e); }
}

// Quita una foto de la cuenta.
export async function deleteRemotePhoto(route, id) {
  const client = await sb().catch(() => null);
  if (!client || !uid()) return;
  try { await client.storage.from('rutas').remove([`${uid()}/${route.id}/${id}.jpg`]); } catch {}
}

// Trae de la cuenta las rutas que no están en este teléfono (por ejemplo,
// grabadas en el iPhone y vistas en la web). Se guardan como "liviana":
// la línea completa se descarga al abrir la ruta.
export async function pullRoutes(localIds) {
  const client = await sb();
  if (!client || !uid()) { syncState.status = 'off'; return []; }
  try {
    const { data, error } = await client.from('routes').select('*').order('started_at', { ascending: false });
    if (error) throw error;
    syncState.status = 'ok';
    syncState.message = '';
    const added = [];
    for (const r of data || []) {
      if (localIds.has(r.id)) continue;
      const route = {
        id: r.id, name: r.name, sport: r.sport, source: r.source,
        startedAt: r.started_at ? Date.parse(r.started_at) : null,
        createdAt: Date.parse(r.created_at),
        segments: [(r.preview || []).map(([lon, lat]) => [lat, lon, null, null])],
        waypoints: r.waypoints || [],
        stats: { distance: +r.distance_m, movingTime: r.moving_s, totalTime: r.total_s, gain: +r.gain_m, loss: +r.loss_m, maxEle: null, minEle: null },
        light: true, synced: true,
      };
      await saveRoute(route);
      added.push(route);
    }
    return added;
  } catch (e) {
    explain(e);
    return [];
  }
}

// Descarga el GPX completo de una ruta "liviana".
export async function loadFull(route) {
  if (!route.light) return route;
  const client = await sb();
  if (!client || !uid()) return route;
  try {
    const { data, error } = await client.storage.from('rutas').download(`${uid()}/${route.id}.gpx`);
    if (error) throw error;
    const parsed = parseGpx(await data.text());
    const full = { ...route, segments: parsed.segments, light: false };
    // Lo que se cambió en este teléfono gana; si no, lo que trae el archivo.
    if (full.notes === undefined) full.notes = parsed.notes || '';
    if (full.photos === undefined) full.photos = parsed.photos;
    if (full.difficulty === undefined) full.difficulty = parsed.difficulty;
    if (!full.run && parsed.run) full.run = parsed.run;
    // Los números de la cuenta son los que se midieron al grabar (tiempo en
    // movimiento, subida); del archivo salen los que la cuenta no guarda.
    const kept = Object.fromEntries(Object.entries(route.stats || {}).filter(([, v]) => v != null));
    full.stats = { ...routeStats(full.segments), ...kept };
    await saveRoute(full);
    return full;
  } catch (e) {
    explain(e);
    return (await getRoute(route.id)) || route;
  }
}

// Foto de un punto que no está en este teléfono (ruta bajada de la cuenta).
export async function loadPhoto(route, w) {
  if (w.sample != null) return (await import('./sample-photos.js')).samplePhoto(w.sample);
  const local = await getPhoto(w.id).catch(() => null);
  if (local) return local;
  const client = await sb();
  if (!client || !uid() || !w.photo) return null;
  try {
    const { data, error } = await client.storage.from('rutas').download(`${uid()}/${route.id}/${w.id}.jpg`);
    if (error) throw error;
    await savePhoto(w.id, data).catch(() => {});
    return data;
  } catch { return null; }
}
