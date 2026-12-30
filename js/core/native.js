// =========================================================
// js/core/native.js
// Puente con la app de iPhone (carpeta ios/, hecha con xtool).
//
// En el navegador y en la app instalada desde Safari esto no hace nada:
// IS_NATIVE es false y todo sigue igual que siempre.
// Dentro de la app de iPhone, el código Swift deja listo
// window.GymTrackNative y un canal "gymtrack" para pedirle cosas:
//  - avisos con la pantalla bloqueada (notificaciones locales, sin servidor)
//  - pitidos y voz que BAJAN el volumen de la música un momento (no la pausan)
//  - anotar proteína y calorías en la app Salud (HealthKit)
//  - mantener la pantalla encendida
// =========================================================

const handler = (typeof window !== 'undefined')
  ? window.webkit?.messageHandlers?.gymtrack
  : null;

export const IS_NATIVE = !!handler && window.GymTrackNative?.isNative === true;

// Sitio web de GymTrack: los enlaces de correo (cambiar contraseña) tienen
// que abrir la web, no la dirección interna de la app.
export const WEB_ORIGIN = 'https://gymtracksantiago.vercel.app';
export function webOrigin() {
  return IS_NATIVE ? WEB_ORIGIN : window.location.origin;
}

// Pedirle algo a Swift. Devuelve una promesa con la respuesta.
export function nativeCall(action, payload = {}) {
  if (!IS_NATIVE) return Promise.reject(new Error('No es la app de iPhone'));
  try {
    return Promise.resolve(handler.postMessage({ action, payload }));
  } catch (e) {
    return Promise.reject(e);
  }
}

// Igual que nativeCall, pero sin esperar ni mostrar errores.
export function nativeFire(action, payload = {}) {
  if (!IS_NATIVE) return;
  nativeCall(action, payload).catch(e => console.warn('GymTrack nativo:', action, e));
}

// Rutas: archivo GPX, KML o FIT abierto con "Abrir con GymTrack".
// Swift avisa con este evento; también se revisa al abrir la app por si el
// archivo llegó antes de que cargara la página.
if (IS_NATIVE) {
  const openRouteFiles = () => import('../features/rutas/index.js').then(m => m.openFromNative()).catch(() => {});
  window.addEventListener('gymtrack:openedfile', openRouteFiles);
  setTimeout(openRouteFiles, 3000);
}
