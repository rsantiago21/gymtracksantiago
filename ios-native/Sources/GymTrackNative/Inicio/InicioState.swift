// Lo que se ve en Inicio: qué pinta la silueta, el músculo elegido y los días del análisis.
import GymTrackCore
import SwiftUI

@MainActor
final class InicioState: ObservableObject {
    static let shared = InicioState()
    enum Mode: String, CaseIterable, Hashable {
        case sets, strength, recovery
        var label: String { self == .sets ? "Series" : self == .strength ? "Fuerza" : "Recuperación" }
    }
    private static let key = "gymtrack_sil_mode"

    @Published var mode: Mode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: Self.key); StageState.shared.refresh() }
    }
    // Ficha abierta: "chest", "biceps", "lats"... (Zones.card)
    @Published var selected: String? { didSet { if selected != oldValue { StageState.shared.refresh() } } }
    @Published var days = 30

    private init() {
        mode = Mode(rawValue: UserDefaults.standard.string(forKey: Self.key) ?? "") ?? .sets
        if Demo.screen.contains("fuerza") { mode = .strength } else if Demo.screen.contains("recuperacion") { mode = .recovery } else if Demo.on { mode = .sets }
    }

    // Tocar un músculo en la silueta: abre su ficha; el mismo otra vez la cierra.
    func tap(_ zone: String) {
        let key = Zones.card(zone), router = Router.shared
        if case .musculo? = router.sheet {
            if selected == key { router.sheet = nil } else { selected = key }
            return
        }
        selected = key
        router.sheet = .musculo(key)
    }
    // Desde una lista: además gira la silueta si el músculo es del otro lado.
    func open(_ zone: String) {
        StageState.shared.show(zone: Zones.cardZones(Zones.card(zone))[0])
        tap(zone)
    }
}
