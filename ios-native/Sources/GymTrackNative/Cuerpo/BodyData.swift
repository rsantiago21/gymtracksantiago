// Cuentas del cuerpo ya hechas, una sola vez por cambio de datos.
//   BodyData.shared.weekSets          // series por zona, últimos 7 días
//   BodyData.shared.heat.shares(ex)   // reparto de un ejercicio
import Foundation
import GymTrackCore

@MainActor
final class BodyData {
    static let shared = BodyData()
    private var version = -1
    private var _heat: Heat?
    private var _week: [String: Double]?
    private func check() {
        guard version != Store.shared.version || _heat == nil else { return }
        version = Store.shared.version
        _heat = Heat(Store.shared.db, settings: Store.shared.settings); _week = nil
    }
    var heat: Heat { check(); return _heat! }
    var weekSets: [String: Double] {
        check()
        if let w = _week { return w }
        let w = heat.sets(Store.shared.db.workouts, days: 7)
        _week = w
        return w
    }
}

extension Store {
    // Nombre corto de un ejercicio para mostrar.
    func name(_ ex: Exercise) -> String { settings.displayName(ex) }
    func name(_ b: WorkoutBlock) -> String { (index.byId[b.exerciseId ?? -1] ?? index.find(b.name)).map(name) ?? b.name }
}
