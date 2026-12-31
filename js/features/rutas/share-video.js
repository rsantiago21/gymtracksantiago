// =========================================================
// js/features/rutas/share-video.js
// Arma el video de la ruta en el teléfono: dibuja cuadro por cuadro y lo
// codifica en H.264 con WebCodecs (Safari 16.4 o más nuevo), dentro de un MP4.
// No usa MediaRecorder: en iOS graba en tiempo real, con cortes, y en apps de
// la pantalla de inicio falla al volver a abrirlas.
// =========================================================
import { W, H, drawVideoFrame } from './share-draw.js';

export const FPS = 30;
export const canMakeVideo = () => typeof VideoEncoder === 'function' && typeof VideoFrame === 'function';

// De mejor a más simple. Si uno falla al codificar, se prueba el siguiente.
const TRIES = [
  { w: W, h: H, rate: 8e6, codec: 'avc1.640028' },
  { w: W, h: H, rate: 8e6, codec: 'avc1.42e028' },
  { w: 720, h: 1280, rate: 4.5e6, codec: 'avc1.64001f' },
  { w: 720, h: 1280, rate: 4.5e6, codec: 'avc1.42e01f' },
];

export async function makeVideo(vs, seconds, { onProgress = () => {}, signal } = {}) {
  const { Muxer, ArrayBufferTarget } = await import('../../../assets/vendor/mp4-muxer/mp4-muxer.mjs');
  let error = null;
  for (const t of TRIES) {
    const config = { codec: t.codec, width: t.w, height: t.h, framerate: FPS, bitrate: seconds > 30 ? t.rate * .75 : t.rate, avc: { format: 'avc' } };
    const ok = await VideoEncoder.isConfigSupported(config).then(r => r.supported, () => false);
    if (signal?.aborted) return null;
    if (!ok) continue;
    try { return await encode(vs, seconds, config, { Muxer, ArrayBufferTarget, onProgress, signal }); }
    catch (e) {
      if (signal?.aborted) return null;
      error = e;
      if (document.hidden) break;                        // se salió de la app: no es culpa del formato
      onProgress(0);
    }
  }
  throw error || new Error('Este teléfono no puede hacer el video.');
}

async function encode(vs, seconds, config, { Muxer, ArrayBufferTarget, onProgress, signal }) {
  const { width, height } = config;
  const target = new ArrayBufferTarget();
  const muxer = new Muxer({ target, video: { codec: 'avc', width, height, frameRate: FPS }, fastStart: 'in-memory', firstTimestampBehavior: 'offset' });
  let failed = null;
  const enc = new VideoEncoder({
    output: (chunk, meta) => {
      try { muxer.addVideoChunk(chunk, cleanMeta(meta)); } catch (e) { failed = failed || e; }
    },
    error: e => { failed = failed || e; },
  });
  const c = document.createElement('canvas');
  c.width = width; c.height = height;
  const ctx = c.getContext('2d', { alpha: false });
  ctx.imageSmoothingQuality = 'medium';
  const total = Math.round(seconds * FPS);
  try {
    enc.configure(config);
    vs.drone?.size(width, height);                       // la vista previa lo usa más chico
    for (let i = 0; i < total; i++) {
      if (signal?.aborted) return null;
      if (failed) throw failed;
      drawVideoFrame(ctx, vs, i / FPS, seconds);
      const frame = new VideoFrame(c, { timestamp: Math.round(i * 1e6 / FPS), duration: Math.round(1e6 / FPS), alpha: 'discard' });
      enc.encode(frame, { keyFrame: i % (FPS * 2) === 0 });
      frame.close();
      // Soltar la pantalla cada tanto y no acumular cuadros en memoria.
      if (i % 3 === 2) { onProgress((i + 1) / total); await pause(0); }
      for (let n = 0; enc.encodeQueueSize > 4 && !failed; n++) {
        if (n > 1500) throw new Error('El video se quedó trabado.');
        await pause(10);
      }
    }
    await enc.flush();
    if (failed) throw failed;
    muxer.finalize();
    onProgress(1);
    return new Blob([target.buffer], { type: 'video/mp4' });
  } finally {
    try { if (enc.state !== 'closed') enc.close(); } catch {}
    vs.drone?.size(540, 960);
    c.width = c.height = 0;
  }
}

const pause = ms => new Promise(r => setTimeout(r, ms));

// Safari puede dar los colores a medias, y el MP4 quedaría con un dato vacío.
function cleanMeta(meta) {
  const d = meta?.decoderConfig;
  if (!d) return meta;
  const s = d.colorSpace;
  return { decoderConfig: { codec: d.codec, codedWidth: d.codedWidth, codedHeight: d.codedHeight, description: d.description,
    ...(s?.primaries && s.transfer && s.matrix ? { colorSpace: s } : {}) } };
}
