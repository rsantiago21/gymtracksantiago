// =========================================================
// js/features/rutas/recorder.js
// Grabar con el GPS del navegador. Es para probar las pantallas en la web:
// el navegador deja de grabar cuando se bloquea la pantalla. La grabación
// real (pantalla apagada, barómetro) va en la app de iPhone, en Swift.
// =========================================================
import { distM, routeStats, sportOf } from './geo.js';
import { saveDraft, clearDraft } from './store.js';

export const MAX_ACC = 25;   // peor que ±25 m no se usa para la línea

export function createRecorder({ sport = 'senderismo', onUpdate } = {}) {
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
  };
  let watchId = null, lastMoveAt = 0, saveTimer = null, wakeLock = null;

  const emit = () => onUpdate && onUpdate(rec);

  function onPos(p) {
    const c = p.coords;
    const point = [c.latitude, c.longitude, Number.isFinite(c.altitude) ? c.altitude : null, p.timestamp || Date.now()];
    rec.last = { lat: c.latitude, lon: c.longitude, acc: c.accuracy, ele: point[2], speed: c.speed, time: point[3] };
    if (rec.state !== 'recording') { emit(); return; }
    if (!(c.accuracy <= MAX_ACC)) { emit(); return; }   // lectura mala: se muestra pero no se usa
    let seg = rec.segments.at(-1);
    if (!seg) { seg = []; rec.segments.push(seg); }
    const prev = seg.at(-1);
    if (prev) {
      const d = distM(prev, point);
      const dt = Math.max(0.001, (point[3] - prev[3]) / 1000);
      if (d / dt > sportOf(rec.sport).maxSpeed * 1.5 && d > 15) { emit(); return; }  // salto imposible
      if (d < 1) {                                   // quieto
        if (rec.autoPause && point[3] - lastMoveAt > 10000) rec.autoPaused = true;
        emit(); return;
      }
    }
    lastMoveAt = point[3];
    rec.autoPaused = false;
    seg.push(point);
    rec.stats = routeStats(rec.segments);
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
    lastMoveAt = Date.now();
    rec.segments.push([]);
    keepAwake(true);
    clearInterval(saveTimer);
    saveTimer = setInterval(() => saveDraft(rec.snapshot()).catch(() => {}), 5000);
    emit();
  };
  rec.pause = () => { rec.state = 'paused'; rec.autoPaused = false; saveDraft(rec.snapshot()).catch(() => {}); emit(); };
  rec.resume = () => { rec.state = 'recording'; lastMoveAt = Date.now(); rec.segments.push([]); emit(); };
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
    rec.segments = rec.segments.filter(s => s.length > 1);
    rec.stats = routeStats(rec.segments);
    rec.state = 'idle';
  };
  rec.snapshot = () => ({
    id: rec.id, sport: rec.sport, startedAt: rec.startedAt, segments: rec.segments,
    waypoints: rec.waypoints, state: rec.state, savedAt: Date.now(),
  });
  rec.restore = (d) => {
    Object.assign(rec, { id: d.id, sport: d.sport, startedAt: d.startedAt, segments: d.segments || [], waypoints: d.waypoints || [] });
    rec.autoPause = sportOf(rec.sport).autoPause;
    rec.stats = routeStats(rec.segments);
    rec.state = 'paused';
  };
  return rec;
}
