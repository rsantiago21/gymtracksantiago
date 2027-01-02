// =========================================================
// js/core/voice-pieces.js
// De una frase de la app a los pedazos grabados que la dicen.
//
// Las voces (assets/voz) son frases ya grabadas: "Aguanta", "kilómetro 3",
// "5 minutos", "42 segundos", los nombres de los ejercicios… Una frase se arma
// con los pedazos más largos que haya, y un número suelto, con sus partes.
// En la app de iPhone es igual (GymTrackCore/Audio/VoicePieces.swift): si cambia
// una, cambia la otra.
// =========================================================
const MAX_WORDS = 12;

export function voiceKey(text) {
  return String(text).toLowerCase()
    .replace(/\([^)]*\)/g, ' ')
    .replace(/(\d)[.,](?=\d)/g, '$1_')          // 1,5 sigue siendo un número
    .replace(/[^\p{L}\p{N}_]+/gu, ' ')
    .replace(/_/g, ',').trim();
}

// 437 → 400 37 · 1,05 → 1 coma 0 5
function numberParts(word) {
  const m = word.match(/^(\d{1,3})(?:,(\d{1,2}))?$/);
  if (!m) return null;
  const int = s => {
    const n = +s;
    if (n <= 100) return [String(n)];
    return [n < 200 ? 'ciento' : String(n - n % 100), ...(n % 100 ? [String(n % 100)] : [])];
  };
  const out = int(m[1]);
  if (m[2]) out.push('coma', ...(m[2][0] === '0' ? [...m[2]] : [String(+m[2])]));
  return out;
}

// has(clave): si está grabada. null si algo de la frase no está.
function build(text, has) {
  const key = voiceKey(text);
  if (!key) return null;
  if (has(key)) return [key];
  const w = key.split(' '), out = [];
  for (let i = 0; i < w.length;) {
    let n = Math.min(MAX_WORDS, w.length - i);
    while (n && !has(w.slice(i, i + n).join(' '))) n--;
    if (n) { out.push(w.slice(i, i + n).join(' ')); i += n; continue; }
    const parts = numberParts(w[i]);
    if (!parts || !parts.every(has)) return null;
    out.push(...parts); i++;
  }
  return out;
}

// Un ejercicio que creó la persona no está grabado: se dice lo de antes de los
// dos puntos ("Descanso terminado. Siguiente serie").
export function voicePieces(text, has) {
  const whole = build(text, has);
  if (whole) return whole;
  const colon = String(text).indexOf(': ');
  return colon > 0 ? build(String(text).slice(0, colon), has) : null;
}
