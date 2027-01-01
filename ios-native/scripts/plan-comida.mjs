// Genera Sources/GymTrackCore/Comida/MealPlanData.swift con los platos y las preguntas de la web.
// Correr después de cambiar js/features/food/plan-data.js:
//   node ios-native/scripts/plan-comida.mjs && node ios-native/Tests/GymTrackCoreTests/Datos/plan-comida.mjs
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { loadWeb } from '../Tests/GymTrackCoreTests/Datos/plan-comida.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const P = await loadWeb('food/plan-data.js');
const q = s => JSON.stringify(s);
const part = x => `.init(food: ${q(x.food)}, base: ${x.base}, min: ${x.min}, max: ${x.max}, unit: ${x.unit})`;
fs.writeFileSync(path.join(here, '../Sources/GymTrackCore/Comida/MealPlanData.swift'), `// Platos y preguntas del plan de comida. Lo escribe ios-native/scripts/plan-comida.mjs
// desde js/features/food/plan-data.js: no cambiar a mano.

extension Food {
    static let planMeals: [Int: [Slot]] = [
${Object.entries(P.PLAN_MEALS).map(([n, l]) => `        ${n}: [${l.map(([name, kind, share]) => `.init(name: ${q(name)}, kind: ${q(kind)}, share: ${share})`).join(', ')}],`).join('\n')}
    ]
    public static let avoidGroups: [AvoidGroup] = [
${P.AVOID.map(a => `        .init(id: ${q(a.id)}, label: ${q(a.label)}, words: [${a.words.split(' ').map(q).join(', ')}], except: ${q(a.except || '')}),`).join('\n')}
    ]
    static let allDishes: [Dish] = breakfasts + mains + snacks
${[['breakfasts', 'D'], ['mains', 'F'], ['snacks', 'M']].map(([v, k]) => `    private static let ${v}: [Dish] = [
${P.DISHES.filter(d => d.kind === k).map(d => `        Dish(id: ${q(d.id)}, name: ${q(d.name)}, kind: ${q(k)}, easy: ${d.easy}, plant: ${P.PLANT.includes(d.id)}, vegan: ${P.VEGAN.includes(d.id)}, parts: [
            ${d.foods.map(part).join(',\n            ')},
        ]),`).join('\n')}
    ]`).join('\n')}
}
`);
console.log(`${P.DISHES.length} platos`);
