// Con el Apple ID gratis la app dura 7 días instalada; el instalador de la
// computadora la renueva. Acá se avisa antes de que se venza.
import Foundation
import GymTrackCore

@MainActor
enum Firma {
    // Cuándo se vence, según el permiso que trae la app instalada. nil en el simulador.
    static let expires: Date? = {
        guard let u = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"), let d = try? Data(contentsOf: u),
              let a = d.range(of: Data("<plist".utf8)), let b = d.range(of: Data("</plist>".utf8)), a.lowerBound < b.upperBound,
              let p = try? PropertyListSerialization.propertyList(from: d[a.lowerBound..<b.upperBound], format: nil) as? [String: Any] else { return nil }
        return p["ExpirationDate"] as? Date
    }()
    static var text: String? { expires.map { "La instalación dura hasta el \(Dates.long($0)), \(Dates.hour($0)). Se renueva desde la computadora." } }

    private static var told: Date?
    // Al abrir y al volver: aviso en pantalla si faltan menos de 2 días, y uno con el teléfono un día antes.
    static func check() {
        guard let e = expires else { return }
        let left = e.timeIntervalSinceNow
        if left > 0, left < 2 * 86_400, !Intro.shared.playing, told.map({ Date().timeIntervalSince($0) > 6 * 3600 }) ?? true {
            told = Date()
            Router.shared.say("GymTrack se vence \(Dates.calendar.isDateInToday(e) ? "hoy" : "el \(Dates.weekDay(e))"). Renovala desde la computadora.")
        }
        let at = e.addingTimeInterval(-86_400)
        if at > Date() { Notices.shared.schedule(group: "firma", [.init(at: at, title: "GymTrack se vence mañana", body: "Abrí el instalador en la computadora para renovarla. Si ya la renovaste, no hace falta nada.")]) }
    }
}
