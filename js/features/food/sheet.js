// =========================================================
// js/features/food/sheet.js
// El teclado del iPhone tapa la página sin achicarla: la ventana (.fm-modal)
// se acomoda a lo que queda a la vista, así no se corta nada.
// Devuelve la función que lo suelta al cerrar la ventana.
// =========================================================
export function fitToKeyboard(modal) {
  const vv = window.visualViewport;
  let fullH = Math.max(window.innerHeight, vv?.height || 0);
  function fit() {
    if (!vv) return;
    fullH = Math.max(fullH, window.innerHeight, vv.height);
    const kb = fullH - vv.height > 120;
    modal.classList.toggle('kb', kb);
    if (kb) {
      modal.style.setProperty('--vv-top', Math.max(0, vv.offsetTop) + 'px');
      modal.style.setProperty('--vv-h', vv.height + 'px');
      const row = document.activeElement?.closest?.('.fm-row, .fp-keep');
      if (row && modal.contains(row)) row.scrollIntoView({ block: row.matches('.fp-keep') ? 'center' : 'nearest' });
    }
  }
  const refit = () => { fullH = 0; fit(); };
  vv?.addEventListener('resize', fit);
  vv?.addEventListener('scroll', fit);
  window.addEventListener('orientationchange', refit);
  return () => {
    vv?.removeEventListener('resize', fit);
    vv?.removeEventListener('scroll', fit);
    window.removeEventListener('orientationchange', refit);
  };
}
