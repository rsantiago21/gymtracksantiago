// Pasa la lista de alimentos de la web (js/features/food/foods.js) a la app nativa (FoodsData.swift) y guarda
// lo que da la web con ella en comida-web.json, para comparar en ComidaTests.swift.
//   node comida.mjs   (después de cambiar foods.js)
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url)), repo = path.join(here, '../../../..');
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'comida-'));
fs.cpSync(path.join(repo, 'js'), path.join(tmp, 'js'), { recursive: true });
fs.writeFileSync(path.join(tmp, 'package.json'), '{"type":"module"}');
const F = await import(pathToFileURL(path.join(tmp, 'js/features/food/foods.js')));

const sources = [...new Set(F.FOODS.map(f => f.src).filter(Boolean))];
const rows = F.FOODS.map(f => {
  const cells = [f.id, f.n, f.k, f.p, f.c, f.f, f.kcal, f.u?.[0] ?? '', f.u?.[1] ?? '', f.note ?? '', f.src ? sources.indexOf(f.src) : ''];
  if (cells.some(c => /[|\n"\\]/.test(String(c)))) throw new Error('Signo que no va: ' + f.id);
  return cells.join('|');
});
if (new Set(F.FOODS.map(f => f.id)).size !== rows.length) throw new Error('Hay un id repetido');
fs.writeFileSync(path.join(repo, 'ios-native/Sources/GymTrackCore/Comida/FoodsData.swift'), `// Alimentos con valores por 100 g. Lo escribe Tests/GymTrackCoreTests/Datos/comida.mjs desde la web
// (js/features/food/foods.js, donde dice de dónde sale cada uno): no cambiarlo a mano.
// Es texto y no una lista de Swift porque con cientos de filas el compilador tarda mucho.
extension Food {
    static let sources = [
${sources.map(s => `        ${JSON.stringify(s)},`).join('\n')}
    ]
    // id | nombre | palabras para buscar | proteína | carbohidratos | grasa | kcal | porción | sus gramos | nota | fuente
    static let table = """
${rows.map(r => '    ' + r).join('\n')}
    """
}
`);

const file = path.join(here, 'comida-web.json'), web = JSON.parse(fs.readFileSync(file, 'utf8'));
web.foods = F.FOODS.map(f => ({
  id: f.id, n: f.n, src: f.src ?? null, note: f.note ?? null,
  macros: [37, 100, 163.5, 250, 0].map(g => { const m = F.macrosFor(f, g); return [g, m.protein_g, m.carbs_g, m.fat_g, m.kcal]; }),
  unit: F.unitOf(f)
}));
const queries = ['pollo', 'huevo', 'huevos', 'POLLO cocida', 'carne', 'maní', 'pan', 'papa', 'a', 'leche desc', 'leche con chocolate', 'xyz', ' ', 'de',
  'beef raw', 'ca', 'res', 'naranjitas', 'Naranitas', 'dos pinos', 'yogures', 'melocotones', 'queso', 'galletas', 'piña', 'ñame', 'llata', '2%', 'jack\'s'];
web.search = queries.map(q => ({ q, ids: F.searchFoods(q).map(f => f.id) }));
// Productos propios (label.js): lo escrito, el alimento que sale y cómo vuelve a los cuadros.
const L = await import(pathToFileURL(path.join(tmp, 'js/features/food/label.js')));
const form = x => ({ ...L.emptyLabel(), name: 'Galletas', serving: '30', energy: '140', p: '2,5', c: '20', f: '5,5', ...x });
web.labels = [form(), form({ unit: 'paquete', unitG: '90' }), form({ per: '100', energy: '467', p: '8.3', c: '66,7', f: '18,3' }), form({ per: '100', energy: '467', p: '8,3', c: '66,7', f: '18,3', unit: 'barra', unitG: '45,5' }),
  form({ energy: '586', kj: true }), form({ energy: '586' }), form({ energy: '140', kj: true }), form({ energy: '90' }), form({ serving: '13', energy: '65', p: '1', c: '8', f: '3' }), form({ name: '  Agua   con gas ', serving: '355', energy: '0', p: '', c: '0', f: '' }),
  form({ name: ' ' }), form({ serving: '' }), form({ energy: '' }), form({ serving: '20' }), form({ serving: '15,5', energy: '400', p: '0', c: '0', f: '14' }), form({ per: '100', energy: '1950', p: '8', c: '60', f: '20' })]
  .map(i => { const r = L.readLabel(i); return { in: i, error: r.error ?? null, warn: r.warn ?? '', food: r.food ?? null, form: r.food ? L.labelForm(r.food) : null }; });
const own = ['Galletas de avena', 'Batido Pan', 'Ñoquis'];
web.ownSearch = ['galletas', 'pan', 'avena', 'noquis'].map(q => ({ q, own, ids: F.searchFoods(q, 20, own.map(n => ({ id: n, n }))).map(f => f.id) }));
fs.writeFileSync(file, JSON.stringify(web));
fs.rmSync(tmp, { recursive: true });
console.log(`${rows.length} alimentos`);
