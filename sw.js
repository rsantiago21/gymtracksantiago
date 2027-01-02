// =========================================================
// sw.js — service worker de GymTrack
// Deja la app guardada en el teléfono para que abra sin señal.
//  - Archivos de la app: se piden a la red primero (así llegan los
//    cambios nuevos) y, si no hay señal o tarda, salen de lo guardado.
//  - Librería de Supabase (esm.sh) e imágenes de ejercicios: salen de lo
//    guardado y se actualizan por detrás.
//  - Las consultas a Supabase (datos) NO pasan por aquí: la app maneja
//    sola qué hacer sin señal (ver js/core/offline.js).
// Al cambiar archivos de la app, subir VERSION para renovar lo guardado.
//
// Versiones nuevas (Santiago, 30 dic: la app se reiniciaba sola al rato de
// abrirla, por ejemplo al entrar a Rutas):
//  - Cada versión sirve SUS archivos guardados (primero lo guardado), así una
//    página vieja nunca mezcla archivos nuevos al abrir algo que carga después
//    (Rutas, el mapa).
//  - La versión nueva se baja por detrás y ESPERA. La página la activa solo
//    mientras la app está abriendo (o al volver después de un rato sin nada
//    en curso); nunca a mitad de uso (ver js/core/offline.js).
// =========================================================
const VERSION = 'gt-2027-01-02-voces';
const SHELL_CACHE = 'gt-shell-' + VERSION;
const RUNTIME_CACHE = 'gt-runtime-v1';
const NETWORK_TIMEOUT_MS = 3500;

const SHELL = [
  './',
  'index.html',
  'reset-password.html',
  'style.css',
  'app.js',
  'js/core/safe-bottom.js',
  'js/core/splash.js',
  'config.js',
  'supabase-client.js',
  'manifest.webmanifest',
  'assets/icons/apple-touch-icon.png',
  'assets/icons/favicon-64.png',
  'assets/icons/icon-192.png',
  'assets/icons/icon-512.png',
  'assets/icons/icon-maskable-512.png',
  'assets/icons/logo.svg',
  'js/body/heatmap.js',
  'js/body/muscle-map.js',
  'js/body/silhouette-paths.js',
  'js/body/silhouette.js',
  'js/charts/line.js',
  'js/charts/radar.js',
  'js/core/body-metrics.js',
  'js/core/cue-audio.js',
  'js/core/voice.js',
  'js/core/voice-clips.js',
  'js/core/voice-pieces.js',
  'js/core/hold.js',
  'js/core/warmup.js',
  'js/core/swap.js',
  'js/core/zip.js',
  'js/core/share-file.js',
  'js/core/push.js',
  'js/core/native.js',
  'js/core/accents.js',
  'js/core/accent-tiles.js',
  'js/core/nav.js',
  'js/core/icons.js',
  'js/core/no-autofill.js',
  'js/features/exercise-picker.js',
  'js/features/tour.js',
  'js/features/workout/pr-flash.js',
  'js/core/records.js',
  'js/features/progress/records.js',
  'js/core/body-stage.js',
  'js/core/stage-widgets.js',
  'js/core/long-press.js',
  'js/core/offline.js',
  'js/core/persistence.js',
  'js/core/progression.js',
  'js/core/pwa-install.js',
  'js/core/set-kind.js',
  'js/core/state.js',
  'js/core/theme.js',
  'js/core/ui.js',
  'js/core/utils.js',
  'js/features/apnea/audio.js',
  'js/features/apnea/data.js',
  'js/features/apnea/index.js',
  'js/features/apnea/plan.js',
  'js/features/apnea/tables.js',
  'js/features/auth.js',
  'js/features/body/general-zones.js',
  'js/features/body/heatmap.js',
  'js/features/body/hero.js',
  'js/features/body/recap.js',
  'js/features/body/recovery.js',
  'js/features/body/strength-score.js',
  'js/features/body/migrate.js',
  'js/features/body/muscle-map.js',
  'js/features/body/muscle-names.js',
  'js/features/body/muscle-sheet.js',
  'js/features/body/reference-anatomy.js',
  'js/features/body/silhouette-female.js',
  'js/features/body/silhouette-paths.js',
  'js/features/body/silhouette.js',
  'js/features/body/zone-modal.js',
  'js/features/calculator.js',
  'js/features/coach.js',
  'js/features/coach-goal.js',
  'js/features/backup.js',
  'js/features/workout-fix.js',
  'js/features/dashboard.js',
  'js/features/exercises.js',
  'js/features/food/data.js',
  'js/features/food/foods.js',
  'js/features/food/index.js',
  'js/features/food/label.js',
  'js/features/food/meal.js',
  'js/features/food/overview.js',
  'js/features/food/plan.js',
  'js/features/food/plan-data.js',
  'js/features/food/plan-text.js',
  'js/features/food/product.js',
  'js/features/food/sheet.js',
  'js/features/food/targets.js',
  'js/features/food/usda.js',
  'js/features/history.js',
  'js/features/progress/bodyweight.js',
  'js/features/progress/goals.js',
  'js/features/progress/index.js',
  'js/features/progress/measurements.js',
  'js/features/progress/photos.js',
  'js/features/progress/profile.js',
  'js/features/plan-cycles.js',
  'js/features/plan-import.js',
  'js/features/plan-match.js',
  'js/features/routine-plan.js',
  'js/features/routine-sets.js',
  'js/features/routine-text.js',
  'js/features/routine-text-data.js',
  'js/features/routine-text-ui.js',
  'js/features/workout/crossfit-moves.js',
  'js/features/test-data.js',
  'js/features/routines.js',
  'js/features/workout/active-notice.js',
  'js/features/workout/draft.js',
  'js/features/workout/exercise-guide.js',
  'js/features/workout/exercise-info.js',
  'js/features/workout/gym-dock.js',
  'js/features/workout/history-hints.js',
  'js/features/workout/index.js',
  'js/features/workout/rest-alarm.js',
  'js/features/workout/set-kind-menu.js',
  'js/features/workout/warmup-card.js',
  'js/features/rutas/index.js',
  'js/features/rutas/geo.js',
  'js/features/rutas/detail.js',
  'js/features/rutas/route-stats.js',
  'js/features/rutas/weather.js',
  'js/features/rutas/photos.js',
  'js/features/rutas/sample-photos.js',
  'js/features/rutas/gpx.js',
  'js/features/rutas/import.js',
  'js/features/rutas/map.js',
  'js/features/rutas/demo.js',
  'js/features/rutas/recorder.js',
  'js/features/rutas/run.js',
  'js/features/rutas/run-ui.js',
  'js/features/rutas/track-filter.js',
  'js/features/rutas/store.js',
  'js/features/rutas/sync.js',
  'js/features/rutas/rutas.css',
  'js/features/rutas/share.js',
  'js/features/rutas/share-draw.js',
  'js/features/rutas/share-data.js',
  'js/features/rutas/share-3d.js',
  'js/features/rutas/share-video.js',
  'js/features/rutas/share.css',
  'assets/vendor/mp4-muxer/mp4-muxer.mjs',
  'assets/vendor/maplibre/maplibre-gl.js',
  'assets/vendor/maplibre/maplibre-gl.css',
  'assets/vendor/maplibre-contour/index.min.js',
];

const SUPABASE_LIB = 'https://esm.sh/@supabase/supabase-js@2';

self.addEventListener('install', (event) => {
  event.waitUntil((async () => {
    const cache = await caches.open(SHELL_CACHE);
    // Uno por uno: si un archivo falla, los demás igual quedan guardados.
    await Promise.all(SHELL.map(url =>
      cache.add(new Request(url, { cache: 'reload' })).catch(() => {})
    ));
    try {
      const rt = await caches.open(RUNTIME_CACHE);
      if (!(await rt.match(SUPABASE_LIB))) await rt.add(SUPABASE_LIB);
    } catch {}
    // Las páginas de antes de este cambio no saben pedir la versión nueva:
    // con ellas se toma el control enseguida, como antes (un último reinicio).
    if (await hasOldPages()) await self.skipWaiting();
  })());
});

// Pregunta a cada pestaña abierta si sabe esperar la versión nueva.
async function hasOldPages() {
  const list = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
  if (!list.length) return false;
  const answers = await Promise.all(list.map(c => new Promise(resolve => {
    const ch = new MessageChannel();
    const t = setTimeout(() => resolve(false), 2000);
    ch.port1.onmessage = (ev) => { clearTimeout(t); resolve(ev.data === 'gt-waits'); };
    try { c.postMessage({ type: 'gt-hello' }, [ch.port2]); } catch { clearTimeout(t); resolve(false); }
  })));
  return answers.some(ok => !ok);
}

self.addEventListener('activate', (event) => {
  event.waitUntil((async () => {
    const keys = await caches.keys();
    await Promise.all(keys
      .filter(k => k.startsWith('gt-shell-') && k !== SHELL_CACHE)
      .map(k => caches.delete(k)));
    await self.clients.claim();
  })());
});

// La app avisa qué archivos cargó (incluye los módulos internos de la
// librería de Supabase, que no se conocen de antemano) para guardarlos.
self.addEventListener('message', (event) => {
  const data = event.data || {};
  // La página pide usar ya la versión nueva (solo lo hace mientras abre).
  if (data.type === 'skip-waiting') { self.skipWaiting(); return; }
  if (data.type === 'cache-urls' && Array.isArray(data.urls)) {
    event.waitUntil(cacheUrls(data.urls));
  }
});

async function cacheUrls(urls) {
  const rt = await caches.open(RUNTIME_CACHE);
  await Promise.all(urls.map(async (url) => {
    try {
      const u = new URL(url);
      if (!isCacheableUrl(u)) return;
      if (await caches.match(url)) return;
      const res = await fetch(url, { mode: u.origin === self.location.origin ? 'same-origin' : 'cors' });
      if (res.ok) await rt.put(url, res);
    } catch {}
  }));
}

function isCacheableUrl(u) {
  if (u.origin === self.location.origin) return true;
  return u.hostname === 'esm.sh';
}

self.addEventListener('fetch', (event) => {
  const req = event.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);

  // Datos y sesión de Supabase: directo a la red, sin guardar.
  if (url.hostname.endsWith('.supabase.co')) return;

  if (url.hostname === 'esm.sh') {
    event.respondWith(staleWhileRevalidate(req, RUNTIME_CACHE));
    return;
  }
  if (url.origin !== self.location.origin) return;

  if (req.mode === 'navigate') {
    event.respondWith(versionFirst(req, { fallback: 'index.html' }));
    return;
  }
  // Las voces grabadas pesan varios MB y llevan el número de versión en el nombre:
  // se bajan una sola vez, aunque cambie la versión de la app.
  if (url.pathname.includes('/assets/voz/')) {
    event.respondWith(cacheFirst(req, RUNTIME_CACHE));
    return;
  }
  if (url.pathname.includes('/assets/ejercicios/')) {
    event.respondWith(staleWhileRevalidate(req, RUNTIME_CACHE));
    return;
  }
  event.respondWith(versionFirst(req));
});

// Archivos de la app: primero lo guardado de ESTA versión (así no se mezclan
// versiones); lo que no está guardado se pide a la red y se guarda.
async function versionFirst(req, { fallback } = {}) {
  const cache = await caches.open(SHELL_CACHE);
  const nav = req.mode === 'navigate';
  const hit = await cache.match(req, { ignoreSearch: nav });
  if (hit) return hit;
  try {
    const res = await fetch(req);
    if (res.ok && res.type === 'basic' && !nav) cache.put(req, res.clone()).catch(() => {});
    if (res.ok || !nav) return res;
  } catch {}
  const fb = fallback && await cache.match(fallback);
  if (fb) return fb;
  return networkFirst(req, { fallback });
}

async function networkFirst(req, { fallback } = {}) {
  const cache = await caches.open(SHELL_CACHE);
  const network = fetch(req).then(res => {
    if (res.ok && res.type === 'basic') cache.put(req, res.clone()).catch(() => {});
    return res;
  });
  network.catch(() => {});
  // Con señal mala ("una rayita") no esperar para siempre.
  const timeout = new Promise(resolve => setTimeout(() => resolve(null), NETWORK_TIMEOUT_MS));
  try {
    const res = await Promise.race([network, timeout]);
    if (res) return res;
  } catch {}
  const cached = await caches.match(req, { ignoreSearch: req.mode === 'navigate' })
    || (fallback && await caches.match(fallback));
  if (cached) return cached;
  return network;   // nada guardado: esperar a la red de todos modos
}

async function cacheFirst(req, cacheName) {
  const cache = await caches.open(cacheName);
  const hit = await cache.match(req);
  if (hit) return hit;
  const res = await fetch(req);
  if (res.ok) cache.put(req, res.clone()).catch(() => {});
  return res;
}

async function staleWhileRevalidate(req, cacheName) {
  const cache = await caches.open(cacheName);
  const cached = await cache.match(req);
  const update = fetch(req).then(res => {
    if (res.ok) cache.put(req, res.clone()).catch(() => {});
    return res;
  }).catch(() => null);
  if (cached) { update.catch(() => {}); return cached; }
  const res = await update;
  return res || new Response('', { status: 504, statusText: 'Sin conexión' });
}

// Aviso que manda Supabase con la pantalla bloqueada (js/core/push.js):
// fin de descanso o cambio de fase en apnea. Suena como notificación,
// sin pausar la música.
self.addEventListener('push', (event) => {
  let data = {};
  try { data = event.data ? event.data.json() : {}; } catch { data = { title: event.data?.text?.() }; }
  const title = data.title || 'GymTrack';
  const opts = {
    body: data.body || '',
    tag: data.tag || 'gymtrack-push',
    renotify: true,
    silent: false,
    icon: 'assets/icons/icon-192.png',
    badge: 'assets/icons/icon-192.png',
    vibrate: [250, 120, 250, 120, 450],
    timestamp: Date.now()
  };
  event.waitUntil(self.registration.showNotification(title, opts));
});

// Tocar un aviso ("descanso terminado" o "entreno en curso") abre la app.
self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  event.waitUntil((async () => {
    const all = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    for (const c of all) { if ('focus' in c) return c.focus(); }
    if (self.clients.openWindow) return self.clients.openWindow('./');
  })());
});
