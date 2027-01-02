// Modo de prueba: la app abre con datos de mentira, sin cuenta y sin internet.
// Solo lo usa el iPhone simulado (ci/capturas.sh).
import Foundation
import GymTrackCore

enum Demo {
    static let on = ProcessInfo.processInfo.environment["GYMTRACK_DEMO"] == "1"
    // Pantalla que pide la prueba: "inicio", "ajustes", "rutas-detalle"...
    static let screen = ProcessInfo.processInfo.environment["GYMTRACK_PANTALLA"] ?? ""
    // Con GYMTRACK_GPS=1 la ruta usa el GPS simulado de la Mac, no puntos inventados.
    static let fakeRoute = on && ProcessInfo.processInfo.environment["GYMTRACK_GPS"] != "1"
    // Con GYMTRACK_PERMISOS=1 pide los permisos al abrir, como en el iPhone de verdad.
    static let asks = !on || ProcessInfo.processInfo.environment["GYMTRACK_PERMISOS"] == "1"
    // Con GYMTRACK_AVISOS=1 los avisos son de verdad: el almuerzo (ya anotado) en 1 minuto y la merienda en 2.
    static let notices = !on || ProcessInfo.processInfo.environment["GYMTRACK_AVISOS"] == "1"
    static func reminders() -> Food.Reminders {
        var r = Food.Reminders()
        r.on = screen == "comida-recordatorios"
        guard notices else { return r }
        let c = Dates.calendar.dateComponents([.hour, .minute], from: Date()), now = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        r.times = ["almuerzo": (now + 1) % 1440, "merienda": (now + 2) % 1440]
        return r
    }
    static func database() -> Database { DemoData.database() }
    static func settings() -> JSON {
        var s = DemoData.settings()
        if let t = ProcessInfo.processInfo.environment["GYMTRACK_TEMA"] { s["theme"] = .string(t) }
        return s
    }
}
