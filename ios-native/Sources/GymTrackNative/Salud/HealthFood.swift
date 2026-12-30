// La comida se anota sola en Salud: al añadir, cambiar o borrar, Salud queda
// igual que GymTrack (proteína, calorías, carbohidratos y grasa). Lo que ya se
// mandó queda en un archivo del teléfono; si algo falla, se reintenta al
// próximo cambio o al volver a la app.
import Foundation
import GymTrackCore
import HealthKit

@MainActor
final class HealthFood: ObservableObject {
    static let shared = HealthFood()
    private static let key = "saludComida"

    // El interruptor de Ajustes. Solo de este teléfono.
    @Published var enabled = Local.bool(HealthFood.key, true) {
        didSet {
            guard enabled != oldValue else { return }
            Local.d.set(enabled, forKey: Self.key)
            note = nil
            guard enabled, let user = FoodStore.shared.user else { return }
            // Al volver a prenderlo sigue desde hoy.
            var l = ledger(user)
            if l.since != nil { l.since = Dates.iso(); write(l, user) }
            sync(ask: true)
        }
    }
    // Problema en una línea (sin permiso, error), o nil.
    @Published private(set) var note: String?
    private var running = false
    private var again: Bool?                 // pedido que llegó mientras tanto (con su ask)

    private static let types: [Food.Nutrient: (id: HKQuantityTypeIdentifier, unit: HKUnit)] = [
        .protein: (.dietaryProtein, .gram()), .kcal: (.dietaryEnergyConsumed, .kilocalorie()),
        .carbs: (.dietaryCarbohydrates, .gram()), .fat: (.dietaryFatTotal, .gram()),
    ]
    private static func type(_ n: Food.Nutrient) -> HKQuantityType { HKQuantityType(types[n]!.id) }

    private static func file(_ user: String) -> String { "salud-comida-\(user).json" }
    private func ledger(_ user: String) -> Food.HealthLedger { Disk.read(Food.HealthLedger.self, Self.file(user)) ?? .init() }
    private func write(_ l: Food.HealthLedger, _ user: String) { Disk.write(l, Self.file(user)) }
    // Olvida lo mandado sin tocar Salud (la comida guardada se dañó y quedó vacía).
    static func forget(_ user: String) { Disk.remove(file(user)) }

    // ask: puede pedir el permiso (al guardar comida, no al abrir la app).
    func sync(ask: Bool = false) {
        guard enabled, HealthKitAccess.available, let user = FoodStore.shared.user else { return }
        if running { again = ask || again == true; return }
        running = true
        Task {
            await run(user, ask: ask)
            running = false
            if let a = again { again = nil; sync(ask: a) }
        }
    }

    private func run(_ user: String, ask: Bool) async {
        var l = ledger(user)
        do {
            if l.since == nil {
                guard ask else { return }
                try? await Task.sleep(nanoseconds: 700_000_000)              // que termine de cerrarse la ventana
                try await HealthKitAccess.request(write: Set(Food.Nutrient.allCases.map(Self.type)))
                l.since = Dates.iso()                                         // lo de antes de hoy no se manda
                write(l, user)
                if !allowed().isEmpty { Router.shared.say("Tu comida se anota sola en Salud") }
            }
            // Con otra cuenta, o la comida sin leer, la lista no es la de este registro:
            // compararla borraría de Salud lo que sí se comió.
            guard enabled, FoodStore.shared.user == user, FoodStore.shared.readable else { return }
            let can = allowed()
            guard !can.isEmpty else { note = HealthKitAccess.deniedText; return }
            let plan = Food.healthPlan(FoodStore.shared.log, l, allowed: can)
            for (n, points) in Dictionary(grouping: plan.delete, by: \.nutrient) {
                try await HealthKitAccess.delete(Self.type(n), syncIds: points.map(\.syncId))
                points.forEach { l.sent[$0.key] = nil }
                write(l, user)
            }
            try await HealthKitAccess.save(plan.save.map(Self.sample))
            plan.save.forEach { l.sent[$0.key] = $0 }
            if !plan.save.isEmpty { write(l, user) }
            note = nil
        } catch {
            note = "No se pudo anotar en Salud: \(error.localizedDescription)"
        }
    }
    private func allowed() -> Set<Food.Nutrient> { Set(Food.Nutrient.allCases.filter { HealthKitAccess.canWrite(Self.type($0)) }) }
    private static func sample(_ p: Food.HealthPoint) -> HKQuantitySample {
        var meta = HealthKitAccess.metadata(syncId: p.syncId)
        if !p.name.isEmpty { meta[HKMetadataKeyFoodType] = p.name }
        let at = min(p.when, Date())
        return HKQuantitySample(type: type(p.nutrient), quantity: HKQuantity(unit: types[p.nutrient]!.unit, doubleValue: p.value), start: at, end: at, metadata: meta)
    }
}
