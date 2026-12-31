// =========================================================
// js/features/rutas/share-data.js
// Qué datos muestra el video de una ruta (Santiago, 30 dic): los elige de una
// lista, solo se ofrecen los que esa ruta tiene, y se recuerda lo marcado. La
// imagen y el sticker no lo usan. Lo mismo que VideoData.swift en la app nativa.
// =========================================================
import { fmtM, fmtDuration, fmtKm, fmtPaceOrSpeed } from './geo.js';
import { profileAt } from './route-stats.js';

const KEY = 'gymtrack_rutas_video_datos';
export const VIDEO_DATA = ['dist', 'up', 'time', 'speed', 'height', 'top', 'profile', 'name', 'sub'];
const NUMBERS = ['dist', 'up', 'time', 'speed', 'height', 'top'];
const INITIAL = ['dist', 'up', 'time', 'profile', 'name', 'sub'];      // los que el video mostraba antes de la lista

export function readData() {
  try { const t = localStorage.getItem(KEY); return new Set(t == null ? INITIAL : t.split(',').filter(k => VIDEO_DATA.includes(k))); }
  catch { return new Set(INITIAL); }
}
export function saveData(on) { try { localStorage.setItem(KEY, VIDEO_DATA.filter(k => on.has(k)).join(',')); } catch {} }

// Los que esta ruta tiene.
export function dataFor(scene) {
  const { val, prof } = scene;
  const has = { dist: 1, name: 1, sub: 1, up: val.up, time: val.time, speed: val.pace, height: prof, profile: prof, top: val.top };
  return VIDEO_DATA.filter(k => has[k]);
}
export function dataTitle(scene, k) {
  return { dist: 'Distancia', up: 'Subida', time: 'Tiempo', speed: scene.val.pace?.[0], height: 'Altura en cada punto', top: 'Altura máxima',
    profile: 'Perfil de altura', name: 'Nombre de la ruta', sub: scene.date ? 'Deporte y fecha' : 'Deporte' }[k];
}
// Cuántos números van en cada fila: hasta tres por fila, dos filas como mucho.
export const rowsOf = n => n < 1 ? [] : n <= 3 ? [n] : n === 4 ? [2, 2] : [3, n - 3];

// Velocidad en ese lugar (promedio de unos cientos de metros), en m/s.
function speedAt(scene, at, d) {
  if (!(scene.path.at(-1).t > 0)) return null;
  const w = Math.max(120, Math.min(800, scene.total * .03));
  const a = at(scene, Math.max(0, d - w)), b = at(scene, Math.min(scene.total, d + w));
  return b.t - a.t > 1 ? (b.d - a.d) / (b.t - a.t) : null;
}
// Los números elegidos cuando el punto va por la parte p (0 a 1). Suben con él
// y terminan justo en los de la ruta. at: punto de la línea a cierta distancia.
export function cellsAt(scene, p, on, at) {
  const { val, st, prof } = scene, head = at(scene, scene.total * p), last = scene.path.at(-1);
  const part = (now, all, end) => p >= 1 ? end : all > 0 ? end * now / all : end * p;
  const km = st.distance * p;
  const make = {
    dist: () => [val.dist[0], st.distance < 1000 ? fmtKm(km) : `${(km / 1000).toFixed(st.distance < 10000 ? 2 : 1).replace('.', ',')} km`],
    up: () => val.up && [val.up[0], fmtM(part(head.up, last.up, st.gain))],
    time: () => val.time && [val.time[0], fmtDuration(part(head.t, last.t, scene.movingTotal))],
    speed: () => {
      const v = val.pace && p < 1 ? speedAt(scene, at, head.d) : null;
      return v ? [val.pace[0], fmtPaceOrSpeed(v * 1000, 1000, scene.sportKey)] : val.pace;
    },
    height: () => prof && ['Altura', fmtM(profileAt(prof, prof.total * p).ele)],
    top: () => { const seen = scene.path[head.i].top; return val.top && (p < 1 && seen != null ? [val.top[0], fmtM(Math.min(seen, st.maxEle))] : val.top); },
  };
  return NUMBERS.filter(k => on.has(k)).map(k => make[k]()).filter(Boolean);
}
