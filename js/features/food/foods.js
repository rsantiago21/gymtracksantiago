// =========================================================
// js/features/food/foods.js
// Lista de alimentos comunes con valores por 100 g.
// Valores de referencia de USDA FoodData Central (SR Legacy),
// redondeados. Para el dato exacto de cualquier otro alimento, la
// ventana de Comida busca en la base completa de USDA por internet.
// Cocido = peso ya cocinado. La carne pierde ~25-30% de peso al
// cocinarse, por eso crudo y cocido dan números distintos.
//
// Campos: id, n (nombre), k (palabras para buscar, también en inglés),
//   p (proteína g), c (carbohidratos g), f (grasa g), kcal,
//   u (porción típica: [etiqueta, gramos]) opcional, note opcional.
// =========================================================
export const BUILTIN_SOURCE = 'USDA FoodData Central (SR Legacy), redondeado';

export const FOODS = [
  // ---------- Carnes ----------
  { id: 'res-magra-cocida', n: 'Bistec de res magro, cocido', k: 'carne res bistec steak beef lomo solomo magro asado plancha', p: 30, c: 0, f: 6, kcal: 175, u: ['1 bistec', 150] },
  { id: 'res-magra-cruda', n: 'Bistec de res magro, crudo', k: 'carne res bistec steak beef lomo solomo magro crudo raw', p: 22, c: 0, f: 4.5, kcal: 130, u: ['1 bistec', 200], note: 'Si lo pesás antes de cocinar' },
  { id: 'res-grasa-cocida', n: 'Bistec de res con grasa, cocido', k: 'carne res bistec steak beef costilla entraña ribeye grasa', p: 26, c: 0, f: 15, kcal: 245, u: ['1 bistec', 150] },
  { id: 'res-molida-cocida', n: 'Carne molida de res, cocida', k: 'carne molida res ground beef picadillo hamburguesa', p: 26, c: 0, f: 15, kcal: 250, note: '85% magra' },
  { id: 'res-molida-cruda', n: 'Carne molida de res, cruda', k: 'carne molida res ground beef crudo raw', p: 18.5, c: 0, f: 15, kcal: 215, note: '85% magra' },
  { id: 'pollo-pechuga-cocida', n: 'Pechuga de pollo sin piel, cocida', k: 'pollo pechuga chicken breast plancha asado', p: 31, c: 0, f: 3.6, kcal: 165, u: ['1 pechuga', 170] },
  { id: 'pollo-pechuga-cruda', n: 'Pechuga de pollo sin piel, cruda', k: 'pollo pechuga chicken breast crudo raw', p: 22.5, c: 0, f: 2.6, kcal: 120, note: 'Si la pesás antes de cocinar' },
  { id: 'pollo-muslo-cocido', n: 'Muslo de pollo sin piel, cocido', k: 'pollo muslo contramuslo pierna chicken thigh', p: 26, c: 0, f: 11, kcal: 209 },
  { id: 'cerdo-lomito-cocido', n: 'Lomito de cerdo, cocido', k: 'cerdo chancho lomo lomito posta pork tenderloin', p: 26, c: 0, f: 3.5, kcal: 143 },
  { id: 'cerdo-chuleta-cocida', n: 'Chuleta de cerdo, cocida', k: 'cerdo chancho chuleta pork chop', p: 26, c: 0, f: 11, kcal: 210 },
  { id: 'tilapia-cocida', n: 'Pescado blanco (tilapia), cocido', k: 'pescado tilapia corvina fish filete', p: 26, c: 0, f: 2.7, kcal: 128 },
  { id: 'salmon-cocido', n: 'Salmón, cocido', k: 'salmon pescado fish', p: 22, c: 0, f: 12.4, kcal: 206 },
  { id: 'atun-agua', n: 'Atún en agua, escurrido', k: 'atun lata tuna agua', p: 25.5, c: 0, f: 0.8, kcal: 116, u: ['1 lata escurrida', 120] },
  { id: 'atun-aceite', n: 'Atún en aceite, escurrido', k: 'atun lata tuna aceite oil', p: 29, c: 0, f: 8.2, kcal: 198, u: ['1 lata escurrida', 120] },
  { id: 'camarones-cocidos', n: 'Camarones, cocidos', k: 'camaron camarones shrimp mariscos', p: 24, c: 0.2, f: 0.3, kcal: 99 },

  // ---------- Huevos y lácteos ----------
  { id: 'huevo', n: 'Huevo entero', k: 'huevo egg cocido duro revuelto', p: 12.6, c: 0.7, f: 9.5, kcal: 143, u: ['1 huevo', 50] },
  { id: 'huevo-frito', n: 'Huevo frito', k: 'huevo frito egg fried', p: 13.6, c: 0.8, f: 14.8, kcal: 196, u: ['1 huevo', 46] },
  { id: 'clara', n: 'Clara de huevo', k: 'clara huevo egg white', p: 10.9, c: 0.7, f: 0.2, kcal: 52, u: ['1 clara', 33] },
  { id: 'leche-entera', n: 'Leche entera', k: 'leche milk entera', p: 3.2, c: 4.8, f: 3.3, kcal: 61, u: ['1 vaso (250 ml)', 250] },
  { id: 'leche-descremada', n: 'Leche descremada', k: 'leche milk descremada light skim', p: 3.4, c: 5, f: 0.1, kcal: 34, u: ['1 vaso (250 ml)', 250] },
  { id: 'yogur-griego', n: 'Yogur griego natural sin grasa', k: 'yogur yogurt griego greek', p: 10.3, c: 3.6, f: 0.4, kcal: 59 },
  { id: 'queso-mozzarella', n: 'Queso mozzarella', k: 'queso mozzarella cheese', p: 22, c: 2.2, f: 22, kcal: 300, u: ['1 tajada', 30] },
  { id: 'natilla', n: 'Natilla', k: 'natilla crema agria sour cream', p: 2.4, c: 4.6, f: 19, kcal: 198, u: ['1 cucharada', 15] },

  // ---------- Granos, harinas y tubérculos ----------
  { id: 'arroz-cocido', n: 'Arroz blanco, cocido', k: 'arroz rice blanco cocido', p: 2.7, c: 28, f: 0.3, kcal: 130, u: ['1 taza', 160] },
  { id: 'arroz-crudo', n: 'Arroz blanco, crudo', k: 'arroz rice blanco crudo raw', p: 7.1, c: 80, f: 0.7, kcal: 365, note: 'Si lo pesás antes de cocinar' },
  { id: 'frijoles-negros', n: 'Frijoles negros, cocidos', k: 'frijoles negros black beans', p: 8.9, c: 23.7, f: 0.5, kcal: 132, u: ['1 taza', 170] },
  { id: 'lentejas', n: 'Lentejas, cocidas', k: 'lentejas lentils', p: 9, c: 20, f: 0.4, kcal: 116 },
  { id: 'garbanzos', n: 'Garbanzos, cocidos', k: 'garbanzos chickpeas', p: 8.9, c: 27.4, f: 2.6, kcal: 164 },
  { id: 'tortilla-maiz', n: 'Tortilla de maíz', k: 'tortilla maiz corn', p: 5.7, c: 44.6, f: 2.9, kcal: 218, u: ['1 tortilla', 30] },
  { id: 'tortilla-harina', n: 'Tortilla de harina', k: 'tortilla harina flour wrap', p: 8.3, c: 51.6, f: 8, kcal: 312, u: ['1 tortilla', 45] },
  { id: 'pan-blanco', n: 'Pan blanco', k: 'pan bread blanco cuadrado', p: 9, c: 49, f: 3.2, kcal: 265, u: ['1 rebanada', 28] },
  { id: 'pan-integral', n: 'Pan integral', k: 'pan bread integral whole wheat', p: 12.4, c: 42.7, f: 3.5, kcal: 252, u: ['1 rebanada', 32] },
  { id: 'avena', n: 'Avena en hojuelas, cruda', k: 'avena oats oatmeal hojuelas', p: 13.2, c: 67.7, f: 6.5, kcal: 379, u: ['1/2 taza', 40] },
  { id: 'pasta-cocida', n: 'Pasta, cocida', k: 'pasta espagueti macarrones fideos spaghetti', p: 5.8, c: 30.9, f: 0.9, kcal: 158, u: ['1 taza', 140] },
  { id: 'papa-cocida', n: 'Papa, cocida', k: 'papa patata potato hervida', p: 1.9, c: 20, f: 0.1, kcal: 87 },
  { id: 'camote', n: 'Camote, horneado', k: 'camote batata sweet potato', p: 2, c: 20.7, f: 0.2, kcal: 90 },
  { id: 'platano-maduro', n: 'Plátano maduro, cocido u horneado', k: 'platano maduro plantain', p: 0.8, c: 31, f: 0.2, kcal: 116 },

  // ---------- Frutas y verduras ----------
  { id: 'banano', n: 'Banano', k: 'banano banana guineo', p: 1.1, c: 22.8, f: 0.3, kcal: 89, u: ['1 banano', 118] },
  { id: 'manzana', n: 'Manzana', k: 'manzana apple', p: 0.3, c: 13.8, f: 0.2, kcal: 52, u: ['1 manzana', 180] },
  { id: 'papaya', n: 'Papaya', k: 'papaya', p: 0.5, c: 10.8, f: 0.3, kcal: 43 },
  { id: 'pina', n: 'Piña', k: 'pina pineapple', p: 0.5, c: 13.1, f: 0.1, kcal: 50 },
  { id: 'aguacate', n: 'Aguacate', k: 'aguacate avocado palta', p: 2, c: 8.5, f: 14.7, kcal: 160 },
  { id: 'brocoli', n: 'Brócoli, cocido', k: 'brocoli broccoli verdura', p: 2.4, c: 7.2, f: 0.4, kcal: 35 },
  { id: 'tomate', n: 'Tomate', k: 'tomate tomato ensalada', p: 0.9, c: 3.9, f: 0.2, kcal: 18 },
  { id: 'vegetales-mixtos', n: 'Vegetales mixtos, cocidos', k: 'vegetales verduras mixtos ensalada zanahoria vainica', p: 2.9, c: 13.1, f: 0.2, kcal: 65 },

  // ---------- Grasas y semillas ----------
  { id: 'mantequilla-mani', n: 'Mantequilla de maní', k: 'mantequilla mani peanut butter', p: 25, c: 20, f: 50, kcal: 588, u: ['1 cucharada', 16] },
  { id: 'mani', n: 'Maní', k: 'mani cacahuate peanuts', p: 25.8, c: 16, f: 49, kcal: 567 },
  { id: 'almendras', n: 'Almendras', k: 'almendras almonds', p: 21, c: 22, f: 50, kcal: 579 },
  { id: 'aceite', n: 'Aceite (cualquiera)', k: 'aceite oil oliva', p: 0, c: 0, f: 100, kcal: 884, u: ['1 cucharada', 14] },
];

export function normalizeFood(s) {
  return String(s || '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').trim();
}

const INDEX = FOODS.map(f => ({ f, hay: normalizeFood(f.n + ' ' + f.k) }));

// Busca por todas las palabras (sin tildes). Primero los que empiezan
// con lo escrito.
export function searchFoods(query, limit = 8) {
  const words = normalizeFood(query).split(/\s+/).filter(Boolean);
  if (!words.length) return [];
  const hits = INDEX.filter(x => words.every(w => x.hay.includes(w)));
  const first = words[0];
  hits.sort((a, b) => {
    const an = normalizeFood(a.f.n).startsWith(first) ? 0 : 1;
    const bn = normalizeFood(b.f.n).startsWith(first) ? 0 : 1;
    return an - bn;
  });
  return hits.slice(0, limit).map(x => x.f);
}

export function foodById(id) {
  return FOODS.find(f => f.id === id) || null;
}

// Unidad para anotar por cantidad (2 huevos, 1 bistec) o null si el alimento
// va solo en gramos. Lo que se mide en taza (arroz, frijoles…) queda en gramos.
export function unitOf(food) {
  const u = food?.u || foodById(food?.id)?.u;
  const one = u && +u[1] > 0 && /^1 ([a-záéíóúñ]+)/i.exec(u[0])?.[1];
  if (!one || one === 'taza') return null;
  return { g: +u[1], one, many: one + 's', short: one === 'cucharada' ? 'cda.' : one };
}

// Valores para una cantidad en gramos
export function macrosFor(food, grams) {
  const r = (+grams || 0) / 100;
  const round1 = v => Math.round(v * 10) / 10;
  return {
    protein_g: round1(food.p * r),
    carbs_g: round1(food.c * r),
    fat_g: round1(food.f * r),
    kcal: Math.round(food.kcal * r)
  };
}
