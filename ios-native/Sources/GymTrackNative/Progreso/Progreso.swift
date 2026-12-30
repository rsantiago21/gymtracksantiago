// Progreso: Cuerpo, Ejercicios, Comida y Apnea (js/features/progress/index.js).
import GymTrackCore
import SwiftUI

enum ProgresoMode: String, CaseIterable {
    case cuerpo, ejercicios, comida, apnea
    var title: String { rawValue.capitalized }
    @MainActor static var current: ProgresoMode { ProgresoMode(rawValue: Store.shared.settings["progressMode"].string ?? "") ?? .cuerpo }
}

// Ventanas propias de Progreso (las abre el panel, aunque esté abajo).
@MainActor
final class ProgresoNav: ObservableObject {
    static let shared = ProgresoNav()
    enum Sheet: Hashable, Identifiable {
        case zona(String), musculo(String), ejercicio(Int)
        case medidas, historialMedidas
        case registro(String?), fotos(String), comparar
        var id: Self { self }
    }
    @Published var sheet: Sheet?
    // Secciones abiertas: se quedan así al cambiar de pantalla.
    @Published var metricsOpen = false
    @Published var historyOpen = false
}

// Cuentas ya hechas, una sola vez por cambio de datos (o de día).
@MainActor
final class ProgresoData {
    static let shared = ProgresoData()
    private var key = ""
    private var _summary: BodySummary?, _records: RecordBook?, _weeks: [Int]?
    private func check() {
        let k = "\(Store.shared.version)|\(Dates.iso())"
        if k != key { key = k; _summary = nil; _records = nil; _weeks = nil }
    }
    private var db: Database { Store.shared.db }
    var summary: BodySummary {
        check()
        if let s = _summary { return s }
        let s = BodySummary(weights: db.bodyweight, measurements: db.measurements, profile: db.profile, goals: db.goals, units: Store.shared.units)
        _summary = s
        return s
    }
    var records: RecordBook {
        check()
        if let r = _records { return r }
        let r = RecordBook(db.workouts)
        _records = r
        return r
    }
    var setsPerWeek: [Int] {
        check()
        if let w = _weeks { return w }
        let w = ProgressStats.setsPerWeek(db.workouts)
        _weeks = w
        return w
    }
    var weekHeat: [String: Double] { Heat.normalize(BodyData.shared.weekSets) }
}

enum ProgresoStage: SectionStage {
    static func widgets() -> [StageSlot: StageWidget] {
        if ProgresoMode.current == .comida { return ProgresoEnlaces.comidaWidgets() }
        let store = Store.shared, data = ProgresoData.shared, router = Router.shared
        let logs = store.db.bodyweight, units = store.units
        var sub = "tocá para anotar"
        if let last = logs.last {
            sub = units.label
            if logs.count > 1 { sub = "\(BodySummary.signed(units.display(last.weight) - units.display(logs[logs.count - 2].weight))) \(units.label)" }
        }
        let s = data.summary
        return [
            .tl: .stat("Peso", logs.last.map { units.text($0.weight) } ?? "—", sub, plus: true) { router.sheet = .peso },
            .tr: .custom("Metas. Peso: \(s.weightGoal.goalText), \(s.weightGoal.spoken). Grasa: \(s.fatGoal.goalText), \(s.fatGoal.spoken). Tocá para cambiarlas",
                         action: { router.sheet = .metas }) { MetasLado(weight: s.weightGoal, fat: s.fatGoal) },
            .bl: .stat("Entrenos", "\(ProgressStats.workouts(store.db.workouts, days: 30))", "últimos 30 días"),
            .br: .bars("Series", data.setsPerWeek.map(Double.init), names: ProgressStats.weekNames(), sub: "por semana"),
        ]
    }

    static func lens() -> StageLens {
        let heat = ProgresoData.shared.weekHeat, nav = ProgresoNav.shared
        switch ProgresoMode.current {
        case .cuerpo:
            return StageLens(text: "Tocá una zona para ver tus medidas", paint: .heat(ProgressStats.generalHeat(heat))) { z in
                if let g = GeneralZone.of(muscle: z) { nav.sheet = .zona(g.id) }
            }
        case .ejercicios:
            return StageLens(text: "Tocá un músculo para ver sus ejercicios", paint: .heat(heat)) { nav.sheet = .musculo($0) }
        case .comida, .apnea:
            return StageLens(text: "Series · 7 días", paint: .heat(heat)) { StageState.shared.say(Heat.zoneText(BodyData.shared.weekSets, $0)) }
        }
    }
}

// "Metas" al lado de la silueta: la meta y, con una flecha, lo que falta.
private struct MetasLado: View {
    @Environment(\.pal) private var pal
    let weight: BodySummary.Goal, fat: BodySummary.Goal
    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text("Metas").font(.system(size: 14, weight: .semibold)).foregroundStyle(pal.muted)
            if weight.goal == nil && fat.goal == nil {
                Text("Poner metas").font(.system(size: 17, weight: .heavy))
                small("peso y grasa")
            } else {
                line(weight); line(fat)
                if weight.goal == nil { small("+ peso") } else if fat.goal == nil { small("+ grasa") }
            }
        }
    }
    @ViewBuilder private func line(_ g: BodySummary.Goal) -> some View {
        if let v = g.goal {
            (Text(Num.text(v)).font(.system(size: 22, weight: .heavy)) + Text(" \(g.unit)").font(.system(size: 13, weight: .semibold)))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(g.arrow).font(.system(size: 13, weight: .semibold)).foregroundStyle(g.done ? pal.green : pal.muted)
        }
    }
    private func small(_ t: String) -> some View { Text(t).font(.system(size: 13)).foregroundStyle(pal.muted) }
}

struct ProgresoPanel: View {
    @ObservedObject private var store = Store.shared
    @ObservedObject private var nav = ProgresoNav.shared
    private var mode: Binding<ProgresoMode> {
        Binding(get: { ProgresoMode.current }, set: { m in store.setSettings { $0["progressMode"] = .string(m.rawValue) } })
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Segments(options: ProgresoMode.allCases.map { ($0, $0.title) }, selection: mode)
            switch mode.wrappedValue {
            case .cuerpo: ProgresoCuerpo()
            case .ejercicios: ProgresoEjercicios()
            case .comida: ProgresoEnlaces.comida()
            case .apnea: ProgresoEnlaces.apnea()
            }
        }
        .sheet(item: $nav.sheet) { ProgresoVentana(sheet: $0) }
        .task { ProgresoDemo.open() }
    }
}

private struct ProgresoVentana: View {
    let sheet: ProgresoNav.Sheet
    var body: some View {
        switch sheet {
        case .zona(let id): ZonaMedidasSheet(zone: GeneralZone.all.first { $0.id == id } ?? GeneralZone.all[0])
        case .musculo(let z): MusculoProgresoSheet(zone: z)
        case .ejercicio(let id): EjercicioProgresoSheet(exerciseId: id)
        case .medidas: MedidasForm(zone: nil)
        case .historialMedidas: MedidasHistorialSheet()
        case .registro(let d): FotosForm(date: d)
        case .fotos(let d): FotosVer(date: d)
        case .comparar: FotosComparar()
        }
    }
}

// Pantallas de prueba: progreso-ejercicios, progreso-fotos-panel, progreso-zona...
@MainActor
private enum ProgresoDemo {
    static var done = false
    static func open() {
        guard Demo.on, !done, Demo.screen.hasPrefix("progreso-") else { return }
        done = true
        let parts = Demo.screen.split(separator: "-").map(String.init), nav = ProgresoNav.shared
        if let m = parts.compactMap(ProgresoMode.init(rawValue:)).first {
            Store.shared.setSettings { $0["progressMode"] = .string(m.rawValue) }
            Router.shared.panelUp = true
        }
        let sheets: [String: ProgresoNav.Sheet] = ["zona": .zona("brazo"), "musculo": .musculo("chest"), "ejercicio": .ejercicio(1), "medidas": .medidas,
            "historialmedidas": .historialMedidas, "registro": .registro(nil), "comparar": .comparar]
        guard let s = parts.compactMap({ sheets[$0] }).first else { return }
        Task {
            try? await Task.sleep(nanoseconds: 600_000_000)
            nav.sheet = s
        }
    }
}
