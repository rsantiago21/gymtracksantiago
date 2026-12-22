// =========================================================
// js/core/long-press.js
// Mantener presionado un elemento de una lista (lo pidió Santiago: en la
// lista para agregar ejercicios, mantener presionado muestra la ficha).
//
// - Se delega en el contenedor, así sirve aunque la lista se vuelva a pintar.
// - Si el dedo se mueve (scroll) o se suelta antes, es un toque normal.
// - Después de un toque largo se ignora el "click" que llega al soltar,
//   para que no se marque ni se agregue el ejercicio.
// - En el iPhone, el CSS (.lp-target) quita la selección de texto y el
//   menú de "copiar"; aquí también se cancela el menú contextual.
// =========================================================
const HOLD_MS = 450;
const MOVE_PX = 10;

export function onLongPress(container, selector, callback, { ms = HOLD_MS } = {}) {
  if (!container) return () => {};
  let timer = null, startX = 0, startY = 0, target = null, swallowUntil = 0;

  const cancel = () => { clearTimeout(timer); timer = null; target?.classList.remove('lp-holding'); target = null; };

  const down = ev => {
    if (ev.button != null && ev.button > 0) return;
    const el = ev.target.closest(selector);
    if (!el || !container.contains(el)) return;
    cancel();
    target = el;
    startX = ev.clientX; startY = ev.clientY;
    el.classList.add('lp-holding');
    timer = setTimeout(() => {
      const hit = target;
      cancel();
      if (!hit) return;
      swallowUntil = Date.now() + 800;
      try { navigator.vibrate?.(12); } catch {}
      callback(hit);
    }, ms);
  };
  const move = ev => {
    if (!timer) return;
    if (Math.abs(ev.clientX - startX) > MOVE_PX || Math.abs(ev.clientY - startY) > MOVE_PX) cancel();
  };
  // Click que llega al soltar después de un toque largo: no hace nada
  const click = ev => {
    if (Date.now() < swallowUntil && ev.target.closest(selector)) {
      ev.preventDefault();
      ev.stopPropagation();
      ev.stopImmediatePropagation();
      swallowUntil = 0;
    }
  };
  const menu = ev => { if (ev.target.closest(selector)) ev.preventDefault(); };

  container.addEventListener('pointerdown', down);
  container.addEventListener('pointermove', move);
  container.addEventListener('pointerup', cancel);
  container.addEventListener('pointercancel', cancel);
  container.addEventListener('pointerleave', cancel);
  container.addEventListener('scroll', cancel, { passive: true });
  container.addEventListener('click', click, true);
  container.addEventListener('contextmenu', menu);

  return () => {
    cancel();
    container.removeEventListener('pointerdown', down);
    container.removeEventListener('pointermove', move);
    container.removeEventListener('pointerup', cancel);
    container.removeEventListener('pointercancel', cancel);
    container.removeEventListener('pointerleave', cancel);
    container.removeEventListener('scroll', cancel);
    container.removeEventListener('click', click, true);
    container.removeEventListener('contextmenu', menu);
  };
}
