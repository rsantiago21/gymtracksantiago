// Copia de seguridad de lo que vive solo en el teléfono: fotos de progreso y
// comida (con metas y escaneos). Es el mismo .zip que arma la web
// (js/features/backup.js): datos.json y fotos/AAAA-MM-DD-pose.jpg.
// Recuperar solo agrega lo que falta: nunca borra ni reemplaza.
import Foundation

public enum Backup {
    private struct File: Codable { var app: String; var version: Int; var created: String?; var food: Food.Log }

    public static func make(food: Food.Log, photos: [(name: String, data: Data)], now: Date = Date()) throws -> Data {
        let json = try JSONEncoder().encode(File(app: "GymTrack", version: 1, created: Dates.isoString(now), food: food))
        return Zip.pack([(name: "datos.json", data: json)] + photos.map { (name: "fotos/\($0.name)", data: $0.data) }, now: now)
    }
    public static func fileName(_ now: Date = Date()) -> String { "GymTrack copia \(Dates.iso(now)).zip" }

    public struct Contents {
        public let food: Food.Log
        public let photos: [String]        // "2026-12-30-frente.jpg"
        private let zip: Zip.Reader, root: String
        public init(_ data: Data) throws {
            let other = APIText("Este archivo no es una copia de GymTrack.")
            zip = try Zip.Reader(data)
            let names = zip.names.filter { !$0.hasPrefix("__MACOSX") }
            // Si se volvió a comprimir a mano, todo queda dentro de una carpeta.
            guard let main = names.first(where: { $0 == "datos.json" || $0.hasSuffix("/datos.json") }) else { throw other }
            let prefix = String(main.dropLast("datos.json".count))
            root = prefix
            guard let f = try? JSONDecoder().decode(File.self, from: zip.data(main)), f.app == "GymTrack" else { throw other }
            guard f.version <= 1 else { throw APIText("Esta copia es de una versión más nueva de la app. Actualizá GymTrack y probá de nuevo.") }
            food = f.food
            photos = names.filter { $0.hasPrefix(prefix + "fotos/") }.map { String($0.dropFirst(prefix.count + 6)) }.filter { PhotoLog.parse($0) != nil }
        }
        public func photo(_ name: String) throws -> Data { try zip.data("\(root)fotos/\(name)") }
    }

    public struct Merged: Hashable, Sendable {
        public var foods: Int, others: Int
        public init(foods: Int = 0, others: Int = 0) { self.foods = foods; self.others = others }
    }
    public static func merge(_ new: Food.Log, into log: inout Food.Log) -> Merged {
        func missing<T: Identifiable>(_ a: [T], _ b: [T]) -> [T] where T.ID == String {
            var have = Set(a.map(\.id))
            return b.filter { have.insert($0.id).inserted }
        }
        let e = missing(log.entries, new.entries), s = missing(log.saved, new.saved), f = missing(log.foods, new.foods), k = missing(log.scans, new.scans)
        log.entries += e; log.saved += s; log.foods += f; log.scans += k
        if log.goals == Food.Goals() { log.goals = new.goals }
        if log.targets == Food.TargetSettings() { log.targets = new.targets }
        if log.plan == nil { log.plan = new.plan }
        return Merged(foods: e.count, others: s.count + f.count + k.count)
    }

    private static func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }
    public static func madeText(photos: Int, foods: Int) -> String { "Copia con \(count(photos, "foto", "fotos")) y \(count(foods, "alimento anotado", "alimentos anotados"))." }
    public static func restoredText(photos: Int, failed: Int, _ m: Merged) -> String {
        let bits = [photos > 0 ? count(photos, "foto", "fotos") : nil, m.foods > 0 ? count(m.foods, "alimento anotado", "alimentos anotados") : nil,
                    m.others > 0 ? count(m.others, "comida guardada, producto o escaneo", "comidas guardadas, productos y escaneos") : nil].compactMap { $0 }
        let text = bits.isEmpty ? "Ya tenías todo lo de esta copia." : "Listo, se recuperó: \(bits.joined(separator: ", ")). Lo que ya tenías quedó igual."
        return failed > 0 ? "\(text) No se pudieron guardar \(count(failed, "foto", "fotos")): puede faltar espacio." : text
    }
}
