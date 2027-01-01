// =========================================================
// js/features/food/foods.js
// Lista de alimentos con valores por 100 g: comunes, de Costa Rica y
// productos de marca. La app nativa lleva la misma (FoodsData.swift): después
// de cambiar algo acá, correr
//   node ios-native/Tests/GymTrackCoreTests/Datos/comida.mjs
//
// De dónde sale cada uno (src; sin src es USDA SR Legacy):
//   CR     Tabla de Composición de Alimentos de Costa Rica (INCIENSA)
//   INCAP  Tabla de Composición de Alimentos de Centroamérica (INCAP/OPS)
//   OFF    Open Food Facts (openfoodfacts.org, licencia ODbL): lo que dice la
//          etiqueta, cargado por usuarios
//   ETI    Etiquetas de 2017 publicadas por Quesada y otros en Población y
//          Salud en Mesoamérica 19(2), anexo 1
// Si los números de una etiqueta no cuadran entre sí, el producto no entra.
// Para cualquier otro alimento, la ventana de Comida busca en USDA.
// Cocido = peso ya cocinado. La carne pierde ~25-30% de peso al
// cocinarse, por eso crudo y cocido dan números distintos.
//
// Campos: id (no cambiarlo: queda guardado en lo anotado), n (nombre),
//   k (palabras para buscar, también en inglés), p (proteína g),
//   c (carbohidratos g), f (grasa g), kcal,
//   u (porción típica: [etiqueta, gramos]), note, src: opcionales.
// =========================================================
export const BUILTIN_SOURCE = 'USDA FoodData Central (SR Legacy), redondeado';

const S = {
  CR: 'Tabla de alimentos de Costa Rica (INCIENSA), redondeado',
  INCAP: 'Tabla de alimentos de Centroamérica (INCAP), redondeado',
  OFF: 'Etiqueta del producto, en Open Food Facts',
  ETI: 'Etiqueta del producto en 2017'
};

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

  // ---------- Comida de Costa Rica ----------
  { id: 'pejibaye', n: 'Pejibaye, cocido', k: 'pejibaye pejivalle peach palm', p: 1.7, c: 34, f: 3.4, kcal: 173, note: 'Promedio de 4 variedades, solo la pulpa', src: S.CR },
  { id: 'queso-fresco', n: 'Queso fresco blanco', k: 'queso tierno turrialba blanco fresco cheese', p: 17.5, c: 3.3, f: 20.1, kcal: 264, u: ['1 tajada', 30], src: S.INCAP },
  { id: 'cuajada', n: 'Queso tipo cuajada', k: 'cuajada queso cheese', p: 18.7, c: 5.4, f: 15.4, kcal: 236, src: S.INCAP },
  { id: 'requeson', n: 'Requesón', k: 'requeson queso ricotta', p: 12.3, c: 10, f: 3, kcal: 118, src: S.INCAP },
  { id: 'tortilla-casera', n: 'Tortilla de maíz casera', k: 'tortilla maiz palmeada artesanal corn', p: 4.8, c: 43.8, f: 0.7, kcal: 201, src: S.CR },
  { id: 'masa-maiz', n: 'Masa de maíz, fresca', k: 'masa maiz corn dough', p: 3.4, c: 28.8, f: 0.7, kcal: 135, src: S.CR },
  { id: 'harina-maiz', n: 'Harina de maíz, seca', k: 'harina maiz masarrica maseca corn flour masa', p: 9.7, c: 78.4, f: 3.8, kcal: 387, src: S.CR },
  { id: 'yuca-cocida', n: 'Yuca, cocida', k: 'yuca cassava mandioca', p: 0.5, c: 27.9, f: 0.1, kcal: 115, src: S.CR },
  { id: 'tiquizque', n: 'Tiquizque, cocido', k: 'tiquizque tiquisque', p: 1.3, c: 23.2, f: 0.1, kcal: 99, src: S.CR },
  { id: 'name-cocido', n: 'Ñame, cocido', k: 'name yam', p: 2.3, c: 19.9, f: 0.1, kcal: 90, src: S.CR },
  { id: 'malanga', n: 'Malanga, cocida', k: 'malanga taro nampi', p: 1.5, c: 25.6, f: 0.1, kcal: 111, src: S.CR },
  { id: 'guineo-cuadrado', n: 'Guineo cuadrado verde, crudo', k: 'guineo cuadrado verde banano', p: 1.3, c: 37.6, f: 0.2, kcal: 157, src: S.CR },
  { id: 'guineo-negro', n: 'Guineo negro verde, crudo', k: 'guineo negro verde banano', p: 1.5, c: 24, f: 0.1, kcal: 103, src: S.CR },
  { id: 'platano-verde', n: 'Plátano verde, crudo', k: 'platano verde plantain patacon raw', p: 0.9, c: 38.6, f: 0.2, kcal: 160, src: S.CR },
  { id: 'tacaco', n: 'Tacaco, crudo', k: 'tacaco', p: 1.8, c: 15.9, f: 0.2, kcal: 73, src: S.CR },
  { id: 'chicasquil', n: 'Chicasquil, hojas crudas', k: 'chicasquil hojas', p: 6.8, c: 14.1, f: 1.7, kcal: 99, src: S.CR },
  { id: 'arracache', n: 'Arracache, crudo', k: 'arracache arracacha', p: 0.8, c: 26.7, f: 0.4, kcal: 113, src: S.INCAP },
  { id: 'chayote', n: 'Chayote, cocido', k: 'chayote', p: 0.6, c: 5.1, f: 0.5, kcal: 24 },
  { id: 'ayote-sazon', n: 'Ayote sazón, cocido', k: 'ayote calabaza zapallo pumpkin maduro', p: 0.7, c: 4.9, f: 0.1, kcal: 20 },
  { id: 'ayote-tierno', n: 'Ayote tierno, crudo', k: 'ayote tierno calabacin squash', p: 1.2, c: 3.4, f: 0.2, kcal: 16 },
  { id: 'palmito', n: 'Palmito, en lata', k: 'palmito hearts of palm', p: 2.5, c: 4.6, f: 0.6, kcal: 28 },
  { id: 'elote', n: 'Elote amarillo, cocido', k: 'elote maiz dulce corn mazorca', p: 3.4, c: 21, f: 1.5, kcal: 96 },
  { id: 'cas', n: 'Cas', k: 'cas guayaba acida', p: 1.2, c: 15.4, f: 0.8, kcal: 74, src: S.CR },
  { id: 'mamon-chino', n: 'Mamón chino', k: 'mamon chino rambutan', p: 0.8, c: 17.4, f: 0.3, kcal: 76, src: S.CR },
  { id: 'yuplon', n: 'Yuplón', k: 'yuplon yumplon', p: 0.5, c: 14.6, f: 0.2, kcal: 62, src: S.CR },
  { id: 'mora', n: 'Mora', k: 'mora moras blackberry', p: 1.3, c: 13.7, f: 1.6, kcal: 74, src: S.CR },
  { id: 'chicharron-cerdo', n: 'Chicharrón de cerdo, frito', k: 'chicharron chicharrones cerdo chancho pork', p: 20.8, c: 16.8, f: 56.1, kcal: 660, note: 'Cambia mucho según la grasa', src: S.INCAP },
  { id: 'mondongo', n: 'Mondongo, crudo', k: 'mondongo panza tripe res', p: 14, c: 1.4, f: 2.7, kcal: 90, src: S.INCAP },
  { id: 'lengua-res', n: 'Lengua de res, cocida', k: 'lengua res beef tongue', p: 19.3, c: 0, f: 22.3, kcal: 284, src: S.INCAP },

  // ---------- Carnes ----------
  { id: 'pollo-asado-piel', n: 'Pollo asado, con piel', k: 'pollo entero asado horneado rostizado piel chicken roasted', p: 27.3, c: 0, f: 13.6, kcal: 239, src: S.INCAP },
  { id: 'pollo-frito-piel', n: 'Pollo frito, con piel', k: 'pollo frito piel chicken fried', p: 28.6, c: 3.2, f: 14.9, kcal: 269, src: S.INCAP },
  { id: 'pollo-pechuga-frita', n: 'Pechuga de pollo sin piel, frita', k: 'pollo pechuga chicken breast fried', p: 33.4, c: 0.5, f: 4.7, kcal: 187, u: ['1 pechuga', 170], src: S.INCAP },
  { id: 'pollo-pierna-cocida', n: 'Pierna de pollo sin piel, cocida', k: 'pollo pierna muslo drumstick chicken leg', p: 26.3, c: 0, f: 8.1, kcal: 185, src: S.INCAP },
  { id: 'pollo-alas-asadas', n: 'Alas de pollo con piel, asadas', k: 'pollo alas alitas wings chicken', p: 23.8, c: 0, f: 16.9, kcal: 254 },
  { id: 'pollo-alas-fritas', n: 'Alas de pollo con piel, fritas', k: 'pollo alas alitas wings chicken fried', p: 26.1, c: 2.4, f: 22.2, kcal: 321, src: S.INCAP },
  { id: 'pollo-higado', n: 'Hígado de pollo, cocido', k: 'higado pollo higaditos liver', p: 24.5, c: 0.9, f: 6.5, kcal: 167 },
  { id: 'pollo-molleja', n: 'Molleja de pollo, cocida', k: 'molleja mollejas pollo gizzard', p: 30.4, c: 0, f: 2.7, kcal: 146, src: S.INCAP },
  { id: 'pavo-pechuga', n: 'Pechuga de pavo, asada', k: 'pavo pechuga turkey breast', p: 30.1, c: 0, f: 2.1, kcal: 147 },
  { id: 'res-higado', n: 'Hígado de res, frito', k: 'higado res beef liver', p: 26.5, c: 5.2, f: 4.7, kcal: 175 },
  { id: 'cerdo-posta', n: 'Posta de cerdo magra, cocida', k: 'cerdo chancho posta magra pork', p: 28.6, c: 0, f: 9.6, kcal: 209, src: S.INCAP },
  { id: 'cerdo-costilla', n: 'Costilla de cerdo, asada', k: 'cerdo chancho costilla costillas ribs pork', p: 24.3, c: 0, f: 29.6, kcal: 370, src: S.INCAP },
  { id: 'cerdo-molida', n: 'Carne molida de cerdo, cocida', k: 'carne molida cerdo chancho ground pork', p: 25.7, c: 0, f: 20.8, kcal: 297 },
  { id: 'tocineta', n: 'Tocineta, frita', k: 'tocineta tocino bacon', p: 33.9, c: 1.7, f: 35.1, kcal: 468 },
  { id: 'jamon-cerdo', n: 'Jamón de cerdo', k: 'jamon cerdo ham', p: 16.6, c: 3.6, f: 8.8, kcal: 164 },
  { id: 'jamon-pavo', n: 'Jamón de pavo', k: 'jamon pavo turkey ham', p: 18.7, c: 0.5, f: 7.2, kcal: 147, src: S.INCAP },
  { id: 'jamon-pavo-light', n: 'Jamón de pavo bajo en grasa', k: 'jamon pavo light turkey ham', p: 20.9, c: 1.3, f: 0.7, kcal: 95, src: S.INCAP },
  { id: 'mortadela', n: 'Mortadela', k: 'mortadela mortadella', p: 16.4, c: 3.1, f: 25.4, kcal: 311 },
  { id: 'salchicha', n: 'Salchicha de res y cerdo', k: 'salchicha salchichas hot dog sausage', p: 11.5, c: 1.7, f: 27.6, kcal: 305, src: S.INCAP },
  { id: 'salchicha-pollo', n: 'Salchicha de pollo', k: 'salchicha salchichas pollo hot dog sausage chicken', p: 12.9, c: 6.8, f: 19.5, kcal: 257, src: S.INCAP },
  { id: 'salchichon', n: 'Salchichón', k: 'salchichon embutido', p: 15.2, c: 5.5, f: 24.6, kcal: 308, src: S.INCAP },
  { id: 'chorizo', n: 'Chorizo de cerdo, crudo', k: 'chorizo cerdo sausage raw', p: 13.6, c: 3.8, f: 25.1, kcal: 296 },
  { id: 'salami', n: 'Salami', k: 'salami salame', p: 21.1, c: 0.7, f: 31.6, kcal: 378 },

  // ---------- Pescado y mariscos ----------
  { id: 'corvina', n: 'Corvina, cocida', k: 'corvina pescado fish sea bass filete', p: 23.6, c: 0, f: 2.6, kcal: 124 },
  { id: 'pargo', n: 'Pargo, cocido', k: 'pargo pescado fish snapper filete', p: 26.3, c: 0, f: 1.7, kcal: 128 },
  { id: 'trucha', n: 'Trucha, cocida', k: 'trucha pescado fish trout', p: 23.8, c: 0, f: 7.4, kcal: 168 },
  { id: 'atun-fresco', n: 'Atún fresco, cocido', k: 'atun fresco pescado tuna', p: 29.2, c: 0, f: 0.6, kcal: 130 },
  { id: 'sardina-aceite', n: 'Sardinas en aceite, escurridas', k: 'sardina sardinas lata aceite sardines', p: 24.6, c: 0, f: 11.5, kcal: 208, src: S.INCAP },
  { id: 'sardina-tomate', n: 'Sardinas en tomate', k: 'sardina sardinas lata tomate sardines', p: 20.9, c: 0.7, f: 10.5, kcal: 186, src: S.INCAP },
  { id: 'calamar', n: 'Calamares, fritos', k: 'calamar calamares squid mariscos', p: 17.9, c: 7.8, f: 7.5, kcal: 175 },
  { id: 'pulpo', n: 'Pulpo, cocido', k: 'pulpo octopus mariscos', p: 29.8, c: 4.4, f: 2.1, kcal: 164 },
  { id: 'mejillones', n: 'Mejillones, cocidos', k: 'mejillon mejillones mussels mariscos', p: 23.8, c: 7.4, f: 4.5, kcal: 172 },

  // ---------- Huevos y lácteos ----------
  { id: 'huevo-codorniz', n: 'Huevo de codorniz, crudo', k: 'huevo codorniz quail egg', p: 13.1, c: 0.4, f: 11.1, kcal: 158, src: S.INCAP },
  { id: 'yema', n: 'Yema de huevo', k: 'yema huevo egg yolk', p: 15.9, c: 3.6, f: 26.5, kcal: 322, src: S.INCAP },
  { id: 'leche-semi', n: 'Leche semidescremada (2% grasa)', k: 'leche milk semidescremada 2%', p: 3.3, c: 4.8, f: 2, kcal: 50, u: ['1 vaso (250 ml)', 250] },
  { id: 'leche-chocolate', n: 'Leche con chocolate', k: 'leche chocolate cocoa chocoleche chocolate milk', p: 3.5, c: 10.6, f: 2.3, kcal: 77, u: ['1 vaso (250 ml)', 250], src: S.INCAP },
  { id: 'leche-soya', n: 'Leche de soya', k: 'leche soya soja soy milk', p: 4.5, c: 4.9, f: 1.9, kcal: 52, u: ['1 vaso (250 ml)', 250], src: S.INCAP },
  { id: 'leche-polvo', n: 'Leche entera en polvo', k: 'leche polvo powdered milk', p: 26.3, c: 38.4, f: 26.7, kcal: 496, src: S.INCAP },
  { id: 'leche-condensada', n: 'Leche condensada', k: 'leche condensada condensed milk', p: 7.9, c: 54.4, f: 8.7, kcal: 321, src: S.INCAP },
  { id: 'leche-evaporada', n: 'Leche evaporada', k: 'leche evaporada evaporated milk', p: 6.8, c: 10, f: 7.6, kcal: 134, src: S.INCAP },
  { id: 'yogur-natural', n: 'Yogur natural entero', k: 'yogur yogurt natural', p: 3.5, c: 4.7, f: 3.3, kcal: 61 },
  { id: 'yogur-griego-entero', n: 'Yogur griego natural entero', k: 'yogur yogurt griego greek', p: 9, c: 4, f: 5, kcal: 97 },
  { id: 'yogur-frutas', n: 'Yogur de frutas, bajo en grasa', k: 'yogur yogurt frutas fresa fruit', p: 4, c: 18.6, f: 1.2, kcal: 99, src: S.INCAP },
  { id: 'queso-amarillo', n: 'Queso amarillo en rodajas', k: 'queso amarillo americano american cheese', p: 22.2, c: 1.6, f: 31.3, kcal: 375, src: S.INCAP },
  { id: 'queso-cheddar', n: 'Queso cheddar', k: 'queso cheddar cheese', p: 22.9, c: 3.4, f: 33.3, kcal: 403 },
  { id: 'queso-gouda', n: 'Queso gouda', k: 'queso gouda cheese', p: 24.9, c: 2.2, f: 27.4, kcal: 356 },
  { id: 'queso-crema', n: 'Queso crema', k: 'queso crema cream cheese philadelphia', p: 6.2, c: 5.5, f: 34.4, kcal: 350 },
  { id: 'queso-cottage', n: 'Queso cottage (2% grasa)', k: 'queso cottage cheese', p: 10.4, c: 4.8, f: 2.3, kcal: 81 },
  { id: 'queso-parmesano', n: 'Queso parmesano, rallado', k: 'queso parmesano parmesan cheese', p: 28.4, c: 13.9, f: 27.8, kcal: 420 },
  { id: 'crema-dulce', n: 'Crema dulce, espesa', k: 'crema dulce cream', p: 2.1, c: 2.8, f: 37, kcal: 345, src: S.INCAP },

  // ---------- Granos, panes y papas ----------
  { id: 'arroz-precocido', n: 'Arroz precocido, cocido', k: 'arroz precocido rice parboiled', p: 3.4, c: 38.7, f: 0.3, kcal: 171, src: S.CR },
  { id: 'quinoa', n: 'Quinoa, cocida', k: 'quinoa quinua', p: 4.4, c: 21.3, f: 1.9, kcal: 120 },
  { id: 'avena-cocida', n: 'Avena cocida en agua', k: 'avena oatmeal cocida mosh', p: 2.5, c: 12, f: 1.5, kcal: 71 },
  { id: 'granola', n: 'Granola casera', k: 'granola cereal', p: 13.7, c: 53.9, f: 24.3, kcal: 489 },
  { id: 'frijoles-rojos', n: 'Frijoles rojos, cocidos', k: 'frijoles rojos kidney red beans', p: 8.7, c: 22.8, f: 0.5, kcal: 127 },
  { id: 'frijoles-pintos', n: 'Frijoles pintos, cocidos', k: 'frijoles pintos pinto beans', p: 9, c: 26.2, f: 0.7, kcal: 143 },
  { id: 'frijoles-blancos', n: 'Frijoles blancos, cocidos', k: 'frijoles blancos white beans', p: 9.7, c: 25.1, f: 0.4, kcal: 139 },
  { id: 'frijoles-molidos', n: 'Frijoles molidos, en lata', k: 'frijoles molidos refritos refried beans', p: 5, c: 13.6, f: 2, kcal: 90 },
  { id: 'arvejas-secas', n: 'Arvejas partidas, cocidas', k: 'arvejas guisantes split peas', p: 8.3, c: 21.1, f: 0.4, kcal: 118 },
  { id: 'petit-pois', n: 'Petit pois, cocidos', k: 'petit pois petipoas arvejas verdes green peas', p: 5.4, c: 15.6, f: 0.2, kcal: 84 },
  { id: 'soya-cocida', n: 'Soya en grano, cocida', k: 'soya soja soybeans', p: 18.2, c: 8.4, f: 9, kcal: 172 },
  { id: 'tofu', n: 'Tofu firme', k: 'tofu soya', p: 9, c: 2.9, f: 4.2, kcal: 78 },
  { id: 'hummus', n: 'Hummus', k: 'hummus garbanzo', p: 7.8, c: 15, f: 17.8, kcal: 237 },
  { id: 'pan-frances', n: 'Pan francés de panadería', k: 'pan frances baguette bread bollo', p: 11.6, c: 67.6, f: 2.1, kcal: 336, src: S.CR },
  { id: 'pan-dulce', n: 'Pan dulce', k: 'pan dulce bread sweet', p: 10.8, c: 52.8, f: 7.5, kcal: 322, src: S.CR },
  { id: 'pan-hamburguesa', n: 'Pan de hamburguesa o de hot dog', k: 'pan hamburguesa perro hot dog bun bread', p: 9.8, c: 50.1, f: 3.9, kcal: 279 },
  { id: 'pan-pita', n: 'Pan pita', k: 'pan pita bread', p: 9.1, c: 55.7, f: 1.2, kcal: 275 },
  { id: 'bagel', n: 'Bagel', k: 'bagel pan', p: 10.6, c: 52.4, f: 1.3, kcal: 264 },
  { id: 'croissant', n: 'Croissant', k: 'croissant cachito pan', p: 8.2, c: 45.8, f: 21, kcal: 406 },
  { id: 'harina-trigo', n: 'Harina de trigo', k: 'harina trigo flour', p: 10.3, c: 76.3, f: 1, kcal: 364 },
  { id: 'pancakes', n: 'Pancakes', k: 'pancake panqueque panqueques', p: 5.2, c: 37.8, f: 6.8, kcal: 233 },
  { id: 'papa-horno', n: 'Papa al horno, con cáscara', k: 'papa patata potato asada horno baked', p: 2.5, c: 21.2, f: 0.1, kcal: 93 },
  { id: 'papa-pure', n: 'Puré de papa', k: 'papa pure mashed potato', p: 2, c: 16.9, f: 4.2, kcal: 113 },
  { id: 'papas-fritas', n: 'Papas fritas, de restaurante', k: 'papa papas fritas french fries', p: 3.4, c: 41.4, f: 14.7, kcal: 312 },

  // ---------- Frutas ----------
  { id: 'naranja', n: 'Naranja', k: 'naranja orange', p: 0.9, c: 11.8, f: 0.1, kcal: 47 },
  { id: 'mandarina', n: 'Mandarina', k: 'mandarina tangerine', p: 0.8, c: 13.3, f: 0.3, kcal: 53 },
  { id: 'limon', n: 'Limón', k: 'limon lime', p: 0.7, c: 10.5, f: 0.2, kcal: 30 },
  { id: 'toronja', n: 'Toronja', k: 'toronja grapefruit', p: 0.6, c: 8.1, f: 0.1, kcal: 32 },
  { id: 'sandia', n: 'Sandía', k: 'sandia watermelon', p: 0.6, c: 7.6, f: 0.2, kcal: 30 },
  { id: 'melon', n: 'Melón', k: 'melon cantaloupe', p: 0.8, c: 8.2, f: 0.2, kcal: 34 },
  { id: 'fresa', n: 'Fresas', k: 'fresa fresas strawberry strawberries', p: 0.7, c: 7.7, f: 0.3, kcal: 32 },
  { id: 'uva', n: 'Uvas', k: 'uva uvas grapes', p: 0.7, c: 18.1, f: 0.2, kcal: 69 },
  { id: 'pera', n: 'Pera', k: 'pera pear', p: 0.4, c: 15.2, f: 0.1, kcal: 57 },
  { id: 'melocoton', n: 'Melocotón', k: 'melocoton durazno peach', p: 0.9, c: 9.5, f: 0.3, kcal: 39 },
  { id: 'ciruela', n: 'Ciruela', k: 'ciruela plum', p: 0.7, c: 11.4, f: 0.3, kcal: 46 },
  { id: 'kiwi', n: 'Kiwi', k: 'kiwi', p: 1.1, c: 14.7, f: 0.5, kcal: 61 },
  { id: 'guayaba', n: 'Guayaba', k: 'guayaba guava', p: 2.6, c: 14.3, f: 1, kcal: 68 },
  { id: 'maracuya', n: 'Maracuyá', k: 'maracuya passion fruit', p: 2.2, c: 23.4, f: 0.7, kcal: 97 },
  { id: 'guanabana', n: 'Guanábana', k: 'guanabana soursop', p: 1, c: 16.8, f: 0.3, kcal: 66 },
  { id: 'carambola', n: 'Carambola', k: 'carambola star fruit', p: 1, c: 6.7, f: 0.3, kcal: 31 },
  { id: 'nispero', n: 'Níspero (chico zapote)', k: 'nispero chico zapote sapodilla', p: 0.4, c: 20, f: 1.1, kcal: 83 },
  { id: 'cereza', n: 'Cerezas', k: 'cereza cerezas cherry cherries', p: 1.1, c: 16, f: 0.2, kcal: 63 },
  { id: 'arandano', n: 'Arándanos', k: 'arandano arandanos blueberry blueberries', p: 0.7, c: 14.5, f: 0.3, kcal: 57 },
  { id: 'frambuesa', n: 'Frambuesas', k: 'frambuesa frambuesas raspberry', p: 1.2, c: 11.9, f: 0.7, kcal: 52 },
  { id: 'coco', n: 'Coco, pulpa', k: 'coco coconut', p: 3.3, c: 15.2, f: 33.5, kcal: 354 },
  { id: 'agua-pipa', n: 'Agua de pipa', k: 'agua pipa coco coconut water', p: 0.7, c: 3.7, f: 0.2, kcal: 19, u: ['1 vaso (250 ml)', 250] },
  { id: 'pasas', n: 'Pasas', k: 'pasas uva pasa raisins', p: 3.3, c: 79.3, f: 0.3, kcal: 299 },
  { id: 'datiles', n: 'Dátiles', k: 'datil datiles dates', p: 2.5, c: 75, f: 0.4, kcal: 282 },
  { id: 'ciruela-pasa', n: 'Ciruelas pasas', k: 'ciruela pasa prunes', p: 2.2, c: 63.9, f: 0.4, kcal: 240 },
  { id: 'jugo-naranja', n: 'Jugo de naranja natural', k: 'jugo naranja orange juice', p: 0.7, c: 10.4, f: 0.2, kcal: 45, u: ['1 vaso (250 ml)', 250] },
  { id: 'jugo-pina', n: 'Jugo de piña, sin azúcar', k: 'jugo pina pineapple juice', p: 0.4, c: 12.9, f: 0.1, kcal: 53, u: ['1 vaso (250 ml)', 250] },
  { id: 'jugo-limon', n: 'Jugo de limón', k: 'jugo limon lime juice', p: 0.4, c: 8.4, f: 0.1, kcal: 25 },

  // ---------- Verduras ----------
  { id: 'lechuga', n: 'Lechuga', k: 'lechuga lettuce ensalada', p: 0.9, c: 3, f: 0.1, kcal: 14 },
  { id: 'repollo', n: 'Repollo, crudo', k: 'repollo cabbage ensalada', p: 1.3, c: 5.8, f: 0.1, kcal: 25 },
  { id: 'zanahoria', n: 'Zanahoria, cruda', k: 'zanahoria carrot', p: 0.9, c: 9.6, f: 0.2, kcal: 41 },
  { id: 'vainica', n: 'Vainica, cocida', k: 'vainica vainicas green beans', p: 1.9, c: 7.9, f: 0.3, kcal: 35 },
  { id: 'coliflor', n: 'Coliflor, cruda', k: 'coliflor cauliflower', p: 1.9, c: 5, f: 0.3, kcal: 25 },
  { id: 'cebolla', n: 'Cebolla', k: 'cebolla onion', p: 1.1, c: 9.3, f: 0.1, kcal: 40 },
  { id: 'chile-dulce', n: 'Chile dulce verde', k: 'chile dulce pimiento bell pepper', p: 0.9, c: 4.6, f: 0.2, kcal: 20 },
  { id: 'espinaca', n: 'Espinaca, cruda', k: 'espinaca spinach', p: 2.9, c: 3.6, f: 0.4, kcal: 23 },
  { id: 'espinaca-cocida', n: 'Espinaca, cocida', k: 'espinaca spinach', p: 3, c: 3.8, f: 0.3, kcal: 23 },
  { id: 'acelga', n: 'Acelga, cocida', k: 'acelga chard', p: 1.9, c: 4.1, f: 0.1, kcal: 20, src: S.INCAP },
  { id: 'zucchini', n: 'Zucchini, cocido', k: 'zucchini calabacin', p: 1.1, c: 2.7, f: 0.4, kcal: 15 },
  { id: 'berenjena', n: 'Berenjena, cocida', k: 'berenjena eggplant', p: 0.8, c: 8.7, f: 0.2, kcal: 35 },
  { id: 'remolacha', n: 'Remolacha, cocida', k: 'remolacha beets', p: 1.7, c: 10, f: 0.2, kcal: 44 },
  { id: 'apio', n: 'Apio', k: 'apio celery', p: 0.7, c: 3, f: 0.2, kcal: 14 },
  { id: 'hongos', n: 'Hongos, crudos', k: 'hongo hongos champinones mushrooms', p: 3.1, c: 3.3, f: 0.3, kcal: 22 },

  // ---------- Semillas y grasas ----------
  { id: 'maranon', n: 'Semillas de marañón', k: 'maranon cashew semilla', p: 18.2, c: 30.2, f: 43.8, kcal: 553 },
  { id: 'nueces', n: 'Nueces', k: 'nuez nueces walnut walnuts', p: 15.2, c: 13.7, f: 65.2, kcal: 654 },
  { id: 'pistachos', n: 'Pistachos', k: 'pistacho pistachos pistachio', p: 20.2, c: 27.2, f: 45.3, kcal: 560 },
  { id: 'macadamia', n: 'Macadamia', k: 'macadamia nuez', p: 7.8, c: 13.4, f: 76.1, kcal: 718 },
  { id: 'semilla-girasol', n: 'Semillas de girasol', k: 'semilla girasol sunflower seeds', p: 20.8, c: 20, f: 51.5, kcal: 584 },
  { id: 'semilla-ayote', n: 'Semillas de ayote', k: 'semilla ayote pepitas pumpkin seeds', p: 24.5, c: 17.8, f: 45.9, kcal: 541, src: S.INCAP },
  { id: 'ajonjoli', n: 'Ajonjolí', k: 'ajonjoli sesamo sesame semilla', p: 17.7, c: 23.5, f: 49.7, kcal: 573, src: S.INCAP },
  { id: 'chia', n: 'Chía', k: 'chia semilla seeds', p: 16.5, c: 42.1, f: 30.7, kcal: 486 },
  { id: 'linaza', n: 'Linaza', k: 'linaza flaxseed semilla', p: 18.3, c: 28.9, f: 42.2, kcal: 534 },
  { id: 'mantequilla-almendra', n: 'Mantequilla de almendra', k: 'mantequilla almendra almond butter', p: 21, c: 18.8, f: 55.5, kcal: 614, u: ['1 cucharada', 16] },
  { id: 'mayonesa', n: 'Mayonesa', k: 'mayonesa mayonnaise', p: 1, c: 0.6, f: 74.8, kcal: 680, u: ['1 cucharada', 14] },

  // ---------- Snacks y galletas ----------
  { id: 'chicharron-bolsa', n: 'Chicharrones de bolsa', k: 'chicharron chicharrones snack pork rinds', p: 54.6, c: 9, f: 25, kcal: 479, src: S.CR },
  { id: 'papas-tostadas', n: 'Papas tostadas de bolsa', k: 'papa papas tostadas chips snack', p: 8.2, c: 53.4, f: 32.3, kcal: 537, src: S.CR },
  { id: 'yuca-tostada', n: 'Yuquitas tostadas de bolsa', k: 'yuca yuquitas tostadas chips snack', p: 3.7, c: 63.2, f: 27, kcal: 511, src: S.CR },
  { id: 'tortilla-chips', n: 'Tortillas tostadas (nachos)', k: 'tortilla tostadas nachos chips snack', p: 7.1, c: 67.8, f: 20.7, kcal: 472 },
  { id: 'palomitas', n: 'Palomitas sin aceite', k: 'palomitas popcorn snack', p: 12.9, c: 77.8, f: 4.5, kcal: 387 },
  { id: 'palomitas-micro', n: 'Palomitas de microondas', k: 'palomitas popcorn microondas snack', p: 7.3, c: 45.1, f: 43.6, kcal: 583 },
  { id: 'mani-salado', n: 'Maní tostado con sal', k: 'mani tostado salado peanuts snack', p: 27.5, c: 16.2, f: 51.7, kcal: 640, src: S.CR },
  { id: 'galleta-dulce', n: 'Galleta dulce sencilla', k: 'galleta galletas dulce cookie', p: 6.5, c: 78.4, f: 11.8, kcal: 446, src: S.CR },
  { id: 'galleta-soda', n: 'Galleta de soda', k: 'galleta galletas soda cracker salada', p: 9.7, c: 83.8, f: 1.2, kcal: 385, src: S.CR },

  // ---------- Productos de marca ----------
  { id: 'naranitas', n: 'Naranitas, cereal (Jack\'s)', k: 'naranitas naranjitas jacks cereal naranja', p: 4, c: 88, f: 2, kcal: 400, u: ['1 porción', 25], note: 'Bolsa de 300 g', src: S.OFF },
  { id: 'fusion-mix-jacks', n: 'Fusión Mix Naranitas y Roditas (Jack\'s)', k: 'fusion mix naranitas naranjitas roditas jacks cereal', p: 8, c: 84, f: 4, kcal: 400, u: ['1 porción', 25], src: S.OFF },
  { id: 'trijuelas-miel', n: 'Trijuelas Miel, cereal (Jack\'s)', k: 'trijuelas miel jacks cereal', p: 5, c: 62.5, f: 2.5, kcal: 290, u: ['1 porción', 40], src: S.OFF },
  { id: 'meneitos', n: 'Meneitos clásicos (Jack\'s)', k: 'meneitos jacks snack queso', p: 5, c: 55, f: 35, kcal: 550, u: ['1 porción', 20], note: 'Bolsa de 115 g', src: S.OFF },
  { id: 'picaritas', n: 'Picaritas Barbacoa (Jack\'s)', k: 'picaritas barbacoa jacks snack', p: 4, c: 56, f: 36, kcal: 560, u: ['1 bolsa', 75], src: S.OFF },
  { id: 'poropoz', n: 'Poropoz (Jack\'s)', k: 'poropoz jacks snack', p: 3.3, c: 93.3, f: 0, kcal: 400, u: ['1 bolsa', 70], src: S.OFF },
  { id: 'pop-grains', n: 'Pop Grains queso cheddar (Jack\'s)', k: 'pop grains jacks queso cheddar snack', p: 4, c: 64, f: 28, kcal: 520, u: ['1 porción', 25], note: 'Bolsa de 175 g', src: S.OFF },
  { id: 'tronaditas', n: 'Tronaditas (Tosty)', k: 'tronaditas tosty snack tortilla', p: 8, c: 52, f: 32, kcal: 560, u: ['1 porción', 25], src: S.OFF },
  { id: 'chirulitos', n: 'Chirulitos (Tosty)', k: 'chirulitos tosty snack queso', p: 4, c: 60, f: 30, kcal: 520, u: ['1 porción', 25], src: S.OFF },
  { id: 'papiolas', n: 'Papiolas queso (Tosty)', k: 'papiolas tosty snack queso palomitas', p: 6.7, c: 46.7, f: 40, kcal: 533, u: ['1 paquete', 30], src: S.OFF },
  { id: 'quesitos', n: 'Quesitos (Tosty)', k: 'quesitos tosty snack queso', p: 12, c: 52, f: 28, kcal: 520, src: S.ETI },
  { id: 'bolitas-queso', n: 'Bolitas de queso (Tosty)', k: 'bolitas queso tosty snack', p: 4, c: 52, f: 28, kcal: 520, src: S.ETI },
  { id: 'papas-kitty', n: 'Papas tostadas (Kitty)', k: 'papas tostadas kitty chips snack', p: 6.7, c: 56.7, f: 33.3, kcal: 533, u: ['1 paquete', 30], src: S.OFF },
  { id: 'chicharricos', n: 'Chicharricos con limón (Rumba)', k: 'chicharricos rumba chicharron limon snack', p: 56, c: 0, f: 36, kcal: 560, src: S.ETI },
  { id: 'bizcocho-palmareno', n: 'Bizcocho (Palmareño)', k: 'bizcocho bizcochos palmareno queso', p: 24, c: 46.7, f: 26.7, kcal: 500, src: S.ETI },
  { id: 'chiky', n: 'Chiky, galletas (Pozuelo)', k: 'chiky chicky pozuelo galleta galletas chocolate', p: 5, c: 67.5, f: 22.5, kcal: 500, u: ['1 galleta', 6.7], src: S.OFF },
  { id: 'chiky-secreto', n: 'Chiky Mundo Secreto (Pozuelo)', k: 'chiky chicky pozuelo mundo secreto galleta galletas chocolate', p: 5, c: 70, f: 22.5, kcal: 500, u: ['1 galleta', 6.7], src: S.OFF },
  { id: 'yipy', n: 'Yipy, galleta (Pozuelo)', k: 'yipy pozuelo galleta galletas chocolate', p: 3.6, c: 63.8, f: 28.4, kcal: 514, src: S.ETI },
  { id: 'recreo', n: 'Recreo, galletas (Pozuelo)', k: 'recreo pozuelo galleta galletas', p: 4.2, c: 70.8, f: 20.8, kcal: 483, src: S.ETI },
  { id: 'cremas-pozuelo', n: 'Cremas mixtas, galletas (Pozuelo)', k: 'cremas cremita pozuelo galleta galletas', p: 6.3, c: 69.8, f: 22.2, kcal: 476, u: ['1 porción', 31.5], src: S.OFF },
  { id: 'maria-pozuelo', n: 'María, galletas (Pozuelo)', k: 'maria pozuelo galleta galletas', p: 4.8, c: 76.2, f: 11.9, kcal: 429, u: ['1 galleta', 4.2], src: S.OFF },
  { id: 'soda-pozuelo', n: 'Soda, galletas (Pozuelo)', k: 'soda pozuelo galleta galletas salada cracker', p: 9.1, c: 72.7, f: 9.1, kcal: 409, u: ['1 galleta', 5.5], src: S.OFF },
  { id: 'mantequilla-pozuelo', n: 'Mantequilla, galletas (Pozuelo)', k: 'mantequilla pozuelo galleta galletas', p: 7.7, c: 65.4, f: 21.2, kcal: 481, src: S.ETI },
  { id: 'club-extra', n: 'Club Extra (Pozuelo)', k: 'club extra social pozuelo galleta galletas salada', p: 8, c: 64, f: 18, kcal: 460, u: ['1 paquete', 25], src: S.OFF },
  { id: 'bokitas', n: 'Bokitas (Pozuelo)', k: 'bokitas boquitas pozuelo galleta galletas salada', p: 5.5, c: 63.5, f: 22.1, kcal: 483, src: S.OFF },
  { id: 'oreo', n: 'Oreo', k: 'oreo nabisco galleta galletas chocolate', p: 5.6, c: 72.2, f: 19.4, kcal: 472, src: S.ETI },
  { id: 'tapita', n: 'Tapita wafer (Gallito)', k: 'tapita tapitas gallito wafer chocolate galleta', p: 6.7, c: 60, f: 30, kcal: 533, u: ['1 porción', 30], src: S.OFF },
  { id: 'guayabita', n: 'Barra Guayabita (Gallito)', k: 'guayabita guayabitas gallito chocolate guayaba', p: 2.6, c: 68.6, f: 20, kcal: 466, u: ['1 barra', 35], src: S.OFF },
  { id: 'sorbeto-gallito', n: 'Sorbeto de vainilla (Gallito)', k: 'sorbeto sorbetos gallito vainilla galleta wafer', p: 4.3, c: 68.1, f: 25.5, kcal: 519, u: ['1 porción', 23.5], src: S.OFF },
  { id: 'rush-chips', n: 'Rush Chips, galletas (Gallito)', k: 'rush chips gallito galleta galletas chocolate', p: 4.7, c: 69.8, f: 23.3, kcal: 507, u: ['1 porción', 43], src: S.OFF },
  { id: 'choys', n: 'Choys, chocolate (Gallito)', k: 'choys gallito chocolate caramelo arroz', p: 1.8, c: 70.2, f: 17.5, kcal: 439, src: S.ETI },
  { id: 'branfrut', n: 'Barra BranFrut', k: 'branfrut barra cereal', p: 5, c: 64.5, f: 15, kcal: 405, src: S.ETI },
  { id: 'bimbo-cuadrado', n: 'Pan cuadrado (Bimbo)', k: 'pan cuadrado blanco bimbo bread', p: 10.3, c: 51.2, f: 2.4, kcal: 268, src: S.OFF },
  { id: 'bimbo-integral', n: 'Pan 100% integral (Bimbo)', k: 'pan integral bimbo bread whole wheat', p: 11, c: 51.4, f: 3.1, kcal: 276, src: S.OFF },
  { id: 'bimbo-light', n: 'Pan cuadrado light (Bimbo)', k: 'pan cuadrado light bimbo bread', p: 10.5, c: 50, f: 0.9, kcal: 245, u: ['1 rebanada', 22], src: S.OFF },
  { id: 'rapiditas', n: 'Rapiditas pequeñas, tortilla (Bimbo)', k: 'rapiditas tortilla harina bimbo wrap', p: 9.2, c: 43.1, f: 10, kcal: 300, u: ['1 tortilla', 26], src: S.OFF },
  { id: 'tortiricas', n: 'TortiRicas, tortilla de maíz', k: 'tortiricas tortilla maiz', p: 4, c: 40, f: 2, kcal: 180, src: S.OFF },
  { id: 'corn-flakes', n: 'Corn Flakes (Nestlé)', k: 'corn flakes cereal nestle maiz', p: 6, c: 80, f: 2, kcal: 366, src: S.OFF },
  { id: 'dp-griego', n: 'Yogurt griego (Dos Pinos)', k: 'yogur yogurt griego dos pinos greek', p: 8, c: 5.3, f: 2, kcal: 73, u: ['1 envase', 150], src: S.OFF },
  { id: 'dp-griego-original', n: 'Yogurt griego original (Dos Pinos)', k: 'yogur yogurt griego original dos pinos greek', p: 8, c: 4.7, f: 2.7, kcal: 80, u: ['1 envase', 150], src: S.OFF },
  { id: 'dp-deligurt', n: 'Yogurt Deligurt (Dos Pinos)', k: 'deligurt yogur yogurt dos pinos', p: 3.5, c: 5.5, f: 0.3, kcal: 38, u: ['1 envase', 200], src: S.OFF },
  { id: 'dp-proteina', n: 'Leche + Proteína Plus (Dos Pinos)', k: 'leche proteina plus dos pinos milk protein deslactosada', p: 4.8, c: 4.4, f: 0.3, kcal: 39, u: ['1 vaso (250 ml)', 250], src: S.OFF },
  { id: 'dp-delactomy', n: 'Leche Delactomy descremada (Dos Pinos)', k: 'delactomy deslactosada leche descremada dos pinos milk', p: 3.2, c: 4.8, f: 0.2, kcal: 36, u: ['1 vaso (250 ml)', 250], src: S.OFF },
  { id: 'dp-semi', n: 'Leche semidescremada (Dos Pinos)', k: 'leche semidescremada dos pinos milk 2%', p: 3.2, c: 4.8, f: 2, kcal: 50, u: ['1 vaso (250 ml)', 250], src: S.OFF },
  { id: 'dp-chocoleche', n: 'Choco Leche (Dos Pinos)', k: 'choco leche chocoleche chocolate dos pinos milk', p: 3, c: 13, f: 2, kcal: 82, u: ['1 porción', 200], src: S.OFF },
  { id: 'dp-polvo', n: 'Leche en polvo (Dos Pinos)', k: 'leche polvo dos pinos pinito', p: 25, c: 37.5, f: 25.9, kcal: 484, src: S.ETI },
  { id: 'dp-natilla', n: 'Natilla (Dos Pinos)', k: 'natilla dos pinos sour cream', p: 3.3, c: 6.7, f: 10, kcal: 143, u: ['1 cucharada', 15], src: S.OFF },
  { id: 'trits', n: 'Trits, helado (Dos Pinos)', k: 'trits helado dos pinos ice cream', p: 3.3, c: 33.3, f: 13.3, kcal: 267, u: ['1 porción', 100], src: S.OFF },
  { id: 'sardimar-vegetales', n: 'Atún light con vegetales (Sardimar)', k: 'atun sardimar vegetales light lata tuna', p: 10.9, c: 5.5, f: 3.6, kcal: 109, u: ['1 porción', 55], src: S.OFF },
  { id: 'salchicha-cinta-azul', n: 'Salchicha de pavo (Cinta Azul)', k: 'salchicha salchichas pavo cinta azul hot dog', p: 12, c: 8, f: 7, kcal: 140, src: S.OFF },
  { id: 'fud-mortadela', n: 'Mortadela (FUD)', k: 'mortadela fud', p: 13, c: 5, f: 3, kcal: 99, src: S.ETI },
  { id: 'ducal-volteados', n: 'Frijoles negros volteados (Ducal)', k: 'frijoles negros molidos volteados ducal refritos', p: 5.4, c: 15.4, f: 6.2, kcal: 131, u: ['1 porción', 130], src: S.OFF },
  { id: 'ducal-molidos', n: 'Frijoles molidos (Ducal)', k: 'frijoles molidos ducal refritos', p: 5, c: 14, f: 8, kcal: 150, src: S.OFF },
  { id: 'lizano', n: 'Salsa Lizano', k: 'salsa lizano inglesa', p: 0, c: 20, f: 0, kcal: 83, u: ['1 cucharada', 15], src: S.OFF },
  { id: 'lizano-mayonesa', n: 'Mayonesa (Lizano)', k: 'mayonesa lizano mayonnaise', p: 6.7, c: 6.7, f: 30, kcal: 300, u: ['1 cucharada', 15], src: S.OFF },
  { id: 'banquete-tomate', n: 'Salsa de tomate (Banquete)', k: 'salsa tomate ketchup banquete', p: 0, c: 22.7, f: 0, kcal: 93, u: ['1 cucharada', 15], src: S.OFF },
  { id: 'tropical-te', n: 'Té frío (Tropical)', k: 'te frio tropical iced tea bebida', p: 0, c: 5, f: 0, kcal: 20, u: ['1 vaso (250 ml)', 250], src: S.OFF },
  { id: 'fanta-kolita', n: 'Fanta Kolita', k: 'fanta kolita gaseosa refresco soda', p: 0, c: 9.1, f: 0, kcal: 38, u: ['1 vaso (250 ml)', 250], src: S.OFF },
  { id: 'tampico', n: 'Jugo de naranja (Tampico)', k: 'tampico jugo naranja bebida', p: 0, c: 8, f: 0, kcal: 32, u: ['1 vaso (250 ml)', 250], src: S.ETI },
];

export function normalizeFood(s) {
  return String(s || '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').trim();
}

function indexed(f) {
  const hay = normalizeFood(f.n + ' ' + (f.k || '')), words = hay.split(/[^a-z0-9%]+/).filter(Boolean);
  return { f, hay, words, name: words[0] || '' };
}
const INDEX = FOODS.map(indexed);

// Palabras que no ayudan a buscar: "leche con chocolate" = "leche chocolate"
const SKIP = new Set(['de', 'del', 'con', 'sin', 'y', 'en', 'al', 'la', 'el']);
// "huevos" también encuentra "huevo", y "panes", "pan"
function forms(w) {
  const out = [w];
  if (w.length > 3 && w.endsWith('s')) out.push(w.slice(0, -1));
  if (w.length > 4 && w.endsWith('es')) out.push(w.slice(0, -2));
  return out;
}

// Busca por todas las palabras (sin tildes), por el comienzo de cada una; si
// así no hay nada, en cualquier parte. Primero lo que se llama como lo escrito
// ("papa" antes que "papaya"), después lo que empieza así, y al final el resto.
// own: productos propios, van primero.
export function searchFoods(query, limit = 20, own = []) {
  const all = normalizeFood(query).split(/\s+/).filter(Boolean);
  const useful = all.filter(w => !SKIP.has(w));
  const words = (useful.length ? useful : all).map(forms);
  if (!words.length) return [];
  const first = words[0];
  const rank = x => first.includes(x.name) ? 0 : first.some(w => x.name.startsWith(w)) ? 1 : 2;
  const list = own.length ? [...own.map(f => ({ ...indexed(f), own: true })), ...INDEX] : INDEX;
  const starts = list.filter(x => words.every(f => f.some(w => x.words.some(t => t.startsWith(w)))));
  const hits = starts.length ? starts : list.filter(x => words.every(f => f.some(w => x.hay.includes(w))));
  return hits.map(x => ({ f: x.f, r: rank(x) - (x.own ? 3 : 0) })).sort((a, b) => a.r - b.r).slice(0, limit).map(x => x.f);
}

export function foodById(id) {
  return FOODS.find(f => f.id === id) || null;
}

const SHORT = { cucharada: 'cda.', rebanada: 'reb.' };
const plural = w => /ón$/.test(w) ? w.slice(0, -2) + 'ones' : /z$/.test(w) ? w.slice(0, -1) + 'ces'
  : /[aeiouáéóc]$/.test(w) ? w + 's' : w + 'es';

// Unidad para anotar por cantidad (2 huevos, 1 bistec) o null si el alimento
// va solo en gramos. Lo que se mide en taza (arroz, frijoles…) queda en gramos.
export function unitOf(food) {
  const u = food?.u || foodById(food?.id)?.u;
  const one = u && +u[1] > 0 && /^1 ([a-záéíóúñ]+)/i.exec(u[0])?.[1];
  if (!one || one === 'taza') return null;
  return { g: +u[1], one, many: plural(one), short: SHORT[one] || one };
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
