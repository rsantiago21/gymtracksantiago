// La carpeta que comparten la app y los widgets (App Group). Con el Apple ID
// gratis, xtool le cambia el nombre al grupo al firmar
// (group.XTL-XXXX.com.rsantiago21.gymtrack.nativo): por eso se busca acá, en el
// permiso que trae la app instalada, y no va escrito fijo.
import Foundation
import GymTrackCore

public enum WidgetFile {
    static let group = "group.com.rsantiago21.gymtrack.nativo"

    public static let folder: URL? = {
        for id in signed() + [fromBundle(), group].compactMap({ $0 }) {
            if let u = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) { return u }
        }
        return nil
    }()
    // Los grupos del permiso con que se firmó. En el simulador no hay.
    private static func signed() -> [String] {
        guard let u = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"), let d = try? Data(contentsOf: u),
              let a = d.range(of: Data("<plist".utf8)), let b = d.range(of: Data("</plist>".utf8)), a.lowerBound < b.upperBound,
              let p = try? PropertyListSerialization.propertyList(from: d[a.lowerBound..<b.upperBound], format: nil) as? [String: Any],
              let e = p["Entitlements"] as? [String: Any] else { return [] }
        return e["com.apple.security.application-groups"] as? [String] ?? []
    }
    // El mismo cambio que hace xtool con el ID de la app. El de la extensión lleva su nombre al final.
    private static func fromBundle() -> String? {
        guard var id = Bundle.main.bundleIdentifier else { return nil }
        if Bundle.main.bundleURL.pathExtension == "appex", let dot = id.lastIndex(of: ".") { id = String(id[..<dot]) }
        return "group." + id
    }

    private static var file: URL? { folder?.appendingPathComponent("widgets.json") }
    public static func read() -> WidgetSnapshot? {
        guard let f = file, let d = try? Data(contentsOf: f) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: d)
    }
    // Se tiene que poder leer con el teléfono bloqueado: hay widgets en esa pantalla.
    @discardableResult
    public static func write(_ s: WidgetSnapshot) -> Bool {
        guard let f = file, let d = try? JSONEncoder().encode(s) else { return false }
        return (try? d.write(to: f, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
    }
}
