// =========================================================
// js/core/zip.js
// Leer y escribir un .zip sin librerías. Al escribir no comprime: lo que
// pesa son fotos .jpg, que ya vienen comprimidas.
// La app nativa hace lo mismo en GymTrackCore/Datos/Zip.swift.
// =========================================================
const CRC = (() => {
  const t = new Uint32Array(256);
  for (let n = 0; n < 256; n++) {
    let c = n;
    for (let k = 0; k < 8; k++) c = c & 1 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1;
    t[n] = c >>> 0;
  }
  return t;
})();
export function crc32(bytes) {
  let c = 0xFFFFFFFF;
  for (let i = 0; i < bytes.length; i++) c = CRC[(c ^ bytes[i]) & 0xFF] ^ (c >>> 8);
  return (c ^ 0xFFFFFFFF) >>> 0;
}

// files: [{ name, bytes: Uint8Array }] → partes para un Blob
export function zipParts(files, when = new Date()) {
  const enc = new TextEncoder(), parts = [], index = [];
  const time = when.getHours() << 11 | when.getMinutes() << 5 | when.getSeconds() >> 1;
  const date = Math.max(0, when.getFullYear() - 1980) << 9 | (when.getMonth() + 1) << 5 | when.getDate();
  let at = 0;
  for (const f of files) {
    const name = enc.encode(f.name), crc = crc32(f.bytes), n = f.bytes.length;
    const common = [20, 2, 0x0800, 2, 0, 2, time, 2, date, 2, crc, 4, n, 4, n, 4, name.length, 2, 0, 2];
    const local = fields([0x04034B50, 4, ...common]);
    parts.push(local, name, f.bytes);
    index.push(fields([0x02014B50, 4, 20, 2, ...common, 0, 2, 0, 2, 0, 2, 0, 4, at, 4]), name);
    at += local.length + name.length + n;
  }
  const size = index.reduce((a, p) => a + p.length, 0);
  return [...parts, ...index, fields([0x06054B50, 4, 0, 2, 0, 2, files.length, 2, files.length, 2, size, 4, at, 4, 0, 2])];
}
// [valor, bytes, valor, bytes…] en little endian
function fields(list) {
  const out = [];
  for (let i = 0; i < list.length; i += 2) for (let b = 0; b < list[i + 1]; b++) out.push(Math.floor(list[i] / 2 ** (8 * b)) & 0xFF);
  return Uint8Array.from(out);
}

// Uint8Array → Map(nombre → () => Promise<Uint8Array>). Lanza si no es un .zip.
export function readZip(b) {
  const v = new DataView(b.buffer, b.byteOffset, b.byteLength);
  let e = b.length - 22;
  while (e >= 0 && e > b.length - 66000 && v.getUint32(e, true) !== 0x06054B50) e--;
  if (e < 0 || v.getUint32(e, true) !== 0x06054B50) throw new Error('El archivo está dañado o no es un .zip.');
  const out = new Map(), dec = new TextDecoder();
  let at = v.getUint32(e + 16, true);
  for (let i = v.getUint16(e + 10, true); i > 0 && at + 46 <= b.length && v.getUint32(at, true) === 0x02014B50; i--) {
    const how = v.getUint16(at + 10, true), size = v.getUint32(at + 20, true), n = v.getUint16(at + 28, true), local = v.getUint32(at + 42, true);
    const crc = v.getUint32(at + 16, true), name = dec.decode(b.subarray(at + 46, at + 46 + n));
    out.set(name, async () => {
      if (local + 30 > b.length || v.getUint32(local, true) !== 0x04034B50) throw new Error('El archivo está dañado.');
      const start = local + 30 + v.getUint16(local + 26, true) + v.getUint16(local + 28, true);
      if (start + size > b.length || (how !== 0 && how !== 8)) throw new Error('El archivo está dañado.');
      const raw = b.subarray(start, start + size);
      const data = how === 0 ? raw
        : new Uint8Array(await new Response(new Blob([raw]).stream().pipeThrough(new DecompressionStream('deflate-raw'))).arrayBuffer());
      if (crc32(data) !== crc) throw new Error('El archivo está dañado.');
      return data;
    });
    at += 46 + n + v.getUint16(at + 30, true) + v.getUint16(at + 32, true);
  }
  return out;
}
