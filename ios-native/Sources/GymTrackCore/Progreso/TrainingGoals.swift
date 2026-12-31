// Objetivos del perfil y las series por semana que sugiere cada uno
// (js/features/progress/profile.js).
import Foundation

public enum TrainingGoals {
    public static let maxSets = 30          // límite razonable por semana y grupo
    public static let groups: [(id: String, label: String)] = [
        ("chest", "Pecho"), ("back", "Espalda"), ("legs", "Piernas"), ("shoulders", "Hombros"), ("core", "Core"), ("arms", "Brazos"),
    ]
    public static let options: [(id: String, label: String)] = [
        ("lose_fat", "Perder grasa"), ("maintain", "Mantener"), ("build_muscle", "Hipertrofia"), ("gain_strength", "Fuerza"),
        ("powerbuilding", "Powerbuilding"), ("recomp", "Recomposición"), ("endurance", "Resistencia"), ("general_fitness", "Salud general"),
        ("health", "Salud / longevidad"), ("mobility", "Movilidad"),
    ]
    public static let suggested: [String: [String: Double]] = {
        func g(_ chest: Double, _ back: Double, _ legs: Double, _ shoulders: Double, _ core: Double, _ arms: Double) -> [String: Double] {
            ["chest": chest, "back": back, "legs": legs, "shoulders": shoulders, "core": core, "arms": arms]
        }
        return [
            "lose_fat": g(10, 10, 10, 6, 6, 4), "maintain": g(12, 12, 12, 6, 6, 4), "build_muscle": g(16, 16, 16, 8, 8, 6),
            "gain_strength": g(10, 10, 10, 6, 6, 4), "powerbuilding": g(12, 12, 12, 8, 6, 6), "recomp": g(12, 12, 12, 6, 6, 4),
            "endurance": g(8, 8, 8, 4, 4, 2), "general_fitness": g(10, 10, 10, 6, 6, 4), "health": g(8, 8, 8, 4, 4, 2), "mobility": g(6, 6, 6, 3, 3, 2),
        ]
    }()
}
