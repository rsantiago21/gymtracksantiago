// Lee entrenos escritos con la web (routine-text.js) y guarda lo que da, para comparar con RoutineText.swift.
//   node texto.mjs <carpeta del repo>   (después de cambiar routine-text.js, sus datos o crossfit-moves.js)
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const repo = path.resolve(process.argv[2] || path.join(here, '../../../..'));
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'texto-'));
fs.cpSync(path.join(repo, 'js'), path.join(tmp, 'js'), { recursive: true });
fs.writeFileSync(path.join(tmp, 'package.json'), '{"type":"module"}');
const load = f => import(pathToFileURL(path.join(tmp, 'js/features', f)));
const T = await load('routine-text.js');
const G = await load('workout/crossfit-moves.js');

const { catalog, texts, coach } = JSON.parse(fs.readFileSync(path.join(here, 'texto-casos.json'), 'utf8'));
const index = T.exerciseIndex(catalog);
const item = x => ({ text: x.text, name: x.name, sure: x.sure, look: x.look, type: x.type, tip: x.tip, sets: x.sets ?? null, reps: x.list ? x.list.join('-') : x.reps ?? '', sec: x.sec ?? '', w: x.w ?? null });
const all = r => r && ({ title: r.title, note: r.note, clear: r.clear, items: r.items.map(item) });
const words = [...new Set([...index.names, ...catalog.map(e => e.also).filter(Boolean), ...texts.flatMap(t => t.split('\n'))])];
const out = {
  keys: words.map(w => [w, T.keyOf(w)]),
  read: texts.map(t => ({ text: t, out: all(T.readWorkout(t, index)) })),
  coach: coach.map(c => ({ reply: c, out: all(T.readCoach(c, index)) })),
  request: T.coachRequest(texts[0], index),
  moves: G.CROSSFIT.map(m => { const g = G.crossfitGuide(m.name); return [m.name, g.key, g.name, g.img, g.muscles, g.anatomy, g.how]; })
};
fs.writeFileSync(path.join(here, 'texto-web.json'), JSON.stringify(out));
fs.rmSync(tmp, { recursive: true });
console.log(`${texts.length} entrenos, ${words.length} nombres`);
