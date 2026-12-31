// =========================================================
// js/features/rutas/detail.js
// Lo que se ve al abrir una ruta guardada, en el orden que pidió Santiago
// (30 dic, con sus capturas): mapa con el perfil de altura, nombre y tres
// números, fotos, estadísticas, notas, clima, puntos y acciones.
// Acá solo se arma el HTML y el perfil; index.js engancha los botones.
// =========================================================
import { esc } from '../../core/utils.js';
import { sportOf, routeStats, fmtKm, fmtDuration, fmtM } from './geo.js';
import { wptType } from './gpx.js';
import { PHOTO_DEMO_ID } from './demo.js';
import { hasElevation, slopeSummary, slopeRuns, SLOPE_CLASSES } from './map.js';
import {
  timing, maxSpeed, routeType, estimateDifficulty, DIFFICULTIES, isDifficulty,
  profileData, profileAt, thinProfile, fmtKmh, fmtDate, fmtHour,
} from './route-stats.js';
import { weatherIcon, dayName } from './weather.js';
import { photosOf } from './photos.js';
import { hasLine } from './run.js';
import { lapsHtml } from './run-ui.js';

const svg = (d, s = 18) => `<svg viewBox="0 0 24 24" width="${s}" height="${s}" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${d}</svg>`;
const REASON_ICON = {
  dist: '<circle cx="6" cy="19" r="2"/><path d="M8 19h8a3.5 3.5 0 000-7H8a3.5 3.5 0 010-7h7"/><circle cx="17" cy="5" r="2"/>',
  gain: '<path d="M3 17l6-6 4 4 8-9"/><path d="M15 6h6v6"/>',
  steep: '<path d="M3 20h18L16 5z"/>',
};

// Todo lo que se calcula de una ruta, una sola vez al abrirla.
export function describe(route) {
  const st = route.stats || routeStats(route.segments);
  const ele = hasElevation(route.segments);
  const hasEle = ele || !!(route.light && (st.gain > 0 || st.loss > 0));
  const slope = ele ? slopeSummary(route.segments) : null;
  const time = timing(route, st);
  return {
    st, hasEle, slope, time,
    avg: time?.moving > 0 && st.distance >= 50 ? st.distance / time.moving : null,
    vmax: time && !route.light ? maxSpeed(route.segments, route.sport, time.moving) : null,
    type: routeType(route.segments),
    est: estimateDifficulty({ distance: st.distance, gain: st.gain, steepM: slope?.at(-1) || 0, sport: route.sport, hasEle }),
    prof: ele ? profileData(route.segments) : null,
  };
}
export function difficultyOf(route, info) {
  if (isDifficulty(route.difficulty)) return { key: route.difficulty, own: true };
  return info.est ? { key: info.est.level, own: false } : { key: null, own: false };
}

export function badgeHtml(route, info) {
  const d = difficultyOf(route, info);
  const k = DIFFICULTIES[d.key];
  return `<span class="rt-diff" style="--c:${k ? k.color : 'var(--muted)'}">${k ? k.label : 'Elegir'}</span>`;
}

// ---------- Estadísticas en dos columnas ----------
const cell = (label, value, sub = '') => `<div class="rt-cell"><small>${label}</small><b>${value}</b>${sub ? `<i>${sub}</i>` : ''}</div>`;
function pace(info) {
  const s = Math.round(info.time.moving / (info.st.distance / 1000));
  return s < 6000 ? `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')} /km` : '';
}
export function statsHtml(route, info) {
  const { st, time } = info;
  const cells = [];
  const dist = cell('Distancia', fmtKm(st.distance));
  const line = hasLine(route);                         // corrida en pista: ni línea ni mapa
  const type = line ? cell('Tipo de ruta', info.type || '–') : cell('Dónde', route.run?.lapM ? 'Pista' : '–');
  const diff = `<div class="rt-cell"><small>Dificultad</small><b>${DIFFICULTIES[difficultyOf(route, info).key]?.label || '–'}</b></div>`;
  if (time && info.avg) cells.push(dist, cell('Velocidad media', fmtKmh(info.avg), pace(info)));
  else cells.push(dist, type);
  if (info.hasEle) cells.push(cell('Subida', fmtM(st.gain)), cell('Bajada', fmtM(st.loss)));
  if (info.hasEle && st.maxEle != null && st.minEle != null) cells.push(cell('Altura máx.', fmtM(st.maxEle)), cell('Altura mín.', fmtM(st.minEle)));
  const hours = time?.start ? (time.total < 86400 ? `${fmtHour(time.start)} – ${fmtHour(time.end)}` : fmtHour(time.start)) : '';
  if (time) cells.push(cell('En movimiento', time.moving > 0 ? fmtDuration(time.moving) : '–'), cell('Tiempo total', fmtDuration(time.total)));
  if (time && info.avg) cells.push(type, info.vmax ? cell('Velocidad máx.', fmtKmh(info.vmax)) : cell('Hora', hours || '–'));
  // La fecha es la del recorrido. Si el archivo no la trae, se dice cuándo se importó.
  const date = time?.start ? cell('Fecha', fmtDate(time.start), info.vmax || !info.avg ? hours : '')
    : route.source === 'imported' ? cell('Importada', fmtDate(route.createdAt))
    : cell('Fecha', route.startedAt ? fmtDate(route.startedAt) : '–');
  cells.push(...(line ? [diff] : []), date);
  return `<div class="rt-cells">${cells.join('')}</div>${line ? difficultyHtml(route, info) : ''}`;
}

function difficultyHtml(route, info) {
  const d = difficultyOf(route, info);
  const est = info.est && DIFFICULTIES[info.est.level].label;
  const head = d.own
    ? `<p class="rt-why-note">La elegiste vos.${est ? ` <button type="button" class="textbtn" data-diff="">Usar la estimada (${est})</button>` : ''}</p>`
    : info.est
      ? `<div class="rt-why-list">${info.est.reasons.map(r => `<span>${svg(REASON_ICON[r.icon])}${r.text}</span>`).join('')}</div>
         <p class="rt-why-note">Estimada con la distancia, la subida y la pendiente. No dice cómo está el sendero.</p>`
      : '<p class="rt-why-note">Sin alturas en el archivo no se puede estimar.</p>';
  return `<div class="rt-why" id="rtDiffBox">${head}
    <div class="rt-diff-pick${d.own ? ' own' : ''}" role="group" aria-label="Cambiar la dificultad">${Object.entries(DIFFICULTIES).map(([k, x]) =>
      `<button type="button" data-diff="${k}" class="${d.key === k ? 'on' : ''}" aria-pressed="${d.key === k}" style="--c:${x.color}">${x.label}</button>`).join('')}</div>
  </div>`;
}

// Colores por pendiente: cuánto hay de cada uno.
function slopeHtml(info) {
  if (!info.slope) return '';
  const range = ['Menos de 5 %', '5 a 10 %', '10 a 15 %', 'Más de 15 %'];
  return `<div class="rt-slope2" aria-label="Pendiente de la ruta">
    <div class="rt-slope-bar">${info.slope.map((m, i) => m > 0 ? `<i style="--c:${SLOPE_CLASSES[i].color};flex:${m}"></i>` : '').join('')}</div>
    <div class="rt-slope-cols">${info.slope.map((m, i) => `<span><small>${range[i]}</small><b style="--c:${SLOPE_CLASSES[i].color}">${fmtKm(m)}</b></span>`).join('')}</div>
  </div>`;
}

export function notesHtml(route) {
  const t = (route.notes || '').trim();
  if (!t) return route.demo ? '' : '<button type="button" class="rt-note-add" id="rtNotesEdit">Escribir una nota de esta ruta</button>';
  return `<p class="rt-notes">${esc(t)}</p>${route.demo ? '' : '<button type="button" class="textbtn rt-note-edit" id="rtNotesEdit">Editar</button>'}`;
}

export function weatherHtml(w) {
  return `<div class="rt-wx">${w.days.map(d => `<div>
      <small>${esc(dayName(d))}</small>${weatherIcon(d.code)}
      <b>${Math.round(d.max)}°</b><span>${Math.round(d.min)}°</span>
      <em>${d.rain != null ? `${Math.round(d.rain)} %` : '–'}</em>
    </div>`).join('')}</div>
    <p class="rt-wx-credit">${w.old ? `Sin señal: es el del ${fmtDate(w.t)}, ${fmtHour(w.t)}. ` : ''}Máxima, mínima y probabilidad de lluvia. Datos de <a href="https://open-meteo.com/" target="_blank" rel="noopener noreferrer">Open-Meteo</a>.</p>`;
}

const h = t => `<h3 class="rt-h3">${t}</h3>`;

const addPhotos = (cls, text) => `<label class="${cls}" id="rtPhotoAdd"><span>${text}</span><input type="file" id="rtPhotoFile" accept="image/*" multiple hidden></label>`;
export function photosHtml(route) {
  const list = photosOf(route);
  if (!list.length) return route.demo ? '' : h('Fotos') + addPhotos('rt-note-add', 'Agregar fotos');
  return `<div class="rt-sec-head">${h('Fotos')}${route.demo ? '' : addPhotos('rt-sec-add', 'Agregar')}</div>
    <div class="rt-photos"><div class="rt-photos-row" id="rtPhotosRow">${list.map(p => `<figure data-photo="${esc(p.w.id)}"><img alt="${esc(p.label || 'Foto')}">${p.label ? `<figcaption>${esc(p.label)}</figcaption>` : ''}</figure>`).join('')}</div>
    <span class="rt-glass rt-photos-n" id="rtPhotosN"></span></div>`;
}

export function detailHtml(route, info, { ico, native }) {
  const { st } = info, line = hasLine(route);
  const wpts = route.waypoints || [];
  return `
    <div class="rt-dbar" id="rtDbar"><div class="rt-dbar-in">
      <button type="button" class="rt-glass rt-round" data-back="home" aria-label="Volver a Rutas">${ico('back')}</button>
      <b class="rt-dbar-title" aria-hidden="true">${esc(route.name || 'Ruta')}</b>
      ${line ? `<button type="button" class="rt-glass rt-round" id="rtShare" aria-label="Compartir">${ico('share')}</button>` : '<span class="rt-round"></span>'}
    </div></div>
    ${!line ? '<div class="rt-nomap-top"></div>' : `<div class="rt-map rt-map-detail${info.prof ? ' has-prof' : ''}" id="rtMap">
      <button type="button" class="rt-glass rt-round rt-full-btn" id="rtFull" aria-label="Mapa en pantalla completa">${ico('full')}</button>
      ${profileHtml(route, info)}
    </div>`}
    <div class="rt-body rt-detail">
      <div class="rt-dhead">
        <span class="rt-dsport">${esc(sportOf(route.sport).label)}</span>
        ${route.demo ? `<b class="rt-name">${esc(route.name)}</b>` : `<button type="button" class="rt-name" id="rtRename">${esc(route.name || 'Ruta')} <small>editar</small></button>`}
        ${route.demo ? `<p class="rt-demo-line">${route.id === PHOTO_DEMO_ID ? 'Copia de prueba de tu ruta, con fotos dibujadas de ejemplo. No se guarda.' : 'No es un sendero grabado: las alturas son reales; los tiempos y las fotos, de ejemplo.'}</p>` : ''}
      </div>
      <div class="rt-main3">
        <div><small>Distancia</small><b>${fmtKm(st.distance)}</b></div>
        ${line ? `<div><small>Subida</small><b>${info.hasEle ? fmtM(st.gain) : '–'}</b></div>
        <button type="button" id="rtDiffTop"><small>Dificultad</small>${badgeHtml(route, info)}</button>`
          : `<div><small>Tiempo</small><b>${fmtDuration(st.totalTime)}</b></div><div><small>Ritmo</small><b>${info.avg ? pace(info) || '–' : '–'}</b></div>`}
      </div>
      ${lapsHtml(route)}
      ${slopeHtml(info)}
      <section id="rtPhotos">${photosHtml(route)}</section>
      <section>${h('Estadísticas')}<div id="rtStatsBox">${statsHtml(route, info)}</div></section>
      ${route.demo ? '' : `<section>${h('Notas')}<div id="rtNotesBox">${notesHtml(route)}</div></section>`}
      <section id="rtWeather" hidden>${h('Clima en el inicio, próximos días')}<div id="rtWxBox"></div></section>
      ${wpts.length ? `<section>${h('Puntos')}<div class="rt-wlist">${wpts.map(w => {
        const t = wptType(w.type);
        return `<div class="rt-witem"><span class="rt-wdot" style="--c:${t.color}">${t.letter}</span><div><b>${esc(w.name || t.label)}</b>${w.desc ? `<small>${esc(w.desc)}</small>` : ''}</div></div>`;
      }).join('')}</div></section>` : ''}
      ${route.demo ? `<button type="button" class="secondary rt-wide rt-danger" id="rtHideDemo">${ico('trash')} Quitar ruta de prueba</button>` : `${native && line ? `<div class="rt-actions">
        <button type="button" class="primary" id="rtFollowRoute">${ico('nav')} Seguir</button>
        <button type="button" class="secondary" id="rtRouteMap">${ico('download')} Mapa sin señal</button>
      </div>` : ''}
      <div class="rt-actions">
        ${line ? `<button type="button" class="secondary" id="rtShare2">${ico('share')} Compartir</button>` : ''}
        <button type="button" class="secondary rt-danger" id="rtDelete">${ico('trash')} Borrar</button>
      </div>
      <p class="rt-note">${route.synced ? 'Guardada en tu cuenta.' : 'Solo en este teléfono por ahora.'}${route.light ? ' Línea simplificada: no se pudo bajar el archivo completo.' : ''}</p>`}
    </div>`;
}

// ---------- Perfil de altura sobre el borde de abajo del mapa ----------
const W = 360, H = 100, TOP = 10, BOT = 14;
function profileHtml(route, info) {
  const p = info.prof;
  if (!p) return '';
  const span = Math.max(20, p.max - p.min);
  const x = d => d / p.total * W;
  const y = e => H - BOT - (e - p.min) / span * (H - TOP - BOT);
  const line = thinProfile(p).map(q => `${x(q[0]).toFixed(1)},${y(q[1]).toFixed(1)}`).join(' L');
  // Mismos colores por pendiente que la línea del mapa.
  const runs = slopeRuns(route.segments);
  const sum = runs.reduce((a, r) => a + r.len, 0) || 1;
  let at = 0;
  const stops = runs.map(r => {
    const a = at / sum, b = (at += r.len) / sum, c = SLOPE_CLASSES[r.c].color;
    return `<stop offset="${a.toFixed(4)}" stop-color="${c}"/><stop offset="${b.toFixed(4)}" stop-color="${c}"/>`;
  }).join('');
  return `<div class="rt-prof" id="rtProf" role="img" aria-label="Perfil de altura: de ${fmtM(p.min)} a ${fmtM(p.max)} en ${fmtKm(p.total)}">
    <svg viewBox="0 0 ${W} ${H}" preserveAspectRatio="none" aria-hidden="true">
      <defs><linearGradient id="rtProfLine" gradientUnits="userSpaceOnUse" x1="0" y1="0" x2="${W}" y2="0">${stops}</linearGradient>
      <linearGradient id="rtProfFade" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity=".42"/><stop offset="1" stop-color="#fff" stop-opacity=".06"/></linearGradient></defs>
      <path d="M0,${H} L${line} L${W},${H} Z" fill="url(#rtProfFade)"/>
      <path d="M${line}" fill="none" stroke="url(#rtProfLine)" stroke-width="2.5" stroke-linejoin="round" vector-effect="non-scaling-stroke"/>
    </svg>
    <span class="rt-prof-tag max">Máx. ${fmtM(p.max)}</span>
    <span class="rt-prof-tag min">Mín. ${fmtM(p.min)}</span>
    <span class="rt-prof-tag km">${fmtKm(p.total)}</span>
    <i class="rt-prof-line" hidden></i><i class="rt-prof-dot" hidden></i><b class="rt-prof-at rt-glass" hidden></b>
  </div>`;
}

// Un dedo sobre el perfil muestra la altura ahí y marca el lugar en el mapa.
export function bindProfile(el, prof, onAt) {
  if (!el || !prof) return;
  const [line, dot, tag] = ['.rt-prof-line', '.rt-prof-dot', '.rt-prof-at'].map(s => el.querySelector(s));
  const span = Math.max(20, prof.max - prof.min);
  const show = clientX => {
    const r = el.getBoundingClientRect();
    const f = Math.max(0, Math.min(1, (clientX - r.left) / r.width));
    const p = profileAt(prof, f * prof.total);
    const px = f * r.width;
    const py = (H - BOT - (p.ele - prof.min) / span * (H - TOP - BOT)) / H * r.height;
    line.hidden = dot.hidden = tag.hidden = false;
    line.style.left = dot.style.left = `${px}px`;
    dot.style.top = `${py}px`;
    tag.textContent = `${fmtM(p.ele)} · ${fmtKm(p.d)}`;
    tag.style.left = `${Math.max(tag.offsetWidth / 2 + 8, Math.min(r.width - tag.offsetWidth / 2 - 8, px))}px`;
    onAt(p);
  };
  let down = false;
  el.addEventListener('pointerdown', e => { down = true; try { el.setPointerCapture(e.pointerId); } catch {} show(e.clientX); });
  el.addEventListener('pointermove', e => { if (down) show(e.clientX); });
  for (const t of ['pointerup', 'pointercancel']) el.addEventListener(t, () => { down = false; });
}
