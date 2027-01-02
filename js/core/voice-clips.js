// =========================================================
// js/core/voice-clips.js
// Las voces grabadas (Santiago, 2 ene: no le gustaba la voz de robot y eligió
// dos, una mujer y un hombre). Cada voz es un archivo con todos los pedazos en
// MP3, uno detrás del otro, y un índice que dice dónde está cada uno.
// Se baja una vez, al empezar algo que habla, y queda en el teléfono (sw.js).
// Para grabar más frases: ios-native/scripts/voz.
// =========================================================
import { voicePieces } from './voice-pieces.js';

// Al cambiar un archivo, cambiarle el número (y en VoiceClips.swift).
const FILES = { mujer: 'mujer-1', hombre: 'hombre-1' };
const WAIT_MS = 1500;      // un aviso no espera más a que se baje la voz
const LONG_MS = 20000;     // lo que no tiene apuro (elegir la voz, el tutorial), sí
const packs = {};          // voz → promesa de { clips, data }
const decoded = new Map(); // "voz|clave" → AudioBuffer

export function loadVoice(who) {
  const name = FILES[who] || FILES.mujer;
  return packs[name] ??= Promise.all([
    fetch(`assets/voz/${name}.json`).then(r => r.ok ? r.json() : Promise.reject(r.status)),
    fetch(`assets/voz/${name}.bin`).then(r => r.ok ? r.arrayBuffer() : Promise.reject(r.status))
  ]).then(([clips, data]) => ({ name, clips, data }))
    .catch(() => { delete packs[name]; return null; });
}

// Los pedazos de una frase, listos para sonar; null si no están o no llegaron.
export async function voiceBuffers(ctx, text, who, calm) {
  const pack = await Promise.race([loadVoice(who), new Promise(r => setTimeout(r, calm ? LONG_MS : WAIT_MS, null))]);
  const keys = pack && voicePieces(text, k => Object.hasOwn(pack.clips, k));
  if (!keys) return null;
  return Promise.all(keys.map(async k => {
    const id = `${pack.name}|${k}`;
    if (!decoded.has(id)) {
      const [at, len] = pack.clips[k];
      decoded.set(id, await ctx.decodeAudioData(pack.data.slice(at, at + len)));
    }
    return decoded.get(id);
  }));
}
