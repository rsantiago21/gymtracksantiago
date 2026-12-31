// =========================================================
// js/features/rutas/recorder.js
// Grabar con el GPS del navegador. Es para probar las pantallas en la web:
// el navegador deja de grabar cuando se bloquea la pantalla. La grabación
// real (pantalla apagada, barómetro) va en la app de iPhone, en Swift.
// =========================================================
import { distM, routeStats, sportOf, climb } from './geo.js';
import { createTrackFilter } from './track-filter.js';
import { saveDraft, clearDraft } from './store.js';
import { IS_NATIVE, nativeCall } from '../../core/native.js';

export const MAX_ACC = 25;   // peor que ±25 m no se usa para la línea

export function createRecorder(opts = {}) {
  return IS_NATIVE ? createNativeRecorder(opts) : createWebRecorder(opts);
}

function createWebRecorder({ sport = 'senderismo', onUpdate } = {}) {
  const rec = {
    id: crypto.randomUUID(),
    sport,
    startedAt: null,
    segments: [],          // cada pausa empieza un tramo nuevo
    waypoints: [],
    state: 'idle',         // idle | recording | paused
    autoPause: sportOf(sport).autoPause,
    autoPaused: false,
    last: null,            // última lectura (aunque sea mala)
    stats: routeStats([]),
    activeSeconds: 0,      // tiempo grabando (sin contar las pausas)
    activeSince: null,
  };
  // Tiempo total grabando, sin pausas: corre aunque estés quieto.
  rec.elapsed = () => rec.activeSeconds + (rec.activeSince ? (Date.now() - rec.activeSince) / 1000 : 0);
  let watchId = null, saveTimer = null, wakeLock = null;
  // Quieto no suma: el filtro decide cuándo te movés de verdad (track-filter.js).
  const filter = createTrackFilter();
  const calcStats = () => {
    const st = routeStats(rec.segments);
    const { gain, loss } = climb(rec.segments.flat(), filter.climbThreshold());
    return { ...st, gain, loss, movingTime: Math.max(0, rec.elapsed() - filter.stoppedMs() / 1000) };
  };

  const emit = () => onUpdate && onUpdate(rec);

  function onPos(p) {
    const c = p.coords;
    const point = [c.latitude, c.longitude, Number.isFinite(c.altitude) ? c.altitude : null, p.timestamp || Date.now()];
    rec.last = { lat: c.latitude, lon: c.longitude, acc: c.accuracy, ele: point[2], speed: c.speed, time: point[3] };
    rec.onFix?.(rec.last);
    if (rec.state !== 'recording') { emit(); return; }
    if (!(c.accuracy <= MAX_ACC)) { emit(); return; }   // lectura mala: se muestra pero no se usa
    let seg = rec.segments.at(-1);
    if (!seg) { seg = []; rec.segments.push(seg); filter.begin(seg, point[3]); }
    const prev = seg.at(-1);
    if (prev) {
      const d = distM(prev, point);
      const dt = Math.max(0.001, (point[3] - prev[3]) / 1000);
      if (d / dt > sportOf(rec.sport).maxSpeed * 1.5 && d > 15 && filter.mode === 'moving') { emit(); return; }  // salto imposible
    }
    filter.push({ lat: c.latitude, lon: c.longitude, ele: point[2], acc: c.accuracy,
      altAcc: Number.isFinite(c.altitudeAccuracy) ? c.altitudeAccuracy : null,
      speed: Number.isFinite(c.speed) && c.speed >= 0 ? c.speed : null, time: point[3] });
    rec.autoPaused = !!(rec.autoPause && filter.mode === 'still' && point[3] - filter.lastMoveAt > 10000);
    rec.stats = calcStats();
    emit();
  }

  function onErr(e) {
    rec.error = e.code === 1 ? 'Sin permiso de ubicación. Activalo para este sitio en Ajustes del teléfono.'
      : 'El GPS no responde todavía.';
    emit();
  }

  async function keepAwake(on) {
    try {
      if (on && 'wakeLock' in navigator) wakeLock = await navigator.wakeLock.request('screen');
      else if (!on && wakeLock) { await wakeLock.release(); wakeLock = null; }
    } catch {}
  }

  rec.watch = () => {
    if (watchId != null || !navigator.geolocation) {
      if (!navigator.geolocation) { rec.error = 'Este navegador no tiene GPS.'; emit(); }
      return;
    }
    watchId = navigator.geolocation.watchPosition(onPos, onErr, { enableHighAccuracy: true, maximumAge: 0, timeout: 30000 });
  };
  rec.start = () => {
    rec.watch();
    rec.state = 'recording';
    rec.startedAt = rec.startedAt || Date.now();
    rec.activeSince = Date.now();
    const seg = []; rec.segments.push(seg); filter.begin(seg);
    keepAwake(true);
    clearInterval(saveTimer);
    saveTimer = setInterval(() => saveDraft(rec.snapshot()).catch(() => {}), 5000);
    emit();
  };
  rec.pause = () => {
    if (rec.activeSince) rec.activeSeconds += (Date.now() - rec.activeSince) / 1000;
    rec.activeSince = null;
    filter.end();
    rec.state = 'paused'; rec.autoPaused = false; saveDraft(rec.snapshot()).catch(() => {}); emit();
  };
  rec.resume = () => { rec.state = 'recording'; rec.activeSince = Date.now(); const seg = []; rec.segments.push(seg); filter.begin(seg); emit(); };
  rec.addWaypoint = (w) => {
    const at = rec.last;
    if (!at) return null;
    const wp = { id: crypto.randomUUID(), lat: at.lat, lon: at.lon, ele: at.ele, time: Date.now(), ...w };
    rec.waypoints.push(wp);
    saveDraft(rec.snapshot()).catch(() => {});
    emit();
    return wp;
  };
  rec.stop = () => {
    if (watchId != null) navigator.geolocation.clearWatch(watchId);
    watchId = null;
    clearInterval(saveTimer);
    keepAwake(false);
    clearDraft().catch(() => {});
    const moving = calcStats().movingTime;
    if (rec.activeSince) rec.activeSeconds += (Date.now() - rec.activeSince) / 1000;
    rec.activeSince = null;
    filter.end();
    rec.segments = rec.segments.filter(s => s.length > 1);
    const { gain, loss } = climb(rec.segments.flat(), filter.climbThreshold());
    rec.stats = { ...routeStats(rec.segments), gain, loss, movingTime: Math.min(moving, rec.activeSeconds), totalTime: rec.activeSeconds };
    rec.state = 'idle';
  };
  // Termina y devuelve la ruta (igual que la versión de iPhone).
  rec.finish = async (name) => {
    rec.stop();
    return {
      id: rec.id, name, sport: rec.sport, source: 'recorded',
      startedAt: rec.startedAt, createdAt: Date.now(), segments: rec.segments, waypoints: rec.waypoints,
      stats: rec.stats, synced: false,
    };
  };
  rec.discard = () => rec.stop();
  rec.snapshot = () => ({
    id: rec.id, sport: rec.sport, startedAt: rec.startedAt, segments: rec.segments,
    waypoints: rec.waypoints, state: rec.state, savedAt: Date.now(), activeSeconds: rec.elapsed(), run: rec.engine?.snapshot(),
  });
  rec.restore = (d) => {
    Object.assign(rec, { id: d.id, sport: d.sport, startedAt: d.startedAt, segments: d.segments || [], waypoints: d.waypoints || [], activeSeconds: d.activeSeconds || 0, activeSince: null });
    rec.autoPause = sportOf(rec.sport).autoPause;
    rec.stats = routeStats(rec.segments);
    rec.state = 'paused';
  };
  return rec;
}

// ---------------------------------------------------------
// En la app de iPhone: graba Swift (RouteRecorder.swift), también con la
// pantalla apagada y con el barómetro. Acá solo se piden los números cada
// segundo mientras la pantalla está a la vista.
// ---------------------------------------------------------
function createNativeRecorder({ sport = 'senderismo', onUpdate, resume = false } = {}) {
  const rec = {
    id: crypto.randomUUID(), sport, startedAt: null,
    segments: [], waypoints: [], state: 'idle',
    autoPause: sportOf(sport).autoPause, autoPaused: false,
    last: null, stats: routeStats([]), native: true, follow: null,
    elapsedBase: 0, elapsedAt: Date.now(),
  };
  rec.elapsed = () => rec.elapsedBase + (rec.state === 'recording' ? (Date.now() - rec.elapsedAt) / 1000 : 0);
  let timer = null, points = 0;
  const emit = () => onUpdate && onUpdate(rec);

  async function poll() {
    try {
      const st = await nativeCall('routeStatus', { since: points });
      if (st.state !== 'idle') {
        rec.id = st.id; rec.sport = st.sport; rec.startedAt = st.startedAt;
      }
      // Reloj: se sigue contando acá con el reloj del teléfono y solo se
      // corrige con el del iPhone si cambió el estado o se separan más de
      // 1,5 s (por ejemplo, al volver de segundo plano). Así no salta.
      const est = st.totalTime || 0;
      if (st.state !== rec.state || Math.abs(est - rec.elapsed()) > 1.5) {
        rec.elapsedBase = est;
        rec.elapsedAt = Date.now();
      }
      rec.state = st.state;
      rec.autoPause = st.autoPause;
      rec.autoPaused = st.autoPaused;
      rec.last = st.last || rec.last;
      if (st.last) rec.onFix?.(rec.last);
      rec.waypoints = st.waypoints || [];
      rec.follow = st.follow || null;
      rec.stats = { ...rec.stats, distance: st.distance, movingTime: st.movingTime, totalTime: st.totalTime, gain: st.gain, loss: st.loss };
      rec.error = st.permission === 'denied' || st.permission === 'restricted'
        ? 'Sin permiso de ubicación. Activalo en Ajustes > GymTrack > Ubicación.' : '';
      if (st.points < points) { rec.segments = []; points = 0; }
      for (const [segIdx, lat, lon] of st.tail || []) {
        while (rec.segments.length <= segIdx) rec.segments.push([]);
        rec.segments[segIdx].push([lat, lon, null, null]);
      }
      points = st.points;
    } catch (e) { rec.error = String(e?.message || e); }
    emit();
  }
  const loop = () => { clearInterval(timer); timer = setInterval(() => { if (!document.hidden) poll(); }, 1000); poll(); };
  document.addEventListener('visibilitychange', () => { if (!document.hidden && timer) poll(); });

  rec.watch = async () => {
    const p = await nativeCall('routePermission', { ask: true }).catch(() => null);
    if (p && (p.status === 'denied' || p.status === 'restricted')) {
      rec.error = 'Sin permiso de ubicación. Activalo en Ajustes > GymTrack > Ubicación.';
    }
    if (!resume) await nativeCall('routeWarmUp').catch(() => {});
    loop();
  };
  rec.start = async () => {
    const r = await nativeCall('routeStart', { sport: rec.sport, id: rec.id });
    if (!r.ok) { rec.error = r.error; emit(); return; }
    rec.elapsedBase = 0; rec.elapsedAt = Date.now();
    rec.state = 'recording';
    loop();
  };
  rec.pause = () => {
    rec.elapsedBase = rec.elapsed(); rec.elapsedAt = Date.now();
    rec.state = 'paused'; nativeCall('routePause').then(poll); emit();
  };
  rec.resume = () => {
    rec.elapsedAt = Date.now();
    rec.state = 'recording'; nativeCall('routeResume').then(poll); emit();
  };
  rec.setAutoPause = (on) => nativeCall('routeAutoPause', { on }).then(poll);
  rec.addWaypoint = async (w) => {
    const r = await nativeCall('routeWaypoint', { type: w.type, name: w.name || '', desc: w.desc || '' });
    if (!r.ok) return null;
    const wp = { ...r.waypoint };
    rec.waypoints.push(wp);
    return wp;
  };
  rec.finish = async (name) => {
    clearInterval(timer); timer = null;
    const r = await nativeCall('routeStop', { name });
    if (!r.ok || !r.route) return null;
    const route = { ...r.route, name: name || r.route.name, synced: false };
    route.stats = { ...routeStats(route.segments), ...route.stats };
    return route;
  };
  rec.discard = () => { clearInterval(timer); timer = null; nativeCall('routeDiscard').catch(() => {}); };
  rec.stop = rec.discard;
  rec.snapshot = () => ({});
  rec.restore = () => {};
  return rec;
}

// ¿Hay una grabación en curso en el iPhone? (por ejemplo, al volver a abrir)
export async function nativeRecordingState() {
  if (!IS_NATIVE) return null;
  try {
    const st = await nativeCall('routeStatus', { since: 0 });
    return st.state === 'idle' ? null : st;
  } catch { return null; }
}
