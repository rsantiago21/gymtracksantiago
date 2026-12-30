// Cuentas del cuerpo ya hechas, una sola vez por cambio de datos (o de día).
//   BodyData.shared.weekSets          // series por zona, últimos 7 días
//   BodyData.shared.heat.shares(ex)   // reparto de un ejercicio
//   BodyData.shared.strength / .recovery / .week / .streak / .goals
import Foundation
import GymTrackCore

@MainActor
final class BodyData {
    static let shared = BodyData()
    // Todo lo calculado con una versión de los datos. Se bota entero al cambiar.
    private struct Cache {
        let version: Int, day: String, heat: Heat
        var weekSets: [String: Double]?, weekHeat: [String: Double]?
        var strength: StrengthScore?, strengthHeat: [String: Double]?
        var recovery: (at: Date, value: [String: Recovery])?
        var zones: ZoneIndex?, week: WeekSummary?, recap: WeekRecap?, streak: Int?, sessions: Int?, goals: BodyGoals?
        var ranges: [Int: RangeStats] = [:]
    }
    private var cache: Cache?
    private var store: Store { .shared }

    private func check() {
        let day = Dates.iso()
        if let c = cache, c.version == store.version, c.day == day { return }
        cache = Cache(version: store.version, day: day, heat: Heat(store.db, settings: store.settings))
    }
    private func get<T>(_ key: WritableKeyPath<Cache, T?>, _ make: (Heat) -> T) -> T {
        check()
        if let v = cache![keyPath: key] { return v }
        let v = make(cache!.heat)
        cache![keyPath: key] = v
        return v
    }

    var heat: Heat { check(); return cache!.heat }
    var weekSets: [String: Double] { get(\.weekSets) { $0.sets(store.db.workouts, days: 7) } }
    // Lo mismo en 0...1, para pintar la silueta.
    var weekHeat: [String: Double] { get(\.weekHeat) { _ in Heat.normalize(weekSets) } }
    var strength: StrengthScore { get(\.strength) { StrengthScore.compute(store.db, settings: store.settings, heat: $0) } }
    var strengthHeat: [String: Double] { get(\.strengthHeat) { _ in strength.heat } }
    // Cambia con las horas: se rehace cada 10 minutos.
    var recovery: [String: Recovery] {
        check()
        if let r = cache!.recovery, Date().timeIntervalSince(r.at) < 600 { return r.value }
        let v = Recovery.compute(store.db.workouts, heat: cache!.heat)
        cache!.recovery = (Date(), v)
        return v
    }
    var zones: ZoneIndex { get(\.zones) { ZoneIndex(store.db.workouts, heat: $0) } }
    var week: WeekSummary { get(\.week) { _ in WeekSummary(store.db.workouts) } }
    var recap: WeekRecap { get(\.recap) { WeekRecap(store.db.workouts, heat: $0) } }
    var streak: Int { get(\.streak) { _ in WeekSummary.streak(store.db.workouts) } }
    var sessionsThisWeek: Int { get(\.sessions) { _ in WeekSummary.sessions(store.db.workouts) } }
    var goals: BodyGoals { get(\.goals) { _ in BodyGoals(store.db, units: store.units) } }
    func range(_ days: Int) -> RangeStats {
        check()
        if let r = cache!.ranges[days] { return r }
        let r = RangeStats(store.db, settings: store.settings, index: store.index, days: days)
        cache!.ranges[days] = r
        return r
    }
    // Ficha de un músculo.
    func card(_ zone: String) -> MuscleCard { MuscleCard(zone, totals: weekSets, strength: strength, recovery: recovery, index: zones) }
    // Ejercicios para elegir de una zona, o para filtrar una lista.
    func exercises(zone: String) -> MuscleExercises { MuscleExercises(zone, store.db, index: store.index) }
}

extension Store {
    // Nombre corto de un ejercicio para mostrar.
    func name(_ ex: Exercise) -> String { settings.displayName(ex) }
    func name(_ b: WorkoutBlock) -> String { (index.byId[b.exerciseId ?? -1] ?? index.find(b.name)).map(name) ?? b.name }
}
