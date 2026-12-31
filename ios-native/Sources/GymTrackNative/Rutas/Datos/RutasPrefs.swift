// Gustos de Rutas en este teléfono (la web también los guarda por aparato).
import Foundation
import GymTrackCore

@MainActor
final class RutasPrefs: ObservableObject {
    static let shared = RutasPrefs()
    private func get<T>(_ k: String, _ def: T) -> T { Local.d.object(forKey: "rutas." + k) as? T ?? def }
    private func put(_ k: String, _ v: Any) { objectWillChange.send(); Local.d.set(v, forKey: "rutas." + k) }

    // Ritmo (min/km) o velocidad (km/h), por deporte.
    func pace(_ s: Sport) -> Bool { get("ritmo." + s.rawValue, s.pace) }
    func setPace(_ s: Sport, _ on: Bool) { put("ritmo." + s.rawValue, on) }
    // El último deporte que se usó.
    var sport: Sport { get { Sport.of(get("deporte", "senderismo")) } set { put("deporte", newValue.rawValue) } }
    // Correr: la carrera elegida (se suelta al terminar), si es en pista y sus avisos.
    var runId: String? { get { let v = get("correr.carrera", ""); return v.isEmpty ? nil : v } set { put("correr.carrera", newValue ?? "") } }
    var runTrack: Bool { get { get("correr.pista", false) } set { put("correr.pista", newValue) } }
    var runLap: Int { get { get("correr.vuelta", 400) } set { put("correr.vuelta", newValue) } }
    var runAutoLap: Bool { get { get("correr.vueltasSolas", true) } set { put("correr.vueltasSolas", newValue) } }
    var runVoice: Bool { get { get("correr.voz", true) } set { put("correr.voz", newValue) } }
    var runKm: Bool { get { get("correr.km", true) } set { put("correr.km", newValue) } }
    // Avisar si me salgo a más de X metros durante Y segundos.
    var offMeters: Int { get { get("fueraMetros", 25) } set { put("fueraMetros", newValue) } }
    var offSeconds: Int { get { get("fueraSegundos", 10) } set { put("fueraSegundos", newValue) } }
    // Guardar cada ruta grabada como entrenamiento en Salud.
    var health: Bool { get { get("salud", true) } set { put("salud", newValue) } }
    // El crédito del satélite dentro del video plano. Apagado, va en la descripción al publicarlo.
    var videoCredit: Bool { get { get("creditoVideo", true) } set { put("creditoVideo", newValue) } }
    // Aviso con botón de Pausar, además del cuadro de la pantalla bloqueada.
    var buttonNotice: Bool { get { get("avisoBoton", false) } set { put("avisoBoton", newValue) } }
}
