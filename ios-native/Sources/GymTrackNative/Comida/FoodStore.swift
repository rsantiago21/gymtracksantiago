// Lo que se come. Igual que en la web, por ahora vive solo en este teléfono
// (un archivo por cuenta); no se sube a Supabase. Los nombres y la forma del
// archivo son los de la web, por si después se pasa a la cuenta.
import Combine
import Foundation
import GymTrackCore
import SwiftUI
import UIKit

@MainActor
final class FoodStore: ObservableObject {
    static let shared = FoodStore()

    @Published private(set) var log = Food.Log()
    @Published private(set) var version = 0
    @Published private(set) var error: String?
    // Lo pide el botón "Añadir comida" de la silueta; ComidaSheet lo abre.
    @Published var pendingAdd: FoodAdd?
    // Cuántas ventanas de añadir y del día hay abiertas: las mira el aviso de comida al tocarlo.
    var adding = 0, dayOpen = 0

    private(set) var user: String?
    private(set) var readable = false                 // el archivo se pudo leer: recién ahí se puede escribir
    private var bag = Set<AnyCancellable>()
    private var cachedTargets: (key: String, value: Food.Targets)?
    private var cachedPlans: (key: String, days: [String: Food.PlanDay?]) = ("", [:])
    // Lo último que se anotó desde el plan de comida, para Deshacer.
    struct Planned { let ids: [String], name, day: String, at: Date }
    @Published private(set) var planned: Planned?

    private init() {
        user = Store.shared.userId
        load()
        Store.shared.$session.map { $0?.userId }.removeDuplicates().dropFirst().sink { [weak self] id in
            MainActor.assumeIsolated { self?.user = id; self?.load() }
        }.store(in: &bag)
        let nc = NotificationCenter.default
        nc.publisher(for: UIApplication.didBecomeActiveNotification).sink { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if !self.readable { self.load() }
                HealthFood.shared.sync()
            }
        }.store(in: &bag)
        // Cambió el día: "Hoy" es otro.
        nc.publisher(for: UIApplication.significantTimeChangeNotification).sink { [weak self] _ in
            MainActor.assumeIsolated { self?.bump() }
        }.store(in: &bag)
        // Lo que faltó pasar a Salud si la app se cerró antes. Después de este init.
        Task { @MainActor in HealthFood.shared.sync() }
    }

    // ---------- Guardar ----------
    private var url: URL { Disk.dir.appendingPathComponent("comida-\(user ?? "local").json") }

    private func load() {
        defer { bump() }
        log = Food.Log(); readable = true; error = nil
        if Demo.on { log = Food.demo(); return }
        let u = url
        guard FileManager.default.fileExists(atPath: u.path) else { return }
        guard let data = try? Data(contentsOf: u) else { readable = false; return }      // teléfono bloqueado: se reintenta
        if let l = try? JSONDecoder().decode(Food.Log.self, from: data) { log = l; return }
        // Archivo dañado: se aparta, no se pisa.
        try? FileManager.default.moveItem(at: u, to: u.deletingPathExtension().appendingPathExtension("\(Int(Date().timeIntervalSince1970)).roto"))
        if let user { HealthFood.forget(user) }          // la lista vacía no puede borrar lo que ya está en Salud
        error = "No se pudo leer la comida guardada. Quedó una copia aparte en el teléfono."
    }
    private func bump() { version += 1; StageState.shared.refresh() }

    // Todo cambio pasa por acá: primero el archivo, después la pantalla y Salud.
    // Devuelve false si no se pudo guardar (y no cambia nada).
    @discardableResult
    func change(_ edit: (inout Food.Log) -> Void) -> Bool {
        if !readable { load() }
        guard readable else { error = "No se pudo guardar en el teléfono. Probá de nuevo."; return false }
        var next = log
        edit(&next)
        guard next != log else { return true }
        if !Demo.on {
            do {
                try JSONEncoder().encode(next).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            } catch {
                self.error = "No se pudo guardar en el teléfono. Puede que no quede espacio."
                return false
            }
        }
        let food = next.entries != log.entries
        log = next
        error = nil
        bump()
        if food { HealthFood.shared.sync(ask: true) }
        return true
    }

    // ---------- Para las pantallas ----------
    // Metas calculadas con el perfil, el peso y los escaneos.
    var targets: Food.Targets {
        let key = "\(version)-\(Store.shared.version)-\(Dates.iso())"
        if let c = cachedTargets, c.key == key { return c.value }
        let t = Food.computeTargets(log, db: Store.shared.db)
        cachedTargets = (key, t)
        return t
    }
    // Un corte con fecha vale solo hasta ese día: cada día usa su meta.
    func day(_ iso: String = Dates.iso()) -> Food.Day {
        let t = log.targets.until == nil || iso == Dates.iso() ? targets : Food.computeTargets(log, db: Store.shared.db, day: iso)
        return Food.daySummary(log, day: iso, targets: t)
    }
    var today: Food.Day { day() }
    func lastDays(_ n: Int = 7) -> [Food.DayTotal] { Food.lastDays(log, n) }

    // ---------- Plan de comida ----------
    func planDay(_ iso: String = Dates.iso()) -> Food.PlanDay? {
        let key = "\(version)-\(Store.shared.version)-\(Dates.iso())"
        if cachedPlans.key != key { cachedPlans = (key, [:]) }
        if let d = cachedPlans.days[iso] { return d }
        let d = Food.planDay(log, db: Store.shared.db, day: iso)
        cachedPlans.days[iso] = .some(d)
        return d
    }
    @discardableResult func setPlan(_ p: Food.MealPlan) -> Bool {
        var p = p
        p.tidy()
        return change { $0.plan = p }
    }
    // Anota hoy una comida del plan.
    func addPlanned(_ name: String) {
        // Un segundo toque muy seguido caería sobre la comida que sigue: se ignora.
        if let last = planned, Date().timeIntervalSince(last.at) < 0.8 { return }
        guard let m = planDay()?.meals.first(where: { $0.name == name }), !m.done, !m.items.isEmpty else { return }
        var ids: [String] = []
        guard change({ ids = Food.logPlanned(m, in: &$0) }) else { return }
        planned = Planned(ids: ids, name: m.name, day: Dates.iso(), at: Date())
        Haptics.success()
    }
    func undoPlanned() {
        guard let p = planned, change({ $0.entries.removeAll { e in p.ids.contains(e.id) } }) else { return }
        planned = nil
        Haptics.tap()
    }
    func forgetPlanned() { if planned != nil { planned = nil } }

    // Abre Comida con la ventana de añadir encima (botón de la silueta).
    func openAdd(meal: String? = nil) {
        pendingAdd = FoodAdd(start: meal)
        Router.shared.sheet = .comida
    }
}

// Con qué se abre la ventana "Añadir comida". meal: para cambiar un tiempo ya
// anotado. start: el que se propone, y se puede cambiar. items: empieza con eso.
struct FoodAdd: Identifiable {
    let id = UUID()
    var day = Dates.iso()
    var meal: String?
    var start: String?
    var items: [Food.Eaten] = []
}

// Clave propia de USDA (opcional), solo de este teléfono, como en la web.
enum UsdaKey {
    static var value: String {
        get { Local.d.string(forKey: "usdaClave") ?? "" }
        set { Local.d.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "usdaClave") }
    }
}

// ---------- Alrededor de la silueta ----------
// Progreso en modo Comida usa widgets(); Inicio puede usar spot().
@MainActor
struct FoodStageData {
    let day: Food.Day
    let week: [Food.DayTotal]
    init() { day = FoodStore.shared.today; week = FoodStore.shared.lastDays(7) }

    var leftLabel: String { day.kcalLeft.map { $0 >= 0 ? "Te quedan" : "Te pasaste" } ?? "Calorías" }
    var leftValue: String { Food.big(abs(day.kcalLeft ?? day.kcal), max: 0) }
    var leftSub: String { day.kcalLeft == nil ? "hoy" : "kcal hoy" }
    var bars: [Double] { week.map { $0.protein.rounded() } }
    var names: [String] { week.map { FoodText.short($0.day) } }

    func spot() -> StageWidget {
        let d = day
        return .custom("Comida hoy: \(Food.big(d.protein, max: 0)) gramos de proteína y \(Food.big(d.kcal, max: 0)) kcal. Tocá para ver el día y anotar",
                       action: { Router.shared.sheet = .comida }) { FoodSpot(day: d) }
    }
    func widgets() -> [StageSlot: StageWidget] {
        [.tl: spot(),
         .tr: .stat(leftLabel, leftValue, leftSub),
         .bl: .button("plus", "Añadir comida", primary: true) { FoodStore.shared.openAdd() },
         .br: .bars("Proteína", bars, names: names, sub: "g por día")]
    }
}

enum FoodText {
    // "Hoy", "Lun"...
    static func short(_ iso: String) -> String {
        if iso == Dates.iso() { return "Hoy" }
        guard let d = Dates.day(iso) else { return "" }
        return String(Dates.dayLabel(Dates.dayKey(d)).prefix(3))
    }
    static func icon(_ meal: String) -> String {
        ["Desayuno": "sunrise.fill", "Almuerzo": "sun.max.fill", "Merienda": "cup.and.saucer.fill", "Cena": "moon.stars.fill"][meal] ?? "fork.knife"
    }
}

// Proteína grande, calorías abajo y una barrita por meta.
private struct FoodSpot: View {
    @Environment(\.pal) private var pal
    let day: Food.Day
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Comida hoy").font(.system(size: 14, weight: .semibold)).foregroundStyle(pal.muted).lineLimit(1).minimumScaleFactor(0.7)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(Food.big(day.protein, max: 0)).font(.system(size: 30, weight: .heavy)).monospacedDigit()
                Text("g").font(.system(size: 14, weight: .semibold)).foregroundStyle(pal.muted)
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            if let g = day.goals.protein, g > 0 { Bar(value: day.protein / g, height: 5) }
            Text(kcal).font(.system(size: 13)).foregroundStyle(pal.muted).lineLimit(2)
            if let g = day.goals.kcal, g > 0 { Bar(value: day.kcal / g, height: 5) }
        }
    }
    private var kcal: String {
        let k = Food.big(day.kcal, max: 0)
        if let g = day.goals.kcal, g > 0 { return "\(k) de \(Food.big(g, max: 0)) kcal" }
        return "\(k) kcal"
    }
}
