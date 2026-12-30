// Qué pantalla se ve. Cualquier vista puede pedir otra:
//   @EnvironmentObject private var router: Router
//   router.go(.entrenar)      router.full = .rutas      router.sheet = .metas
import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case inicio, entrenar, progreso, rutinas
    var id: String { rawValue }
    var title: String { ["inicio": "Inicio", "entrenar": "Entrenar", "progreso": "Progreso", "rutinas": "Rutinas"][rawValue]! }
    var symbol: String { ["inicio": "house", "entrenar": "plus.circle", "progreso": "chart.line.uptrend.xyaxis", "rutinas": "square.grid.2x2"][rawValue]! }
}

// Pantallas que ocupan todo el teléfono.
enum FullScreen: String, Identifiable { case rutas, apnea; var id: String { rawValue } }

// Ventanas que suben desde abajo.
enum AppSheet: Identifiable, Equatable {
    case mas, historial, ejercicios, perfil, ajustes, admin, coach, calculadora
    case metas, peso, comida
    case musculo(String)                    // clave de zona
    case semana, recap                      // resumen de la semana y del entreno recién terminado (RecapView.show)
    var id: String { String(describing: self) }
}

@MainActor
final class Router: ObservableObject {
    static let shared = Router()
    @Published var section: AppSection = .inicio
    @Published var panelUp = false          // el panel que sube sobre la silueta
    @Published var sheet: AppSheet?
    @Published var full: FullScreen?
    @Published var toast: String?

    func go(_ s: AppSection, panel: Bool? = nil) {
        if s == section, panel == nil { panelUp.toggle(); return }
        section = s
        if let panel { panelUp = panel }
    }
    // Aviso corto que aparece arriba y se va solo.
    func say(_ text: String) {
        toast = text
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if self?.toast == text { self?.toast = nil }
        }
    }
}
