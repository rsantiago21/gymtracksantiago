// Textos de Apnea que salen de los tiempos reales.
import Foundation

public enum ApneaTexts {
    public static let safetyTitle = "Solo en seco."
    public static let safety = "Sentado o acostado, en un lugar seguro. Nunca en el agua ni solo cerca del agua: el desmayo por falta de aire llega sin aviso. Si te mareas o sientes hormigueo, para y respira normal."

    public static let warmUp = "Las apneas suaves no llenan el cuerpo de oxígeno: respirando normal ya está casi lleno. Te acostumbran al CO2 y te ayudan a relajarte. Nunca respirés rápido ni profundo antes: quita las ganas de respirar y podés desmayarte sin aviso. Una prueba por semana como máximo."
    public static let recordTitle = "En seco, acostado y con alguien cerca."
    public static let recordSafety = "Respirá normal, nunca rápido ni profundo."

    // Lo encendido, en una línea: "10 s antes · a la mitad".
    public static func cues(_ p: ApneaPrefs) -> String {
        var on: [String] = []
        if p.cueBefore > 0 { on.append("\(p.cueBefore) s antes") }
        if p.cueHalf { on.append("a la mitad") }
        if p.cueLeft > 0 { on.append("\(p.cueLeft) s al final") }
        if !p.cueMarks.isEmpty { on.append(p.cueMarks.map { Apnea.time($0) }.joined(separator: ", ")) }
        return on.isEmpty ? "Solo al cambiar de fase" : on.joined(separator: " · ")
    }
    // Relajación: inhalar 4 s y soltar en 6, sin forzar.
    public static func breathGuide(_ sec: Double) -> String {
        sec.truncatingRemainder(dividingBy: 10) < 4 ? "Inhalá suave" : "Soltá despacio"
    }

    public static func trains(_ t: ApneaType) -> String {
        t == .co2 ? "Entrena aguantar las ganas de respirar." : "Entrena aguantar con menos oxígeno."
    }
    public static func purpose(_ t: ApneaType) -> String {
        t == .co2 ? "Para las ganas de respirar." : "Para aguantar con menos oxígeno."
    }

    // De dónde salen los tiempos, con los ajustes y el récord reales.
    public static func how(_ type: ApneaType, record: Double?, prefs p: ApneaPrefs) -> String {
        let ofRec = record.map { "de tu récord de \(Apnea.time($0))" } ?? "de tu récord"
        let rounds = Apnea.table(type, record: record ?? 60, prefs: p)
        guard let a = rounds.first, let z = rounds.last else { return "" }
        if type == .co2 {
            let hold = record != nil ? "\(Apnea.time(a.hold)), el \(p.co2Pct)\u{00a0}% \(ofRec)," : "el \(p.co2Pct)\u{00a0}% \(ofRec)"
            return a.breathe == z.breathe
                ? "Aguantás siempre \(hold) y respirás \(Apnea.time(a.breathe)) entre apneas."
                : "Aguantás siempre \(hold) y respirás cada vez menos: de \(Apnea.time(a.breathe)) a \(Apnea.time(z.breathe))."
        }
        if p.o2StartPct == p.o2MaxPct {
            return "Respirás siempre \(Apnea.time(p.o2Breath)) y aguantás \(record != nil ? "\(Apnea.time(a.hold)), " : "")el \(p.o2MaxPct)\u{00a0}% \(ofRec)."
        }
        let range = record != nil ? "de \(Apnea.time(a.hold)) (\(p.o2StartPct)\u{00a0}%) a \(Apnea.time(z.hold)) (\(p.o2MaxPct)\u{00a0}%)" : "del \(p.o2StartPct)\u{00a0}% al \(p.o2MaxPct)\u{00a0}%"
        return "Respirás siempre \(Apnea.time(p.o2Breath)) y aguantás cada vez más: \(range) \(ofRec)."
    }

    // La diferencia entre las dos, en una línea.
    public static func difference(_ type: ApneaType, record: Double?, prefs: ApneaPrefs) -> String {
        let rounds = Apnea.table(type, record: record ?? 180, prefs: prefs)
        guard let a = rounds.first, let z = rounds.last else { return "" }
        if type == .co2 && z.breathe < a.breathe { return "Aguantás igual, descansás menos." }
        if type == .o2 && z.hold > a.hold { return "Descansás igual, aguantás más." }
        return "Aguantás y descansás igual."
    }
    // "8 rondas · 21:00"
    public static func meta(_ rounds: [ApneaRound], relax: Int) -> String { "\(rounds.count) rondas · \(Apnea.time(Apnea.total(rounds, relax: relax)))" }
}

// Lo que toca según los días elegidos: hoy, ya hecha, o la próxima.
public struct ApneaToday: Hashable, Sendable {
    public enum State: Sendable { case today, done, next }
    public var state: State
    public var type: ApneaType
    public var title: String, sub: String
    public var when: String

    // nil si falta el récord o no hay días elegidos.
    public init?(_ data: ApneaData, now: Date = Date()) {
        guard let rec = data.currentRecord(now: now), let st = ApneaPlanStatus(data, now: now) else { return nil }
        when = st.nextWhen
        if let d = st.done {
            state = .done; type = d; title = "Hecha hoy: \(d.label)"; sub = "Próxima: \(when) · \(st.next.type.label)"
            return
        }
        type = st.today ?? st.next.type
        let meta = ApneaTexts.meta(Apnea.table(type, record: rec.sec, prefs: data.prefs), relax: data.prefs.relaxSec)
        state = st.today != nil ? .today : .next
        title = state == .today ? "Hoy toca: \(type.label)" : "Próxima: \(type.label)"
        sub = state == .today ? meta : "\(when) · \(meta)"
    }
}
