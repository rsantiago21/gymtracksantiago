// =========================================================
// js/core/no-autofill.js
// iOS adivina que los cuadros de texto son de un formulario de contacto y
// muestra "Autorrellenar contacto" arriba del teclado. Acá cada cuadro (los
// de ahora y los que aparecen después) queda marcado como "no autorrellenar"
// y con un nombre propio de la app, para que iOS no lo confunda con un
// nombre, correo o teléfono. El inicio de sesión queda igual, así el
// llavero de iOS sigue ofreciendo tu correo y contraseña.
// La barrita con las flechas y el ✓ arriba del teclado la pone iOS en toda
// página web y no se puede quitar desde la app.
// =========================================================
const SKIP_TYPES = new Set([
  'checkbox', 'radio', 'range', 'file', 'button', 'submit', 'reset', 'hidden',
  'image', 'color', 'date', 'time', 'datetime-local', 'month', 'week', 'password', 'email'
]);
const CONTACTISH = /name|nombre|mail|correo|phone|tel|address|direcc|city|ciudad|zip|postal/i;
let n = 0;

function tame(el) {
  if (el.dataset.gtNoFill) return;
  if (el.closest('#loginForm')) return;
  const type = (el.getAttribute('type') || 'text').toLowerCase();
  if (el.tagName === 'INPUT' && SKIP_TYPES.has(type)) return;
  const ac = (el.getAttribute('autocomplete') || '').toLowerCase();
  if (/email|username|password|one-time-code/.test(ac)) return;
  el.dataset.gtNoFill = '1';
  el.setAttribute('autocomplete', 'off');
  // Safari ignora autocomplete="off" para los contactos, pero no ofrece
  // autorrellenar en cuadros cuyo nombre dice "search": todos lo llevan.
  const name = el.getAttribute('name') || '';
  if (!/search/i.test(name) || CONTACTISH.test(name)) {
    el.setAttribute('name', 'gt-search-' + (++n));
  }
  // Gestores de contraseñas de terceros: tampoco ofrecer nada acá
  el.setAttribute('data-1p-ignore', '');
  el.setAttribute('data-lpignore', 'true');
  el.setAttribute('data-form-type', 'other');
}

function scan(root) {
  if (!root || root.nodeType !== 1) return;
  if (root.matches?.('input, textarea')) tame(root);
  root.querySelectorAll?.('input, textarea').forEach(tame);
}

export function initNoAutofill() {
  scan(document.body);
  new MutationObserver(list => {
    for (const m of list) m.addedNodes.forEach(scan);
  }).observe(document.body, { childList: true, subtree: true });
  // Por si un cuadro se crea fuera de la vista: se revisa al tocarlo
  document.addEventListener('focusin', e => {
    if (e.target?.matches?.('input, textarea')) tame(e.target);
  }, true);
}
