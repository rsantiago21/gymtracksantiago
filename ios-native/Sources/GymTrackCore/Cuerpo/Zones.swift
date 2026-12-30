// Músculos (zonas), sus nombres y a qué piezas del dibujo corresponden.
// Versión Swift de js/features/body/muscle-map.js, muscle-names.js y general-zones.js.
import Foundation

public enum Zones {
    public struct Info: Sendable { public let muscle: String, view: String; public let measureKey: String? }
    public static let all: [String: Info] = [
        "neck": .init(muscle: "neck", view: "front", measureKey: "neck"),
        "traps": .init(muscle: "traps", view: "back", measureKey: nil),
        "front_delts": .init(muscle: "delts", view: "front", measureKey: "shoulders"),
        "side_delts": .init(muscle: "delts", view: "front", measureKey: nil),
        "rear_delts": .init(muscle: "delts", view: "back", measureKey: nil),
        "chest": .init(muscle: "chest", view: "front", measureKey: "chest"),
        "biceps_long": .init(muscle: "biceps", view: "front", measureKey: "biceps_l"),
        "biceps_short": .init(muscle: "biceps", view: "front", measureKey: "biceps_r"),
        "triceps_long": .init(muscle: "triceps", view: "back", measureKey: nil),
        "triceps_lateral": .init(muscle: "triceps", view: "back", measureKey: nil),
        "forearm_flexors": .init(muscle: "forearms", view: "front", measureKey: "forearm_l"),
        "forearm_extensors": .init(muscle: "forearms", view: "back", measureKey: "forearm_r"),
        "abs": .init(muscle: "core", view: "front", measureKey: "abdomen"),
        "obliques": .init(muscle: "core", view: "front", measureKey: "waist"),
        "hip_flexors": .init(muscle: "hip", view: "front", measureKey: nil),
        "quads": .init(muscle: "quads", view: "front", measureKey: "thigh_l"),
        "hamstrings": .init(muscle: "hamstrings", view: "back", measureKey: "thigh_r"),
        "glutes": .init(muscle: "glutes", view: "back", measureKey: "hips"),
        "lower_back": .init(muscle: "lower_back", view: "back", measureKey: nil),
        "lats": .init(muscle: "lats", view: "back", measureKey: nil),
        "tibialis": .init(muscle: "tibialis", view: "front", measureKey: nil),
        "calves": .init(muscle: "calves", view: "back", measureKey: "calf_l"),
    ]
    // Orden de la web, para listas.
    public static let order = ["neck", "traps", "front_delts", "side_delts", "rear_delts", "chest", "biceps_long", "biceps_short",
                               "triceps_long", "triceps_lateral", "forearm_flexors", "forearm_extensors", "abs", "obliques", "hip_flexors",
                               "quads", "hamstrings", "glutes", "lower_back", "lats", "tibialis", "calves"]
    static let names: [String: String] = [
        "neck": "Cuello", "traps": "Trapecio", "front_delts": "Hombro de frente", "side_delts": "Hombro de lado", "rear_delts": "Hombro de atrás",
        "chest": "Pecho", "chest_upper": "Pecho alto", "chest_mid": "Pecho medio", "chest_lower": "Pecho bajo",
        "biceps_long": "Bíceps exterior", "biceps_short": "Bíceps interior", "triceps_long": "Tríceps interno", "triceps_lateral": "Tríceps externo",
        "forearm_flexors": "Antebrazo por dentro", "forearm_extensors": "Antebrazo por fuera", "abs": "Abdomen", "obliques": "Oblicuos",
        "hip_flexors": "Cadera (frente)", "quads": "Cuádriceps", "hamstrings": "Femorales", "glutes": "Glúteos", "lower_back": "Espalda baja",
        "lats": "Dorsales", "tibialis": "Espinilla", "calves": "Pantorrillas",
    ]
    static let details: [String: String] = [
        "front_delts": "deltoides anterior", "side_delts": "deltoides medio", "rear_delts": "deltoides posterior", "biceps_long": "cabeza larga",
        "biceps_short": "cabeza corta", "triceps_long": "cabeza larga", "triceps_lateral": "cabeza lateral", "forearm_flexors": "flexores",
        "forearm_extensors": "extensores", "abs": "recto abdominal", "hip_flexors": "psoas ilíaco", "quads": "recto femoral y vastos",
        "hamstrings": "isquiotibiales", "glutes": "glúteo mayor y medio", "lower_back": "erectores espinales", "lats": "dorsal ancho",
        "tibialis": "tibial anterior", "calves": "gemelos y sóleo",
    ]
    public static func label(_ zone: String) -> String { names[zone] ?? zone }
    public static func detail(_ zone: String) -> String { details[zone] ?? "" }       // "" si no tiene
    public static func view(_ zone: String) -> String { all[zone]?.view ?? "front" }

    // Zona → piezas del dibujo. Varias zonas pueden compartir piezas.
    public static let pieces: [String: [String]] = {
        var out: [String: [String]] = [:]
        for p in SilhouetteData.male where !p.zone.isEmpty { out[p.zone, default: []].append(p.id) }
        out["side_delts"] = out["front_delts"]
        for s in ["chest_upper", "chest_mid", "chest_lower"] { out[s] = out["chest"] }
        return out
    }()

    // Grupo muscular viejo del ejercicio → zonas.
    public static func zones(forGroup g: String) -> [String] {
        ["Pecho": ["chest"], "Espalda": ["lats", "lower_back", "traps"], "Hombros": ["front_delts", "side_delts", "rear_delts"],
         "Bíceps": ["biceps_long", "biceps_short", "forearm_flexors"], "Tríceps": ["triceps_long", "triceps_lateral"],
         "Piernas": ["quads", "hamstrings", "calves", "tibialis"], "Glúteos": ["glutes"], "Core": ["abs", "obliques"], "Cuello": ["neck"]][g] ?? []
    }
    public static func mainZone(forGroup g: String) -> String? {
        ["Pecho": "chest", "Espalda": "lats", "Hombros": "front_delts", "Bíceps": "biceps_long", "Tríceps": "triceps_long",
         "Piernas": "quads", "Glúteos": "glutes", "Core": "abs", "Cuello": "neck"][g]
    }

    // Roles de un músculo en un ejercicio.
    public static let roles: [(id: String, label: String, value: Double)] = [
        ("primary", "Principal", 100), ("secondary", "Secundario", 60), ("assistant", "Asistente", 30), ("stabilizer", "Estabilizador", 10),
    ]
}

// Las 22 zonas agrupadas en 10, para el modo Cuerpo de Progreso.
public struct GeneralZone: Sendable, Identifiable {
    public let id: String, label: String, muscles: [String], measure: [String]
    public static let all: [GeneralZone] = [
        .init(id: "cuello", label: "Cuello", muscles: ["neck"], measure: ["neck"]),
        .init(id: "hombros", label: "Hombros", muscles: ["front_delts", "side_delts", "rear_delts"], measure: ["shoulders"]),
        .init(id: "pecho", label: "Pecho", muscles: ["chest"], measure: ["chest"]),
        .init(id: "espalda", label: "Espalda", muscles: ["lats", "lower_back", "traps"], measure: []),
        .init(id: "brazo", label: "Brazo", muscles: ["biceps_long", "biceps_short", "triceps_long", "triceps_lateral"], measure: ["biceps_l", "biceps_r"]),
        .init(id: "antebrazo", label: "Antebrazo", muscles: ["forearm_flexors", "forearm_extensors"], measure: ["forearm_l", "forearm_r"]),
        .init(id: "abdomen", label: "Abdomen", muscles: ["abs", "obliques"], measure: ["abdomen"]),
        .init(id: "cadera", label: "Cadera", muscles: ["hip_flexors", "glutes"], measure: ["hips"]),
        .init(id: "muslo", label: "Muslo", muscles: ["quads", "hamstrings"], measure: ["thigh_l", "thigh_r"]),
        .init(id: "pantorrilla", label: "Pantorrilla", muscles: ["calves", "tibialis"], measure: ["calf_l", "calf_r"]),
    ]
    public static func of(muscle: String) -> GeneralZone? { all.first { $0.muscles.contains(muscle) } }
}
