// Búsqueda en la base pública de USDA FoodData Central (usda.js). Valores por
// 100 g. Sin clave propia usa DEMO_KEY, que deja pocas búsquedas por hora.
import Foundation

extension Food {
    // USDA está en inglés: se traducen las palabras comunes antes de buscar.
    static let toEnglish: [String: String] = [
        "res": "beef", "carne": "beef", "bistec": "beef steak", "lomo": "loin", "solomo": "sirloin", "molida": "ground",
        "pollo": "chicken", "pechuga": "breast", "muslo": "thigh", "cerdo": "pork", "chancho": "pork", "chuleta": "chop",
        "pavo": "turkey", "jamon": "ham", "tocino": "bacon", "salchicha": "sausage", "pescado": "fish", "atun": "tuna",
        "salmon": "salmon", "camaron": "shrimp", "camarones": "shrimp", "huevo": "egg", "huevos": "egg", "clara": "egg white",
        "leche": "milk", "queso": "cheese", "yogur": "yogurt", "yogurt": "yogurt", "mantequilla": "butter", "natilla": "sour cream",
        "arroz": "rice", "frijol": "beans", "frijoles": "beans", "negros": "black", "rojos": "red", "lentejas": "lentils",
        "garbanzos": "chickpeas", "pan": "bread", "tortilla": "tortilla", "maiz": "corn", "harina": "flour", "avena": "oats",
        "pasta": "pasta", "papa": "potato", "papas": "potato", "camote": "sweet potato", "yuca": "cassava", "platano": "plantain",
        "maduro": "ripe", "verde": "green", "banano": "banana", "manzana": "apple", "naranja": "orange", "pina": "pineapple",
        "papaya": "papaya", "mango": "mango", "fresa": "strawberries", "fresas": "strawberries", "aguacate": "avocado",
        "tomate": "tomato", "lechuga": "lettuce", "zanahoria": "carrot", "brocoli": "broccoli", "cebolla": "onion",
        "mani": "peanuts", "almendras": "almonds", "nueces": "walnuts", "aceite": "oil", "azucar": "sugar", "miel": "honey",
        "cafe": "coffee", "jugo": "juice", "chocolate": "chocolate", "galleta": "cookie", "galletas": "cookies",
        "crudo": "raw", "cruda": "raw", "cocido": "cooked", "cocida": "cooked", "hervido": "boiled", "hervida": "boiled",
        "frito": "fried", "frita": "fried", "asado": "roasted", "asada": "roasted", "plancha": "grilled", "horneado": "baked",
        "horneada": "baked", "integral": "whole wheat", "descremada": "nonfat", "entera": "whole", "blanco": "white", "blanca": "white",
    ]
    private static let skip: Set<String> = ["de", "con", "sin", "y", "el", "la", "los", "las", "en", "a"]

    public static func englishQuery(_ q: String) -> String {
        var out: [String] = []
        for w in words(q) where !skip.contains(w) {
            for e in (toEnglish[w] ?? w).split(separator: " ").map(String.init) where !out.contains(e) { out.append(e) }
        }
        return out.joined(separator: " ")
    }

    public static func usdaURL(_ english: String, key: String) -> URL? {
        var c = URLComponents(string: "https://api.nal.usda.gov/fdc/v1/foods/search")
        c?.queryItems = [.init(name: "api_key", value: key.isEmpty ? "DEMO_KEY" : key), .init(name: "query", value: english), .init(name: "pageSize", value: "25")]
            + ["Foundation", "SR Legacy", "Survey (FNDDS)"].map { .init(name: "dataType", value: $0) }
        return c?.url
    }

    public static func parseUsda(_ json: JSON) -> [Item] {
        (json["foods"].array ?? []).compactMap { f in
            let list = f["foodNutrients"].array ?? []
            func nutrient(_ id: Int, _ number: String) -> Double? {
                list.first { $0["nutrientId"].int == id || text($0["nutrientNumber"]) == number }?["value"].number
            }
            func isKcal(_ n: JSON) -> Bool { (n["unitName"].string ?? "").lowercased().contains("kcal") }
            let p = nutrient(1003, "203"), fat = nutrient(1004, "204"), c = nutrient(1005, "205")
            // Energía directa; si no, la de Atwater; si no, con los macros.
            var kcal = (list.first { ($0["nutrientId"].int == 1008 || text($0["nutrientNumber"]) == "208") && isKcal($0) }
                ?? list.first { [2047, 2048].contains($0["nutrientId"].int ?? 0) && isKcal($0) })?["value"].number
            if kcal == nil, let p, let fat, let c { kcal = (p * 4 + c * 4 + fat * 9).rounded() }
            guard let p, let kcal, let id = f["fdcId"].int else { return nil }
            let type = ["Foundation": "USDA Foundation", "SR Legacy": "USDA SR Legacy", "Survey (FNDDS)": "USDA FNDDS"][f["dataType"].string ?? ""] ?? "USDA"
            return Item(id: "usda-\(id)", n: f["description"].string ?? "Alimento USDA", p: r1(p), c: r1(c ?? 0), f: r1(fat ?? 0), kcal: kcal.rounded(), src: "\(type) #\(id)")
        }
    }
    private static func text(_ j: JSON) -> String { j.string ?? j.int.map(String.init) ?? "" }
}
