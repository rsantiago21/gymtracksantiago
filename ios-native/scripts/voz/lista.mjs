// Todo lo que dicen las dos apps, en pedazos: escribe la lista que se graba (grabar.py).
//   node ios-native/scripts/voz/lista.mjs > lista.json
// Cada uno: la clave con la que se busca (voiceKey) y el texto como se le da a la voz.
import fs from 'node:fs';
import { registerHooks } from 'node:module';
import { voiceKey } from '../../../js/core/voice-pieces.js';
// La librería de Supabase se baja de internet y acá no hace falta.
registerHooks({ resolve: (s, c, next) => s.startsWith('https:') ? { url: 'data:text/javascript,export const createClient=()=>({})', shortCircuit: true } : next(s, c) });
// Nada de esto dibuja: un navegador de mentira alcanza para leer los nombres.
const nada = new Proxy(function () {}, { get: (_, k) => k === Symbol.toPrimitive ? () => '' : nada, apply: () => nada, construct: () => nada, set: () => true });
for (const k of ['window', 'document', 'localStorage', 'navigator']) Object.defineProperty(globalThis, k, { value: nada, configurable: true });
Object.defineProperty(globalThis, 'localStorage', { value: { getItem: () => null, setItem() {} } });
const { GUIDES, displayName } = await import('../../../js/features/workout/exercise-guide.js');
const { CROSSFIT } = await import('../../../js/features/workout/crossfit-moves.js');
const root = new URL('../../../', import.meta.url), read = p => fs.readFileSync(new URL(p, root), 'utf8');

const U = ['cero', 'uno', 'dos', 'tres', 'cuatro', 'cinco', 'seis', 'siete', 'ocho', 'nueve', 'diez', 'once', 'doce', 'trece', 'catorce', 'quince',
  'dieciséis', 'diecisiete', 'dieciocho', 'diecinueve', 'veinte', 'veintiuno', 'veintidós', 'veintitrés', 'veinticuatro', 'veinticinco', 'veintiséis', 'veintisiete', 'veintiocho', 'veintinueve'];
const D = ['', '', '', 'treinta', 'cuarenta', 'cincuenta', 'sesenta', 'setenta', 'ochenta', 'noventa'];
const C = ['', 'ciento', 'doscientos', 'trescientos', 'cuatrocientos', 'quinientos', 'seiscientos', 'setecientos', 'ochocientos', 'novecientos'];
export function es(n) {
  if (n < 30) return U[n];
  if (n < 100) return D[n / 10 | 0] + (n % 10 ? ' y ' + U[n % 10] : '');
  if (n === 100) return 'cien';
  return C[n / 100 | 0] + (n % 100 ? ' ' + es(n % 100) : '');
}
// Delante de un nombre: veintiún minutos, treinta y un segundos.
const un = n => es(n).replace(/veintiuno$/, 'veintiún').replace(/uno$/, 'un');
const cap = s => s[0].toUpperCase() + s.slice(1);

const list = new Map();
const add = (key, say, kind) => { const k = voiceKey(key); if (k && !list.has(k)) list.set(k, { key: k, say: say || key, kind }); };
const range = (a, b) => Array.from({ length: b - a + 1 }, (_, i) => a + i);

// ---- Frases ----
for (const t of ['Descanso terminado', 'Descanso terminado. Siguiente serie', 'Serie terminada', 'Aguanta', 'Aguanta. Tu máximo', 'Aguanta suave', 'Respira tranquilo',
  'Relájate', 'Respira', 'Respira. Última ronda', 'Prepárate', 'Mitad', 'Mitad de tu récord', 'Pasaste tu récord', 'Terminaste. Respira normal', 'Diez segundos',
  'Faltan cien metros', 'Terminaste la carrera', 'Calentar', 'Rápido', 'Última. Rápido', 'A correr', 'Descanso', 'Enfriar', 'Un kilómetro']) add(t, t + '.', 'frase');
for (const n of [5, 10, 15, 20, 30]) { add(`Faltan ${n} segundos`, `Faltan ${es(n)} segundos.`, 'frase'); add(`${n} segundos. Prepárate`, `${cap(es(n))} segundos. Prepárate.`, 'frase'); }
// ---- Números con su palabra ----
add('un segundo', 'Un segundo.', 'n'); add('1 segundo', 'Un segundo.', 'n'); add('un minuto', 'Un minuto', 'n'); add('1 minuto', 'Un minuto', 'n'); add('una hora', 'Una hora', 'n');
add('cero segundos', 'Cero segundos.', 'n'); add('0 segundos', 'Cero segundos.', 'n');
for (const n of range(2, 59)) { add(`${n} segundos`, `${cap(un(n))} segundos.`, 'n'); add(`${n} minutos`, `${cap(un(n))} minutos`, 'n'); }
for (const n of range(2, 6)) add(`${n} horas`, `${cap(es(n))} horas`, 'n');
for (const n of range(1, 42)) add(`Kilómetro ${n}`, `Kilómetro ${es(n)}.`, 'n');
for (const n of range(1, 50)) add(`Vuelta ${n}`, `Vuelta ${es(n)}.`, 'n');
for (const n of [50, 60, 80, 100, 150, 200, 250, 300, 400, 500, 600, 800]) add(`${n} metros`, `${cap(es(n))} metros.`, 'n');
for (const t of ['1,2', '1,5', '1,6', '2', '2,5', '3', '4', '5', '6', '8', '10', '12', '15', '18', '21,1', '25', '30', '42,2']) {
  const [a, b] = t.split(','); add(`${t} kilómetros`, `${cap(un(+a))}${b ? ' coma ' + es(+b) : ''} kilómetros.`, 'n');
}
// ---- Sueltos, para armar cualquier otro ----
for (const n of [...range(0, 100), 200, 300, 400, 500, 600, 700, 800, 900]) add(String(n), cap(es(n)), 'suelto');
for (const t of ['ciento', 'coma', 'segundos', 'minutos', 'horas', 'metros', 'kilómetros', 'kilómetro', 'vuelta']) add(t, cap(t), 'suelto');
// ---- Tutorial: lo que lee cada app ----
const str = String.raw`(?:'((?:[^'\\]|\\.)*)'|"((?:[^"\\]|\\.)*)")`;
for (const [file, re] of [['js/features/tour.js', new RegExp(`title: ${str},\\s*text: ${str}`, 'g')], ['ios-native/Sources/GymTrackNative/Ajustes/Tour.swift', new RegExp(`TourStep\\(title: ${str}, text: ${str}`, 'g')]]) {
  for (const m of read(file).matchAll(re)) { const t = `${m[1] ?? m[2]}. ${m[3] ?? m[4]}`; add(t, t.replace('¡Listo!.', '¡Listo!'), 'tutorial'); }
}
// ---- Ejercicios: como se muestran ----
// Las palabras en inglés que la voz lee mal, escritas como suenan.
const SOUNDS = { 'pullover': 'púlover', 'muscle-up': 'másel ap', 'face pulls': 'feis puls', 'face pull': 'feis pul', 'dead bug': 'ded bag', 'glute ham raise': 'glut jam reis',
  'tibialis raise': 'tibialis reis', 'hammer': 'jámer', 'pallof': 'pálof', 'l-sit': 'ele sit', 'ghd': 'ge ache de', 'pike': 'paik', 'mountain climbers': 'mauntan claimers',
  'push jerk': 'push yerk', 'remo seal': 'remo sil', 'meadows': 'médous', 'pendlay': 'pendley', 'crunch': 'cranch' };
const names = read('ios-native/scripts/voz/nombres.txt').trim().split('\n');
const shown = new Set([...names, ...CROSSFIT.map(c => c.name)].map((name, i) => displayName({ name, id: null })));
for (const g of GUIDES) shown.add(g.name);
for (const n of shown) {
  const t = n.replace(/\([^)]*\)/g, ' ').replace(/45°/g, '45 grados').replace(/\d+/g, d => es(+d)).replace(/\s*\/\s*/g, ', ').replace(/\s+/g, ' ').trim();
  const say = t[0] + t.slice(1).toLowerCase().replace(/\bbarra z\b/, 'barra zeta').replace(/\bcerrado v\b/, 'cerrado en ve').replace(/\bbarra t\b|\ben t\b/, m => m[0] === 'b' ? 'barra te' : 'en te') + '.';
  add(n, say, 'ejercicio');
  const voz = say.toLowerCase().replace(new RegExp(Object.keys(SOUNDS).join('|'), 'g'), w => SOUNDS[w]), c = list.get(voiceKey(n));
  if (voz !== say.toLowerCase() && c?.say === say) c.voz = cap(voz);
}
console.log(JSON.stringify([...list.values()], null, 1));
