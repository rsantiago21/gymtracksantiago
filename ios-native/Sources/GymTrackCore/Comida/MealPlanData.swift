// Platos y preguntas del plan de comida. Lo escribe ios-native/scripts/plan-comida.mjs
// desde js/features/food/plan-data.js: no cambiar a mano.

extension Food {
    static let planMeals: [Int: [Slot]] = [
        2: [.init(name: "Almuerzo", kind: "F", share: 0.5), .init(name: "Cena", kind: "F", share: 0.5)],
        3: [.init(name: "Desayuno", kind: "D", share: 0.28), .init(name: "Almuerzo", kind: "F", share: 0.39), .init(name: "Cena", kind: "F", share: 0.33)],
        4: [.init(name: "Desayuno", kind: "D", share: 0.25), .init(name: "Almuerzo", kind: "F", share: 0.32), .init(name: "Merienda", kind: "M", share: 0.15), .init(name: "Cena", kind: "F", share: 0.28)],
        5: [.init(name: "Desayuno", kind: "D", share: 0.22), .init(name: "Media mañana", kind: "M", share: 0.12), .init(name: "Almuerzo", kind: "F", share: 0.3), .init(name: "Merienda", kind: "M", share: 0.12), .init(name: "Cena", kind: "F", share: 0.24)],
    ]
    public static let avoidGroups: [AvoidGroup] = [
        .init(id: "res", label: "Res", words: ["res", "carne"], except: ""),
        .init(id: "cerdo", label: "Cerdo", words: ["cerdo", "chancho", "jamon", "tocino", "chorizo", "salchicha", "chicharron"], except: ""),
        .init(id: "pollo", label: "Pollo", words: ["pollo", "pavo"], except: ""),
        .init(id: "pescado", label: "Pescado", words: ["pescado", "atun", "salmon", "sardina"], except: ""),
        .init(id: "mariscos", label: "Mariscos", words: ["mariscos", "camaron"], except: ""),
        .init(id: "huevo", label: "Huevo", words: ["huevo", "clara"], except: ""),
        .init(id: "lacteos", label: "Lácteos", words: ["leche", "yogur", "queso", "natilla", "whey"], except: "soya"),
        .init(id: "gluten", label: "Gluten", words: ["pan", "pasta", "avena", "trigo", "harina", "galleta", "cereal", "granola", "bagel", "croissant", "pancakes"], except: ""),
        .init(id: "legumbres", label: "Frijoles y otros granos", words: ["frijoles", "lentejas", "garbanzos", "arvejas", "soya", "tofu", "hummus"], except: ""),
        .init(id: "semillas", label: "Maní y semillas", words: ["mani", "almendras", "almendra", "semillas", "nueces", "maranon", "pistachos", "macadamia"], except: ""),
    ]
    static let allDishes: [Dish] = breakfasts + mains + snacks
    private static let breakfasts: [Dish] = [
        Dish(id: "pinto", name: "Gallo pinto con huevo", kind: "D", easy: true, plant: false, vegan: false, parts: [
            .init(food: "arroz-cocido", base: 120, min: 50, max: 300, unit: false),
            .init(food: "frijoles-negros", base: 100, min: 50, max: 200, unit: false),
            .init(food: "huevo", base: 2, min: 1, max: 5, unit: true),
            .init(food: "queso-fresco", base: 1, min: 0, max: 2, unit: true),
            .init(food: "papaya", base: 150, min: 100, max: 200, unit: false),
        ]),
        Dish(id: "avena-huevo", name: "Avena con banano y huevo", kind: "D", easy: false, plant: false, vegan: false, parts: [
            .init(food: "avena", base: 50, min: 30, max: 120, unit: false),
            .init(food: "leche-descremada", base: 250, min: 150, max: 400, unit: false),
            .init(food: "banano", base: 1, min: 0, max: 2, unit: true),
            .init(food: "huevo", base: 2, min: 1, max: 5, unit: true),
        ]),
        Dish(id: "yogur-avena", name: "Yogur con avena y banano", kind: "D", easy: true, plant: false, vegan: false, parts: [
            .init(food: "yogur-griego", base: 250, min: 150, max: 500, unit: false),
            .init(food: "avena", base: 40, min: 20, max: 110, unit: false),
            .init(food: "banano", base: 1, min: 0, max: 2, unit: true),
            .init(food: "almendras", base: 15, min: 10, max: 40, unit: false),
        ]),
        Dish(id: "tostadas", name: "Tostadas con huevo y aguacate", kind: "D", easy: false, plant: false, vegan: false, parts: [
            .init(food: "pan-integral", base: 2, min: 1, max: 5, unit: true),
            .init(food: "huevo", base: 2, min: 1, max: 5, unit: true),
            .init(food: "clara", base: 2, min: 0, max: 6, unit: true),
            .init(food: "aguacate", base: 50, min: 20, max: 100, unit: false),
            .init(food: "papaya", base: 150, min: 100, max: 200, unit: false),
        ]),
        Dish(id: "tortillas-huevo", name: "Tortillas con huevo y queso", kind: "D", easy: true, plant: false, vegan: false, parts: [
            .init(food: "tortilla-maiz", base: 3, min: 1, max: 6, unit: true),
            .init(food: "huevo", base: 2, min: 1, max: 5, unit: true),
            .init(food: "queso-fresco", base: 1, min: 1, max: 3, unit: true),
            .init(food: "frijoles-negros", base: 80, min: 40, max: 200, unit: false),
        ]),
        Dish(id: "pan-mani", name: "Pan con mantequilla de maní y banano", kind: "D", easy: true, plant: false, vegan: false, parts: [
            .init(food: "pan-integral", base: 2, min: 1, max: 5, unit: true),
            .init(food: "mantequilla-mani", base: 1, min: 1, max: 3, unit: true),
            .init(food: "banano", base: 1, min: 0, max: 2, unit: true),
            .init(food: "leche-descremada", base: 300, min: 200, max: 500, unit: false),
        ]),
        Dish(id: "huevo-platano", name: "Huevos con plátano maduro y queso", kind: "D", easy: false, plant: false, vegan: false, parts: [
            .init(food: "huevo", base: 3, min: 1, max: 6, unit: true),
            .init(food: "platano-maduro", base: 120, min: 50, max: 300, unit: false),
            .init(food: "queso-fresco", base: 1, min: 0, max: 3, unit: true),
        ]),
        Dish(id: "avena-mani", name: "Avena con maní y banano", kind: "D", easy: false, plant: true, vegan: false, parts: [
            .init(food: "avena", base: 60, min: 30, max: 140, unit: false),
            .init(food: "banano", base: 1, min: 0, max: 2, unit: true),
            .init(food: "mantequilla-mani", base: 1, min: 1, max: 3, unit: true),
        ]),
        Dish(id: "pinto-aguacate", name: "Gallo pinto con aguacate y tortillas", kind: "D", easy: true, plant: true, vegan: false, parts: [
            .init(food: "arroz-cocido", base: 120, min: 50, max: 300, unit: false),
            .init(food: "frijoles-negros", base: 150, min: 80, max: 350, unit: false),
            .init(food: "aguacate", base: 60, min: 20, max: 120, unit: false),
            .init(food: "tortilla-maiz", base: 1, min: 0, max: 5, unit: true),
        ]),
        Dish(id: "avena-soya", name: "Avena con leche de soya y banano", kind: "D", easy: false, plant: true, vegan: true, parts: [
            .init(food: "avena", base: 50, min: 30, max: 120, unit: false),
            .init(food: "leche-soya", base: 250, min: 150, max: 500, unit: false),
            .init(food: "banano", base: 1, min: 0, max: 2, unit: true),
            .init(food: "mantequilla-mani", base: 1, min: 0, max: 2, unit: true),
        ]),
    ]
    private static let mains: [Dish] = [
        Dish(id: "casado-pollo", name: "Casado de pollo", kind: "F", easy: true, plant: false, vegan: false, parts: [
            .init(food: "pollo-pechuga-cocida", base: 150, min: 80, max: 320, unit: false),
            .init(food: "arroz-cocido", base: 160, min: 50, max: 400, unit: false),
            .init(food: "frijoles-negros", base: 100, min: 40, max: 250, unit: false),
            .init(food: "tomate", base: 100, min: 100, max: 150, unit: false),
            .init(food: "platano-maduro", base: 60, min: 40, max: 200, unit: false),
        ]),
        Dish(id: "pasta-res", name: "Pasta con carne molida", kind: "F", easy: false, plant: false, vegan: false, parts: [
            .init(food: "pasta-cocida", base: 200, min: 80, max: 450, unit: false),
            .init(food: "res-molida-cocida", base: 120, min: 70, max: 250, unit: false),
            .init(food: "tomate", base: 100, min: 100, max: 150, unit: false),
            .init(food: "brocoli", base: 100, min: 100, max: 150, unit: false),
        ]),
        Dish(id: "casado-pescado", name: "Casado de pescado", kind: "F", easy: true, plant: false, vegan: false, parts: [
            .init(food: "tilapia-cocida", base: 170, min: 90, max: 350, unit: false),
            .init(food: "arroz-cocido", base: 160, min: 50, max: 400, unit: false),
            .init(food: "frijoles-negros", base: 100, min: 40, max: 250, unit: false),
            .init(food: "tomate", base: 100, min: 100, max: 150, unit: false),
            .init(food: "platano-maduro", base: 60, min: 40, max: 200, unit: false),
        ]),
        Dish(id: "pollo-papa", name: "Pollo con papa y brócoli", kind: "F", easy: false, plant: false, vegan: false, parts: [
            .init(food: "pollo-pechuga-cocida", base: 160, min: 80, max: 320, unit: false),
            .init(food: "papa-cocida", base: 250, min: 80, max: 600, unit: false),
            .init(food: "brocoli", base: 120, min: 100, max: 200, unit: false),
            .init(food: "aceite", base: 1, min: 0, max: 2, unit: true),
        ]),
        Dish(id: "casado-res", name: "Casado de bistec", kind: "F", easy: true, plant: false, vegan: false, parts: [
            .init(food: "res-magra-cocida", base: 150, min: 80, max: 320, unit: false),
            .init(food: "arroz-cocido", base: 160, min: 50, max: 400, unit: false),
            .init(food: "frijoles-negros", base: 100, min: 40, max: 250, unit: false),
            .init(food: "tomate", base: 100, min: 100, max: 150, unit: false),
            .init(food: "platano-maduro", base: 60, min: 40, max: 200, unit: false),
        ]),
        Dish(id: "ensalada-atun", name: "Ensalada de atún con garbanzos", kind: "F", easy: true, plant: false, vegan: false, parts: [
            .init(food: "atun-agua", base: 1, min: 1, max: 2, unit: true),
            .init(food: "garbanzos", base: 150, min: 60, max: 350, unit: false),
            .init(food: "tomate", base: 120, min: 100, max: 200, unit: false),
            .init(food: "aguacate", base: 50, min: 30, max: 100, unit: false),
            .init(food: "pan-integral", base: 1, min: 0, max: 4, unit: true),
        ]),
        Dish(id: "lentejas", name: "Lentejas con arroz", kind: "F", easy: true, plant: true, vegan: false, parts: [
            .init(food: "lentejas", base: 250, min: 120, max: 500, unit: false),
            .init(food: "arroz-cocido", base: 150, min: 50, max: 350, unit: false),
            .init(food: "vegetales-mixtos", base: 100, min: 100, max: 150, unit: false),
            .init(food: "aguacate", base: 50, min: 30, max: 100, unit: false),
        ]),
        Dish(id: "cerdo-arroz", name: "Lomito de cerdo con arroz", kind: "F", easy: false, plant: false, vegan: false, parts: [
            .init(food: "cerdo-lomito-cocido", base: 150, min: 80, max: 320, unit: false),
            .init(food: "arroz-cocido", base: 180, min: 50, max: 450, unit: false),
            .init(food: "vegetales-mixtos", base: 120, min: 100, max: 200, unit: false),
            .init(food: "aguacate", base: 40, min: 30, max: 100, unit: false),
        ]),
        Dish(id: "tortillas-pollo", name: "Tortillas de harina con pollo", kind: "F", easy: true, plant: false, vegan: false, parts: [
            .init(food: "tortilla-harina", base: 2, min: 1, max: 5, unit: true),
            .init(food: "pollo-pechuga-cocida", base: 140, min: 80, max: 300, unit: false),
            .init(food: "frijoles-negros", base: 80, min: 40, max: 200, unit: false),
            .init(food: "aguacate", base: 50, min: 30, max: 100, unit: false),
            .init(food: "tomate", base: 80, min: 80, max: 120, unit: false),
        ]),
        Dish(id: "salmon-camote", name: "Salmón con camote", kind: "F", easy: false, plant: false, vegan: false, parts: [
            .init(food: "salmon-cocido", base: 150, min: 90, max: 280, unit: false),
            .init(food: "camote", base: 220, min: 60, max: 550, unit: false),
            .init(food: "vegetales-mixtos", base: 120, min: 100, max: 200, unit: false),
        ]),
        Dish(id: "bistec-papa", name: "Bistec con papa y ensalada", kind: "F", easy: false, plant: false, vegan: false, parts: [
            .init(food: "res-magra-cocida", base: 160, min: 80, max: 320, unit: false),
            .init(food: "papa-cocida", base: 250, min: 80, max: 600, unit: false),
            .init(food: "tomate", base: 120, min: 100, max: 200, unit: false),
            .init(food: "aceite", base: 1, min: 0, max: 2, unit: true),
        ]),
        Dish(id: "arroz-camarones", name: "Arroz con camarones", kind: "F", easy: false, plant: false, vegan: false, parts: [
            .init(food: "camarones-cocidos", base: 180, min: 100, max: 350, unit: false),
            .init(food: "arroz-cocido", base: 220, min: 80, max: 500, unit: false),
            .init(food: "vegetales-mixtos", base: 120, min: 100, max: 200, unit: false),
            .init(food: "aceite", base: 1, min: 0, max: 2, unit: true),
        ]),
        Dish(id: "huevo-papa", name: "Torta de huevo con papa", kind: "F", easy: false, plant: false, vegan: false, parts: [
            .init(food: "huevo", base: 3, min: 2, max: 6, unit: true),
            .init(food: "clara", base: 3, min: 0, max: 8, unit: true),
            .init(food: "papa-cocida", base: 250, min: 80, max: 600, unit: false),
            .init(food: "tomate", base: 120, min: 100, max: 200, unit: false),
        ]),
        Dish(id: "pasta-garbanzos", name: "Pasta con garbanzos y brócoli", kind: "F", easy: false, plant: true, vegan: false, parts: [
            .init(food: "garbanzos", base: 200, min: 100, max: 400, unit: false),
            .init(food: "pasta-cocida", base: 180, min: 60, max: 400, unit: false),
            .init(food: "brocoli", base: 100, min: 100, max: 200, unit: false),
            .init(food: "aceite", base: 1, min: 0, max: 2, unit: true),
        ]),
        Dish(id: "tofu-arroz", name: "Tofu con arroz y vegetales", kind: "F", easy: false, plant: true, vegan: true, parts: [
            .init(food: "tofu", base: 200, min: 100, max: 400, unit: false),
            .init(food: "arroz-cocido", base: 150, min: 50, max: 350, unit: false),
            .init(food: "vegetales-mixtos", base: 120, min: 100, max: 200, unit: false),
            .init(food: "aceite", base: 1, min: 0, max: 2, unit: true),
        ]),
        Dish(id: "muslo-camote", name: "Muslo de pollo con camote", kind: "F", easy: false, plant: false, vegan: false, parts: [
            .init(food: "pollo-muslo-cocido", base: 150, min: 80, max: 300, unit: false),
            .init(food: "camote", base: 220, min: 60, max: 550, unit: false),
            .init(food: "vegetales-mixtos", base: 120, min: 100, max: 200, unit: false),
        ]),
    ]
    private static let snacks: [Dish] = [
        Dish(id: "yogur-fruta", name: "Yogur con banano y almendras", kind: "M", easy: true, plant: false, vegan: false, parts: [
            .init(food: "yogur-griego", base: 200, min: 100, max: 400, unit: false),
            .init(food: "banano", base: 1, min: 0, max: 2, unit: true),
            .init(food: "almendras", base: 15, min: 10, max: 40, unit: false),
        ]),
        Dish(id: "sandwich-pollo", name: "Sándwich de pollo", kind: "M", easy: true, plant: false, vegan: false, parts: [
            .init(food: "pan-integral", base: 2, min: 2, max: 4, unit: true),
            .init(food: "pollo-pechuga-cocida", base: 80, min: 50, max: 200, unit: false),
            .init(food: "tomate", base: 50, min: 50, max: 80, unit: false),
        ]),
        Dish(id: "batido", name: "Batido de banano y avena", kind: "M", easy: false, plant: false, vegan: false, parts: [
            .init(food: "leche-descremada", base: 300, min: 200, max: 500, unit: false),
            .init(food: "banano", base: 1, min: 1, max: 2, unit: true),
            .init(food: "avena", base: 30, min: 20, max: 80, unit: false),
            .init(food: "mantequilla-mani", base: 1, min: 0, max: 2, unit: true),
        ]),
        Dish(id: "tortilla-atun", name: "Tortillas con atún", kind: "M", easy: true, plant: false, vegan: false, parts: [
            .init(food: "atun-agua", base: 1, min: 1, max: 2, unit: true),
            .init(food: "tortilla-maiz", base: 2, min: 0, max: 5, unit: true),
            .init(food: "tomate", base: 50, min: 50, max: 80, unit: false),
        ]),
        Dish(id: "manzana-mani", name: "Manzana con mantequilla de maní", kind: "M", easy: true, plant: true, vegan: false, parts: [
            .init(food: "manzana", base: 1, min: 1, max: 2, unit: true),
            .init(food: "mantequilla-mani", base: 1, min: 1, max: 3, unit: true),
        ]),
        Dish(id: "huevos-duros", name: "Huevos duros con fruta", kind: "M", easy: true, plant: false, vegan: false, parts: [
            .init(food: "huevo", base: 2, min: 1, max: 4, unit: true),
            .init(food: "manzana", base: 1, min: 0, max: 2, unit: true),
        ]),
        Dish(id: "pan-queso", name: "Pan con queso y tomate", kind: "M", easy: true, plant: false, vegan: false, parts: [
            .init(food: "pan-integral", base: 2, min: 1, max: 4, unit: true),
            .init(food: "queso-fresco", base: 1, min: 1, max: 3, unit: true),
            .init(food: "tomate", base: 50, min: 50, max: 80, unit: false),
        ]),
        Dish(id: "almendras-fruta", name: "Fruta con almendras", kind: "M", easy: true, plant: true, vegan: false, parts: [
            .init(food: "almendras", base: 25, min: 10, max: 50, unit: false),
            .init(food: "banano", base: 1, min: 0, max: 2, unit: true),
            .init(food: "papaya", base: 150, min: 100, max: 250, unit: false),
        ]),
        Dish(id: "tortilla-frijoles", name: "Tortillas con frijoles", kind: "M", easy: true, plant: true, vegan: false, parts: [
            .init(food: "tortilla-maiz", base: 2, min: 1, max: 5, unit: true),
            .init(food: "frijoles-negros", base: 100, min: 50, max: 250, unit: false),
            .init(food: "tomate", base: 50, min: 50, max: 80, unit: false),
        ]),
    ]
}
