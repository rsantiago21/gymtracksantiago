// Récords, tablas hechas y ajustes de apnea: settings["apnea"], con la misma
// forma que la web (js/features/apnea/data.js). Cada registro guarda el JSON
// original, así no se pierde ningún dato que esta versión no conozca.
import Foundation

public struct ApneaRecord: Hashable, Identifiable, Sendable {
    public var raw: JSON
    public init(raw: JSON) { self.raw = raw }
    public init(sec: Double, contraction: Double? = nil, manual: Bool = false, date: Date = Date(), id: String = ApneaData.newId()) {
        raw = .object(["id": .string(id), "date": .string(Dates.isoString(date)), "sec": .number(jsRound(sec)),
                       "contraction": contraction.map { .number(jsRound($0)) } ?? .null, "manual": .bool(manual)])
    }
    public var id: String { raw["id"].string ?? "" }
    public var date: Date? { raw["date"].string.flatMap(Dates.parse) }
    public var sec: Double { raw["sec"].number ?? 0 }
    public var contraction: Double? { raw["contraction"].number }
    public var manual: Bool { raw["manual"].bool ?? false }
}

public struct ApneaResult: Codable, Hashable, Sendable {
    public var breathe: Int, hold: Int, held: Int
    public var full: Bool
    public init(breathe: Int, hold: Int, held: Int = 0, full: Bool = false) {
        self.breathe = breathe; self.hold = hold; self.held = held; self.full = full
    }
    init(json j: JSON) {
        self.init(breathe: j["breathe"].int ?? 0, hold: j["hold"].int ?? 0, held: j["held"].int ?? 0, full: j["full"].bool ?? false)
    }
}

public struct ApneaSession: Hashable, Identifiable, Sendable {
    public var raw: JSON
    public init(raw: JSON) { self.raw = raw }
    public init(type: ApneaType, record: Double, rounds: [ApneaResult], stopped: Bool, date: Date = Date(), id: String = ApneaData.newId()) {
        raw = ["id": .string(id), "date": .string(Dates.isoString(date)), "type": .string(type.rawValue), "pb": .number(jsRound(record)),
               "rounds": .from(rounds), "completed": .bool(rounds.allSatisfy(\.full)), "stopped": .bool(stopped)]
    }
    public var id: String { raw["id"].string ?? "" }
    public var date: Date? { raw["date"].string.flatMap(Dates.parse) }
    public var table: ApneaType? { raw["type"].string.flatMap(ApneaType.init) }
    public var record: Double { raw["pb"].number ?? 0 }
    public var rounds: [ApneaResult] { (raw["rounds"].array ?? []).map(ApneaResult.init) }
    public var completed: Bool { raw["completed"].bool ?? false }
    public var stopped: Bool { raw["stopped"].bool ?? false }
    public var fullRounds: Int { rounds.filter(\.full).count }
    public var longest: Int { rounds.map(\.held).max() ?? 0 }
}

public struct ApneaData: Hashable, Sendable {
    public static let maxItems = 400
    public var prefs = ApneaPrefs()
    public var plan = ApneaPlan()
    public var records: [ApneaRecord] = []          // del más viejo al más nuevo
    public var sessions: [ApneaSession] = []
    public var deleted: [String] = []               // ids borrados: no vuelven desde otra copia

    public init() {}
    public init(json: JSON) { self = ApneaData.merge(account: json, phone: .null) }
    public var json: JSON {
        ["prefs": prefs.json, "plan": plan.json, "records": .array(records.map(\.raw)), "sessions": .array(sessions.map(\.raw)),
         "deleted": .array(deleted.map(JSON.string))]
    }

    // Junta la copia de la cuenta y la del teléfono por id, sin perder nada de
    // ninguna. En ajustes gana el teléfono; en los días, el último cambio.
    public static func merge(account a: JSON, phone p: JSON) -> ApneaData {
        var d = ApneaData()
        d.prefs = ApneaPrefs(json: .object((a["prefs"].object ?? [:]).merging(p["prefs"].object ?? [:]) { $1 }))
        d.plan = p["plan"].isNull ? ApneaPlan(json: a["plan"]) : .newest(ApneaPlan(json: a["plan"]), ApneaPlan(json: p["plan"]))
        var seen = Set<String>()
        let gone = ((a["deleted"].array ?? []) + (p["deleted"].array ?? [])).compactMap(\.string).filter { seen.insert($0).inserted }
        d.records = byId(a["records"], p["records"], seen).map(ApneaRecord.init)
        d.sessions = byId(a["sessions"], p["sessions"], seen).map(ApneaSession.init)
        d.deleted = Array(gone.suffix(maxItems))
        return d
    }
    // Al subir: lo mismo, pero los ajustes de las tablas que el teléfono no
    // tocó desde la última copia vista (base) quedan como estén en la cuenta.
    public static func upload(base: JSON, account: JSON, phone: JSON) -> JSON {
        var d = merge(account: account, phone: phone)
        if ApneaPrefs(json: base["prefs"]) == ApneaPrefs(json: phone["prefs"]), account["prefs"].object != nil {
            d.prefs = ApneaPrefs(json: account["prefs"])
        }
        return d.json
    }

    private static func byId(_ a: JSON, _ b: JSON, _ deleted: Set<String>) -> [JSON] {
        var at: [String: Int] = [:], out: [JSON] = []
        for x in (a.array ?? []) + (b.array ?? []) {
            guard let o = x.object, let id = x["id"].string, !id.isEmpty, !deleted.contains(id) else { continue }
            if let i = at[id] { out[i] = .object((out[i].object ?? [:]).merging(o) { $1 }) } else { at[id] = out.count; out.append(x) }
        }
        let dated = out.enumerated().map { ($0, $1["date"].string.flatMap(Dates.parse) ?? .distantPast, $1) }
        return dated.sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 < $1.1 }.suffix(maxItems).map(\.2)
    }

    public static func newId() -> String {
        let chars = Array("0123456789abcdefghijklmnopqrstuvwxyz")
        return "ap_" + String(Int(Date().timeIntervalSince1970 * 1000), radix: 36) + String((0..<5).map { _ in chars.randomElement()! })
    }

    // Cambios. Un registro que ya estaba se reemplaza (reintentar no duplica).
    public mutating func add(_ r: ApneaRecord) { records.removeAll { $0.id == r.id }; records.append(r) }
    public mutating func add(_ s: ApneaSession) { sessions.removeAll { $0.id == s.id }; sessions.append(s) }
    public mutating func remove(_ ids: Set<String>) {
        records.removeAll { ids.contains($0.id) }
        sessions.removeAll { ids.contains($0.id) }
        deleted += ids.subtracting(deleted).sorted()
    }

    // Récord que usan las tablas: el mejor de los últimos 60 días, o el último
    // si no hay ninguno reciente.
    public func currentRecord(now: Date = Date()) -> ApneaRecord? {
        let since = now.addingTimeInterval(-60 * 86400)
        let recent = records.filter { ($0.date ?? .distantPast) >= since }
        return Self.best(recent.isEmpty ? Array(records.suffix(1)) : recent)
    }
    public var bestRecord: ApneaRecord? { Self.best(records) }
    private static func best(_ list: [ApneaRecord]) -> ApneaRecord? {
        list.reduce(nil) { b, r in b.map { r.sec > $0.sec ? r : $0 } ?? r }
    }

    public var finishedTables: [ApneaSession] { sessions.filter { $0.table != nil && !$0.stopped } }
    // La tabla que sigue, haya días elegidos o no.
    public var nextTable: ApneaType { finishedTables.last?.table?.other ?? .co2 }
}
