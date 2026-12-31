// Vuelve a calcular en apnea-web.json lo que sale de js/features/apnea/tables.js
// (ajustes, avisos y preparación del récord). Las entradas de siempre se quedan.
//   node ios-native/Tests/GymTrackCoreTests/Datos/apnea.mjs
import { readFileSync, writeFileSync } from 'node:fs';
import { normalizePrefs, buildTable, tablePhases, recordPhases, cueTimes } from '../../../../js/features/apnea/tables.js';

const file = new URL('./apnea-web.json', import.meta.url);
const d = JSON.parse(readFileSync(file, 'utf8'));

const prefs = [
  { relaxSec: 0, warmHolds: 9, finalSec: 5, cueBefore: 3, cueHalf: false, cueLeft: 15.4, cueEvery: 500, cueTicks: false, cueMinute: false, cueBest: true, cueMarks: [90, 45, 45, 2, 2000, 60.5, 30, 12] },
  { relaxSec: null, warmHolds: '1', cueBefore: 0, cueLeft: 'x', cueTicks: 0, cueBest: 1, cueMarks: ['30', null, 20] },
  { cueMarks: 'no', relaxSec: 9999, cueEvery: -4 }
];
const seen = new Set(d.prefs.map(c => JSON.stringify(c.in)));
d.prefs = [...d.prefs.map(c => c.in), ...prefs.filter(p => !seen.has(JSON.stringify(p)))].map(x => ({ in: x, out: normalizePrefs(x) }));

d.merge.forEach(m => { m.out.prefs = normalizePrefs({ ...m.account?.prefs, ...m.phone?.prefs }); });

const all = { relaxSec: 60, warmHolds: 3, finalSec: 60, cueBefore: 15, cueLeft: 10, cueEvery: 15, cueBest: true, cueMarks: [20, 44, 45] };
d.record = [[0, {}], [142, {}], [142, { warmHolds: 0 }], [142, { warmHolds: 1 }], [205.5, all], [600, {}]]
  .map(([pb, p]) => ({ pb, prefs: p, phases: recordPhases(pb, p) }));

const cues = [];
for (const [pb, p] of [[142, {}], [142, all], [40, all], [300, { cueHalf: false, cueTicks: false, cueMinute: false }]]) {
  for (const type of ['co2', 'o2']) {
    const phases = tablePhases(buildTable(type, pb, { rounds: 3 }), p.relaxSec ?? 120);
    for (const offset of [0, 7.5]) cues.push({ phases, offset, prefs: p, pb });
  }
  for (const offset of [0, 31]) cues.push({ phases: recordPhases(pb, p), offset, prefs: p, pb });
}
cues.push({ phases: [{ kind: 'open', sec: 0, round: 0 }], offset: 3, prefs: all, pb: 0 });
d.cues = cues.map(c => ({ ...c, cues: cueTimes(c.phases, c.offset, c.prefs, c.pb).cues }));

writeFileSync(file, JSON.stringify(d));
