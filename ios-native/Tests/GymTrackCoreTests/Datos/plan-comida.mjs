// Corre en la web el plan de comida, los planes pegados como texto, las metas con fecha y lo
// que propone el coach, y guarda lo que da (plan-comida.json) para comparar con la app nativa.
//   node plan-comida.mjs   (después de cambiar plan-data.js, plan-text.js, coach-goal.js, targets.js o foods.js)
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url)), repo = path.resolve(here, '../../../..');
let tmp;
export async function loadWeb(f) {
  if (!tmp) {
    tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'plan-'));
    fs.cpSync(path.join(repo, 'js'), path.join(tmp, 'js'), { recursive: true });
    fs.writeFileSync(path.join(tmp, 'package.json'), '{"type":"module"}');
    const mem = new Map();
    globalThis.localStorage = { getItem: k => mem.get(k) ?? null, setItem: (k, v) => mem.set(k, v), removeItem: k => mem.delete(k) };
    globalThis.document ||= { querySelector() {}, addEventListener() {} };
    process.on('exit', () => fs.rmSync(tmp, { recursive: true, force: true }));
  }
  return import(pathToFileURL(path.join(tmp, 'js', f.startsWith('core/') ? f : 'features/' + f)));
}

async function main() {
  // Los días se cuentan desde hoy: se fija la fecha de las pruebas.
  const Real = Date, now = new Real(2026, 11, 31, 21, 30).getTime();
  globalThis.Date = class extends Real { constructor(...a) { if (a.length) super(...a); else super(now); } static now() { return now; } };
  const P = await loadWeb('food/plan-data.js'), T = await loadWeb('food/plan-text.js'), C = await loadWeb('coach-goal.js'), G = await loadWeb('food/targets.js');
  const { state } = await loadWeb('core/state.js'), { rules } = { rules: fs.readFileSync(path.join(repo, 'js/features/coach.js'), 'utf8').match(/COACH_RULES = (\[[\s\S]*?\n\])\.join/)[1] };
  const day = n => `2027-${String(1 + Math.floor(n / 28)).padStart(2, '0')}-${String(1 + n % 28).padStart(2, '0')}`;
  const item = i => [i.food.id, i.grams, 'qty' in i ? i.qty : 'sin', i.kcal, i.protein_g];

  const prefs = [{ meals: 4 }, { meals: 3, avoid: ['cerdo', 'pescado'], words: 'aguacates, brocli, queso' }, { meals: 5, easy: true }, { meals: 2 },
    { meals: 4, avoid: ['res', 'cerdo', 'pollo', 'pescado', 'mariscos', 'huevo', 'lacteos'] }, { meals: 4, avoid: ['lacteos', 'gluten'], words: 'tomate' }, { meals: 3, avoid: P.AVOID.map(a => a.id) }];
  const goals = [{ kcal: 2400, protein_g: 165 }, { kcal: 1830, protein_g: 150 }, { kcal: 3470, protein_g: 150 }];
  const days = [];
  prefs.forEach((p, i) => goals.forEach((goal, g) => { for (let n = 0; n < (i < 3 ? 6 : 3); n++) {
    const d = day(n * 5 + i + g), swaps = n % 3 === 1 ? { Almuerzo: 'lentejas' } : {};
    const eaten = n % 3 === 2 ? { names: ['desayuno'], kcal: 640, protein_g: 31.5 } : null;
    const r = P.buildDay(d, p, goal, swaps, eaten);
    days.push({ day: d, prefs: { kind: 'auto', avoid: [], words: '', ...p, swaps: { [d]: swaps } }, goal, eaten, next: P.nextDish(d, p, swaps, 'Cena'),
      meals: r.meals.map(m => ({ name: m.name, title: m.title, dish: m.dish, options: m.options, done: m.done, items: m.items.map(item) })), kcal: r.kcal, protein: r.protein_g });
  } }));

  const words = ['aguacates, brocli, queso', 'pan; tomate', 'arroz blanco', 'la, de', ''].map(w => ({ w, out: P.avoidWords(w).map(x => [x.text, x.foods.map(f => f.id)]) }));

  // El último, con productos propios: se encuentran primero, y un suplemento solo si es suyo.
  const own = [{ id: 'propio-1', n: 'Proteína Whey Vainilla', p: 78, c: 8, f: 6, kcal: 400, u: ['1 porción', 32] }, { id: 'propio-2', n: 'Galletas Chiky caseras', p: 6, c: 70, f: 20, kcal: 484 }, { id: 'propio-3', n: '***', p: 1, c: 1, f: 1, kcal: 17 }];
  const all = JSON.parse(fs.readFileSync(path.join(here, 'plan-comida-textos.json'), 'utf8')).map(t => [t, []]);
  all.push(['Desayuno: 1 porción de whey, 30 g de galletas caseras, 200 g de arroz\nCena: 1 batido, 150 g de atún', own]);
  const texts = all.map(([text, mine]) => {
    const r = T.readMealPlan(text, T.foodIndex(mine));
    return { text, own: mine, days: r.days.map(d => ({ on: d.on, title: T.dayTitle(d), meals: d.meals.map(m => ({ name: m.name, items: m.items.map(i => [i.text, i.food?.id ?? null, i.sure, i.grams, i.qty, i.about]) })) })) };
  });

  const u = t => ({ role: 'user', text: t }), a = t => ({ role: 'assistant', text: t });
  const chat = [u('Puedes revisar el consumo de calorías diarias para la meta de bajar de grasa'), a('¿Queremos calcular tus calorías?'), u('Tengo un objetivo en los próximos 15 días de cortar lo más que pueda'),
    a('Hacé un déficit moderado (máximo 500 kcal por debajo de tu mantenimiento)'), u('Las 2'), a('Apuntá a un déficit de unas 700-800 kcal diarias'), u('Hare CrossFit, pero estaré una semana de paseo'),
    a('Mantené el déficit que calculamos (700-800 kcal menos)'), u('puedes cambiar los ajustes de gym track para el déficit?')];
  const coach = [['Podés ajustar tus calorías restando esas 700-800 kcal.', chat], ['Dale.\n[META cut 750 15]', chat], ['Dale.\n```\nMETA: cut, 750 kcal, 15 días\n```', chat], ['Listo\n[META mantener]', chat],
    ['[META bulk 0 30]', chat], ['**[META cut 500 0]**', chat], ['Uno.\n\n[META cut 400 200]\n\nDos.', chat], ['Descansá 2 minutos', [u('¿cuánto descanso?')]], ['Un déficit de 500 kcal es normal', [u('¿qué es un déficit?')]],
    ['Bajá 500 kcal', [u('ponme en déficit de 600 calorias por 3 semanas')]]].map(([reply, before]) => ({ reply, before, ...C.coachProposal(reply, before) }));

  // Metas con fecha, límite y lo que vuelve después
  const person = (x = {}) => ({ sex: 'm', birthdate: '2004-05-10', height_cm: 178, activity_level: 'active', goal: 'powerbuilding', ...x });
  const cases = [[person(), 82, {}], [person(), 82, { protein_g: 180, kcal: 2800, auto: false }], [person({ activity_level: 'sedentary' }), 82, {}], [person({ birthdate: '2010-05-10' }), 70, {}], [person(), 55, {}],
    [person(), 82, {}, { goal: 'cut', activity: 'moderate', deficit: 300, until: '2027-01-05', next: 'maintain' }], [person(), 82, {}, { goal: 'cut', activity: null, deficit: 300, until: '2026-12-20', next: 'maintain' }]];
  const proposals = [{ goal: 'cut', deficit: 900, days: 15 }, { goal: 'cut', deficit: 300, days: 0 }, { goal: 'cut', deficit: 0, days: 10 }, { goal: 'maintain', deficit: 0, days: 0 }];
  const targets = cases.flatMap(([profile, kg, goalsNow, settings]) => proposals.map(proposal => {
    state.db.userProfile = profile; state.db.bodyweight = [{ id: '1', date: '2026-12-28', weight: kg }]; state.db.userGoals = {};
    G.applyTargets(settings || { goal: null, activity: null });
    const next = G.proposedSettings(proposal, goalsNow), used = { ...goalsNow, auto: true };
    G.applyTargets(next);
    const at = d => { const t = G.computeTargets({ day: d }), e = G.effectiveGoals(used, d); return { day: d, goal: t.goalKey, kcal: t.kcal, protein: t.protein, limit: t.limit, deficit: t.deficit, cut: G.cutText(t), eff: [e.kcal, e.protein_g, e.auto] }; };
    return { profile, kg, goals: goalsNow, settings: settings || null, proposal, next, days: ['2026-12-31', '2027-01-14', '2027-01-15'].map(at),
      context: C.foodContext({ t: { ...G.computeTargets(), goalLabel: G.computeTargets().goal.label }, eff: G.effectiveGoals(used), eaten: { kcal: 0, protein_g: 0 }, plan: null, cut: G.cutText(G.computeTargets()).replace(/\.$/, '') }) };
  }));

  fs.writeFileSync(path.join(here, 'plan-comida.json'), JSON.stringify({ days, words, texts, coach, targets }));
  const file = path.join(here, 'ajustes-coach.json'), old = JSON.parse(fs.readFileSync(file, 'utf8'));
  old.reglas = Function(`return ${rules}`)().join('\n');
  fs.writeFileSync(file, JSON.stringify(old));
  console.log(`${days.length} días, ${texts.length} textos, ${coach.length} respuestas, ${targets.length} metas`);
}
if (process.argv[1] === fileURLToPath(import.meta.url)) await main();
