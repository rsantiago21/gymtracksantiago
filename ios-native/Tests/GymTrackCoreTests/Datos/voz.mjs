// Todo lo que pueden decir las apps, con los pedazos que usa la web: escribe voz.json, que
// revisa VozTests. Falla si a algo le falta un pedazo o si el índice no cuadra con el archivo.
//   node ios-native/Tests/GymTrackCoreTests/Datos/voz.mjs
import fs from 'node:fs';
import { voicePieces } from '../../../../js/core/voice-pieces.js';
import { saySecs, stepSay, READY_RUNS, runSteps } from '../../../../js/features/rutas/run.js';
import { spokenTime } from '../../../../js/features/apnea/tables.js';
const root = new URL('../../../../', import.meta.url), voz = f => new URL(`assets/voz/${f}`, root);
const [a, b] = ['mujer-1', 'hombre-1'].map(n => ({ n, clips: JSON.parse(fs.readFileSync(voz(n + '.json'))), size: fs.statSync(voz(n + '.bin')).size }));
const keys = Object.keys(a.clips).sort();
if (JSON.stringify(keys) !== JSON.stringify(Object.keys(b.clips).sort())) throw Error('Las dos voces no tienen lo mismo');
for (const v of [a, b]) for (const [k, [at, len]] of Object.entries(v.clips)) if (!(at >= 0 && len > 200 && at + len <= v.size)) throw Error(`${v.n}: ${k}`);

const T = new Set(['Descanso terminado', 'Descanso terminado. Siguiente serie', 'Serie terminada', 'Aguanta', 'Aguanta. Tu máximo', 'Aguanta suave', 'Respira tranquilo', 'Relájate',
  'Respira', 'Respira. Última ronda', 'Mitad', 'Mitad de tu récord', 'Pasaste tu récord', 'Terminaste. Respira normal', 'Diez segundos', 'Faltan cien metros', 'Terminaste la carrera']);
for (const n of [5, 10, 15, 30]) { T.add(`${n} segundos`); T.add(`${n} segundos. Prepárate`); T.add(`Faltan ${n} segundos`); }
for (let s = 0; s <= 900; s++) T.add(spokenTime(s));
for (let s = 0; s <= 12000; s += 7) { T.add(`Vuelta ${s % 120}. ${saySecs(s)}`); T.add(`Kilómetro ${s % 100 + 1}. ${saySecs(s)}`); }
const goals = [null, ...[10, 15, 45, 60, 75, 90, 600, 3600, 4500, 10800].map(s => ({ s })), ...[50, 60, 80, 100, 150, 437, 999, 1000, 1200, 1500, 1750, 2050, 2500, 21097, 42195].map(m => ({ m })), { open: true }].filter(Boolean);
for (const kind of ['warm', 'work', 'rest', 'cool']) for (const goal of goals) for (const [rep, reps] of [[1, 1], [1, 6], [6, 6]]) T.add(stepSay({ kind, rep, reps, goal }));
for (const n of ['Press de banca', 'Sentadilla', 'Curl de Bíceps con Barra Z', 'Dominadas supinas (chin-up)', 'Un ejercicio mío', 'Abdominales en V']) T.add(`Descanso terminado. Siguiente serie: ${n}`);
const has = k => Object.hasOwn(a.clips, k), cases = {};
for (const t of T) { const p = voicePieces(t, has); if (!p) throw Error(`Sin voz: ${t}`); cases[t] = p; }
if (cases['Descanso terminado. Siguiente serie: Un ejercicio mío'].join() !== 'descanso terminado siguiente serie') throw Error('El ejercicio propio');
fs.writeFileSync(new URL('voz.json', import.meta.url), JSON.stringify({ keys, cases, none: ['Hola mundo', '', '...'] }));
console.log(`${keys.length} pedazos, ${T.size} frases`);
