// Qué vista corresponde a cada sección, ventana y pantalla completa.
import GymTrackCore
import SwiftUI

// Lo que va dentro del panel de cada sección.
struct SectionPanel: View {
    let section: AppSection
    var body: some View {
        switch section {
        case .inicio: InicioPanel()
        case .entrenar: EntrenarPanel()
        case .progreso: ProgresoPanel()
        case .rutinas: RutinasPanel()
        }
    }
}

struct SheetSwitch: View {
    let sheet: AppSheet
    var body: some View {
        switch sheet {
        case .mas: MasSheet()
        case .historial: HistorialSheet()
        case .ejercicios: EjerciciosSheet()
        case .perfil: PerfilSheet()
        case .ajustes: AjustesSheet()
        case .admin: AdminSheet()
        case .coach: CoachSheet()
        case .calculadora: CalculadoraSheet()
        case .metas: MetasSheet()
        case .peso: PesoSheet()
        case .comida: ComidaSheet()
        case .musculo(let zone): MusculoSheet(zone: zone)
        case .semana: WeekRecapSheet()
        case .recap: RecapView.current
        }
    }
}

struct FullSwitch: View {
    let full: FullScreen
    var body: some View {
        switch full {
        case .rutas: RutasScreen().themed()
        case .apnea: ApneaScreen().themed()
        }
    }
}

// Para las fotos de prueba: abre la app directo en una pantalla.
// Cada sección agrega las suyas en su propia extensión de Demo.
@MainActor
enum DemoScreens {
    static func open(_ name: String) {
        let r = Router.shared
        let parts = name.split(separator: "-").map(String.init)
        guard let first = parts.first else { return }
        if let s = AppSection(rawValue: first) { r.go(s, panel: parts.last == "panel") }
        else {
            let sheets: [String: AppSheet] = ["mas": .mas, "historial": .historial, "ejercicios": .ejercicios, "perfil": .perfil, "ajustes": .ajustes,
                "admin": .admin, "coach": .coach, "calculadora": .calculadora, "metas": .metas, "peso": .peso, "comida": .comida, "musculo": .musculo("chest"),
                "semana": .semana]
            if let s = sheets[first] { r.sheet = s }
            if first == "recap", let w = Store.shared.db.workouts.first { RecapView.show(name: w.name, blocks: w.ex, minutes: w.durationMinutes) }
            if let f = FullScreen(rawValue: first) { r.full = f }
        }
    }
}
