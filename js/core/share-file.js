// =========================================================
// js/core/share-file.js
// Entregar un archivo a la persona (rutas, copia de seguridad).
// =========================================================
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
