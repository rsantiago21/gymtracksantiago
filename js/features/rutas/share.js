// =========================================================
// js/features/rutas/share.js
// Pantalla Compartir de una ruta (Santiago, 30 dic): primero el sticker
// transparente, después el video y la imagen para Instagram; el GPX, que casi
// no se usa, va chico abajo. Cada opción se ve antes de compartirla.
// Se comparte con el menú del iPhone (navigator.share). Ese menú solo abre
// con un toque reciente, por eso los archivos se preparan antes del toque.
// =========================================================
import { esc } from '../../core/utils.js';
import { sceneOf, storyView, satBackground, drawSticker, drawCard, videoScene, drawVideoFrame, toBlob, freeCanvas } from './share-draw.js';
import { canMakeVideo, makeVideo } from './share-video.js';

if (!document.querySelector('link[data-rutas-share]')) {
  const l = document.createElement('link');
  l.rel = 'stylesheet';
  l.href = new URL('./share.css', import.meta.url).href;
  l.dataset.rutasShare = '1';
  document.head.appendChild(l);
}

const KINDS = ['sticker', 'video', 'image'];
const LABEL = { sticker: 'Sticker', video: 'Video', image: 'Imagen' };
const SECONDS = [10, 15, 30, 60];
const HINT = { sticker: 'Sin fondo, para poner sobre tu foto.', image: 'Para una historia de Instagram.' };
const SEC_KEY = 'gymtrack_rutas_video_seg';
const svg = d => `<svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${d}</svg>`;
const ICON = {
  back: svg('<path d="M15 18l-6-6 6-6"/>'),
  share: svg('<path d="M12 3v12M12 3l-4 4M12 3l4 4"/><path d="M5 12v7a1 1 0 001 1h12a1 1 0 001-1v-7"/>'),
  copy: svg('<rect x="9" y="9" width="11" height="11" rx="2.5"/><path d="M5 15H4.5A1.5 1.5 0 013 13.5v-9A1.5 1.5 0 014.5 3h9A1.5 1.5 0 0115 4.5V5"/>'),
  film: svg('<rect x="3" y="5" width="18" height="14" rx="3"/><path d="M10 9l5 3-5 3z"/>'),
};

let cur = null;
export const shareOpen = () => !!cur;

export function fileName(route, ext) {
  const base = (route.name || 'ruta').replace(/[^\p{L}\p{N} _-]+/gu, '').trim().replace(/\s+/g, '-') || 'ruta';
  return `${base}.${ext}`;
}

// Abre el menú de compartir del teléfono; donde no hay, baja el archivo.
export async function shareFile(file) {
  if (navigator.canShare?.({ files: [file] })) {
    try { await navigator.share({ files: [file] }); return 'ok'; }
    catch (e) {
      if (e?.name === 'AbortError') return 'cancel';
      // Falta un toque nuevo, o el menú anterior sigue abierto: que toque otra vez.
      if (e?.name === 'NotAllowedError' || e?.name === 'InvalidStateError') return 'retry';
    }
  }
  const a = document.createElement('a');
  a.href = URL.createObjectURL(file);
  a.download = file.name;
  document.body.appendChild(a);
  a.click();
  setTimeout(() => { URL.revokeObjectURL(a.href); a.remove(); }, 2000);
  return 'download';
}

// root: la caja de Rutas. back: cerrar con el historial. gpx: exportar el archivo.
export function openShare(root, route, info, { back, gpx }) {
  closeShare();
  const el = document.createElement('div');
  el.className = 'rt-share';
  el.setAttribute('role', 'dialog');
  el.setAttribute('aria-label', 'Compartir la ruta');
  el.innerHTML = `
    <div class="rts-top">
      <button type="button" class="rt-glass rt-round" data-act="back" aria-label="Volver a la ruta">${ICON.back}</button>
      <b>Compartir</b><span class="rt-round"></span>
    </div>
    <div class="rt-glass rts-tabs" role="tablist">${KINDS.map((k, i) => `<button type="button" role="tab" data-kind="${k}" aria-selected="${!i}">${LABEL[k]}</button>`).join('')}<i aria-hidden="true"></i></div>
    <div class="rts-row">
      <div class="rts-slide" data-slide="sticker"><div class="rts-box rts-checker"><img alt="Sticker de ${esc(route.name || 'la ruta')}: la línea y los números, sin fondo"></div></div>
      <div class="rts-slide" data-slide="video"><div class="rts-box rts-story"><canvas width="540" height="960" aria-label="Así se ve el video"></canvas></div></div>
      <div class="rts-slide" data-slide="image"><div class="rts-box rts-story"><img alt="Imagen de ${esc(route.name || 'la ruta')} para una historia"></div></div>
    </div>
    <div class="rts-foot">
      <div class="rts-opts" data-for="sticker"><p role="status">${HINT.sticker}</p></div>
      <div class="rts-opts" data-for="video"><div class="rts-secs" role="group" aria-label="Duración del video">${SECONDS.map(s => `<button type="button" data-sec="${s}">${s} s</button>`).join('')}</div></div>
      <div class="rts-opts" data-for="image"><p role="status">${HINT.image}</p></div>
      <div class="rts-btns">
        <button type="button" class="rt-glass rt-pill" data-act="copy">${ICON.copy}<span>Copiar</span></button>
        <button type="button" class="rt-glass rt-pill rts-go" data-act="go" disabled>${ICON.share}<span>Compartir</span></button>
      </div>
      <p class="rts-msg" role="status" hidden></p>
      <button type="button" class="textbtn rts-gpx" data-act="gpx">Exportar GPX</button>
    </div>`;
  root.appendChild(el);

  const $ = s => el.querySelector(s);
  const S = cur = {
    el, kind: 'sticker', files: {}, urls: new Set(), bg: undefined, vs: null, vs0: null, job: null, raf: 0, dead: false,
    seconds: SECONDS.includes(+read(SEC_KEY)) ? +read(SEC_KEY) : 15,
    onHide: null,
  };
  const scene = S.scene = sceneOf(route, info);
  const row = $('.rts-row'), go = $('[data-act="go"]'), copy = $('[data-act="copy"]'), msg = $('.rts-msg');
  const url = blob => { const u = URL.createObjectURL(blob); S.urls.add(u); return u; };
  const keep = (kind, blob, ext) => { S.files[kind] = new File([blob], fileName(route, ext), { type: blob.type }); };
  // El aviso va en el lugar del texto de la opción, para que nada se mueva; en
  // Video ese lugar es de la duración y va debajo del botón.
  const say = (t = '') => {
    for (const k of ['sticker', 'image']) $(`[data-for="${k}"] p`).textContent = (k === S.kind && t) || HINT[k];
    msg.textContent = t; msg.hidden = !t || S.kind !== 'video';
  };

  // ----- Preparar cada opción -----
  const makeSticker = async () => {
    const c = drawSticker(scene);
    const blob = await toBlob(c);
    freeCanvas(c);
    if (S.dead) return;
    keep('sticker', blob, 'png');
    $('[data-slide="sticker"] img').src = url(blob);
    paint();
  };
  // El satélite se pide una vez y sirve para la imagen y el video.
  const background = () => S.bgJob ||= satBackground(scene, storyView(scene), 1.5).then(c => {
    if (S.dead) { freeCanvas(c); return null; }
    S.bg = c;
    return c;
  });
  const makeImage = async () => {
    const c = drawCard(scene, await background());
    if (S.dead) { freeCanvas(c); return; }
    const blob = await toBlob(c, 'image/jpeg');
    freeCanvas(c);
    if (S.dead) return;
    keep('image', blob, 'jpg');
    $('[data-slide="image"] img').src = url(blob);
    paint();
  };
  // Vista previa del video. Empieza ya, sin satélite, y lo pone cuando llega.
  const startPreview = async () => {
    cancelAnimationFrame(S.raf);
    const cv = $('[data-slide="video"] canvas'), done = $('[data-slide="video"] video');
    if (done && !done.paused) return;                   // se está viendo el video de verdad
    const ctx = cv.getContext('2d', { alpha: false });
    const t0 = performance.now();
    let lastT = -1;
    if (!S.vs) S.vs0 ||= videoScene(scene, null);
    const tick = now => {
      if (S.dead || S.kind !== 'video' || S.job) return;
      const t = Math.max(0, (now - t0) / 1000) % (S.seconds + .6);
      if (Math.abs(t - lastT) >= 1 / 31) { lastT = t; drawVideoFrame(ctx, S.vs || S.vs0, Math.min(t, S.seconds), S.seconds); }
      S.raf = requestAnimationFrame(tick);
    };
    S.raf = requestAnimationFrame(tick);
    await videoReady();
  };
  const videoReady = async () => {
    const bg = await background();
    if (S.dead) return;
    S.vs ||= videoScene(scene, bg);
    S.vs0?.free();
    S.vs0 = null;
  };

  // ----- Botones según la opción -----
  const paint = () => {
    if (S.dead) return;
    const k = S.kind, file = S.files[k];
    el.dataset.kind = k;
    el.querySelectorAll('[data-kind]').forEach(b => b.setAttribute('aria-selected', b.dataset.kind === k));
    el.querySelectorAll('.rts-opts').forEach(o => { o.hidden = o.dataset.for !== k; });
    el.querySelectorAll('[data-sec]').forEach(b => { b.classList.toggle('on', +b.dataset.sec === S.seconds); b.disabled = !!S.job; });
    copy.hidden = !(k === 'sticker' || (k === 'video' && S.job)) || (k === 'sticker' && !canCopy());
    copy.innerHTML = k === 'video' ? '<span>Cancelar</span>' : `${ICON.copy}<span>Copiar</span>`;
    copy.disabled = k === 'sticker' && !file;
    const making = k === 'video' && S.job;
    go.classList.toggle('busy', !!making);
    go.innerHTML = making ? '<i></i><span>Creando… 0 %</span>'
      : k === 'video' && !file ? `${ICON.film}<span>Crear video</span>` : `${ICON.share}<span>Compartir</span>`;
    go.disabled = !!making || (k === 'video' ? !file && !canMakeVideo() : !file);
    if (k === 'video' && !canMakeVideo()) say('Este navegador no puede crear el video. Hace falta iOS 16.4 o más nuevo.');
    else if (k !== 'sticker' && S.bg === null) say('El satélite no cargó, por eso sale sin él.');
    else say(k === 'image' && !file ? 'Cargando el satélite…' : '');
  };
  const show = k => {
    S.kind = k;
    if (k === 'image' && !S.files.image && !S.imageJob) S.imageJob = makeImage().catch(() => { S.imageJob = null; say('No se pudo hacer la imagen. Volvé a entrar.'); });
    if (k === 'video') startPreview().then(paint, () => {});
    paint();
  };

  const createVideo = async () => {
    if (S.job) return;
    const ctl = new AbortController();
    S.job = ctl;
    paint();
    let lock = null;
    try { lock = await navigator.wakeLock?.request('screen'); } catch {}
    try {
      await videoReady();
      if (S.dead) return;
      const blob = await makeVideo(S.vs, S.seconds, {
        signal: ctl.signal,
        onProgress: p => { if (S.job !== ctl || S.kind !== 'video') return; go.style.setProperty('--p', p); const t = go.querySelector('span'); if (t) t.textContent = `Creando… ${Math.floor(p * 100)} %`; },
      });
      if (S.dead || !blob) return;
      S.files.video = new File([blob], fileName(route, 'mp4'), { type: 'video/mp4' });
      showVideo(url(blob));
    } catch (e) {
      S.failMsg = document.hidden || S.wasHidden ? 'Se cortó al salir de GymTrack. Tocá Crear video otra vez.' : 'No se pudo crear el video. Probá otra vez o con uno más corto.';
    } finally {
      S.wasHidden = false;
      lock?.release?.().catch?.(() => {});
      if (S.job === ctl) S.job = null;
      if (!S.dead) {
        paint();
        if (S.failMsg) { say(S.failMsg); S.failMsg = ''; }
        if (S.kind === 'video') startPreview().catch(() => {});
      }
    }
  };
  // El video hecho se pone encima de la vista previa: se ve el archivo que se va
  // a compartir. Si el teléfono no lo reproduce acá, queda la vista previa.
  const showVideo = src => {
    const v = document.createElement('video');
    Object.assign(v, { muted: true, autoplay: true, playsInline: true, src });
    v.setAttribute('playsinline', ''); v.setAttribute('muted', '');
    v.onclick = () => { v.paused ? v.play().catch(() => {}) : v.pause(); };
    // Se repite a mano: con `loop`, WebKit a veces corta la reproducción.
    v.onended = () => { v.currentTime = 0; v.play().catch(() => {}); };
    v.onplaying = () => cancelAnimationFrame(S.raf);
    let tries = 0;
    v.onerror = () => {
      if (!tries++) { v.load(); v.play().catch(() => {}); return; }
      v.remove();
      startPreview().catch(() => {});
    };
    $('[data-slide="video"] .rts-box').append(v);
    v.play().catch(() => {});
  };
  const dropVideo = () => {
    delete S.files.video;
    const v = $('[data-slide="video"] video');
    if (!v) return;
    v.onerror = null;
    URL.revokeObjectURL(v.src); S.urls.delete(v.src);
    v.removeAttribute('src'); v.load(); v.remove();
  };

  // ----- Toques -----
  const goTo = k => { row.scrollTo({ left: KINDS.indexOf(k) * row.clientWidth, behavior: 'smooth' }); };
  el.onclick = async e => {
    const b = e.target.closest('button');
    if (!b) return;
    if (b.dataset.kind) { show(b.dataset.kind); S.byTab = Date.now(); goTo(b.dataset.kind); return; }
    if (b.dataset.sec) {
      S.seconds = +b.dataset.sec;
      try { localStorage.setItem(SEC_KEY, S.seconds); } catch {}
      dropVideo(); paint(); startPreview().catch(() => {});
      return;
    }
    const act = b.dataset.act;
    if (act === 'back') back();
    else if (act === 'gpx') gpx();
    else if (act === 'copy') {
      if (S.kind === 'video') { S.job?.abort(); return; }
      const f = S.files.sticker;
      if (!f) return;
      try {
        await navigator.clipboard.write([new ClipboardItem({ 'image/png': f })]);
        say('Copiado. Pegalo en tu historia, sobre la foto.');
      } catch { say('No se pudo copiar. Usá Compartir.'); }
    } else if (act === 'go') {
      const f = S.files[S.kind];
      if (!f) { if (S.kind === 'video') createVideo(); return; }
      const r = await shareFile(f);
      if (!S.dead && r === 'retry') say('Tocá Compartir otra vez.');
    }
  };
  // Pasar de lado también cambia de opción.
  let snap = 0;
  row.onscroll = () => {
    clearTimeout(snap);
    const x = row.scrollLeft / (row.clientWidth || 1);
    el.style.setProperty('--tab', x);
    if (S.byTab && Date.now() - S.byTab < 700) return;
    snap = setTimeout(() => { const k = KINDS[Math.round(row.scrollLeft / (row.clientWidth || 1))]; if (k && k !== S.kind) show(k); }, 90);
  };
  S.onHide = () => { if (document.hidden && S.job) S.wasHidden = true; };
  document.addEventListener('visibilitychange', S.onHide);

  paint();
  makeSticker().catch(() => say('No se pudo hacer el sticker. Volvé a entrar.'));
  // La imagen se va preparando para que ya esté lista al pasar.
  setTimeout(() => { if (!S.dead && !S.imageJob) S.imageJob = makeImage().then(() => paint(), () => { S.imageJob = null; }); }, 500);
}

export function closeShare() {
  const S = cur;
  if (!S) return;
  cur = null;
  S.dead = true;
  S.job?.abort();
  cancelAnimationFrame(S.raf);
  document.removeEventListener('visibilitychange', S.onHide);
  S.vs?.free();
  S.vs0?.free();
  freeCanvas(S.bg);
  S.urls.forEach(u => URL.revokeObjectURL(u));
  S.el.remove();
}

function read(k) { try { return localStorage.getItem(k); } catch { return null; } }
function canCopy() { return typeof ClipboardItem === 'function' && !!navigator.clipboard?.write; }
