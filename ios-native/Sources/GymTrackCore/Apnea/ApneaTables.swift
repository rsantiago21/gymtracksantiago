// Tablas de apnea (CO2 y O2) a partir del récord. Igual que
// js/features/apnea/tables.js y cueTimes de audio.js.
//  - CO2: la apnea es fija (50 % del récord) y la respiración baja de 2:00 a 0:15.
//  - O2: la respiración es fija (2:00) y la apnea sube del 40 % al 80 % del récord.
// Las apneas nunca pasan del 85 % del récord.
import Foundation

public enum ApneaType: String, Codable, Hashable, CaseIterable, Sendable {
    case co2, o2
    public var other: ApneaType { self == .co2 ? .o2 : .co2 }
    public var label: String { self == .co2 ? "Tabla CO2" : "Tabla O2" }
}

public struct ApneaPrefs: Codable, Hashable, Sendable {
    public var rounds = 8
    public var co2Pct = 50
    public var co2BreathStart = 120, co2BreathStep = 15, co2BreathMin = 15
    public var o2StartPct = 40, o2MaxPct = 80
    public var o2Breath = 120
    public var prepSec = 120
    public var voice = true
    public static let maxPct = 85
    public init() {}

    // normalizePrefs: cada número dentro de lo permitido.
    public init(json: JSON) {
        let o = json.object ?? [:], d = ApneaPrefs()
        func n(_ key: String, _ def: Int, _ a: Int, _ b: Int) -> Int {
            guard let v = o[key], let x = jsNumber(v), x.isFinite else { return def }
            return Int(min(Double(b), max(Double(a), jsRound(x))))
        }
        rounds = n("rounds", d.rounds, 3, 12)
        co2Pct = n("co2Pct", d.co2Pct, 20, Self.maxPct)
        co2BreathStart = n("co2BreathStart", d.co2BreathStart, 30, 300)
        co2BreathStep = n("co2BreathStep", d.co2BreathStep, 0, 60)
        co2BreathMin = n("co2BreathMin", d.co2BreathMin, 5, 120)
        o2StartPct = n("o2StartPct", d.o2StartPct, 20, Self.maxPct)
        o2MaxPct = n("o2MaxPct", d.o2MaxPct, 20, Self.maxPct)
        o2Breath = n("o2Breath", d.o2Breath, 30, 300)
        prepSec = n("prepSec", d.prepSec, 30, 300)
        voice = o["voice"] != .bool(false)
        if o2StartPct > o2MaxPct { o2StartPct = o2MaxPct }
    }
    public var json: JSON { .from(self) }
    public var normalized: ApneaPrefs { ApneaPrefs(json: json) }
}

public struct ApneaRound: Codable, Hashable, Sendable {
    public var breathe: Int, hold: Int
    public init(breathe: Int, hold: Int) { self.breathe = breathe; self.hold = hold }
}

public struct ApneaPhase: Codable, Hashable, Sendable {
    // prep: respirar antes del récord. open: aguantar sin límite.
    public enum Kind: String, Codable, Sendable { case breathe, hold, prep, open }
    public var kind: Kind
    public var sec: Int
    public var round: Int
    public init(_ kind: Kind, _ sec: Int, round: Int = 0) { self.kind = kind; self.sec = sec; self.round = round }
    public var isHold: Bool { kind == .hold || kind == .open }
}

public struct ApneaCue: Hashable, Sendable {
    public enum Kind: String, Sendable { case hold, breathe, ten, tick, minute, end }
    public var at: Double
    public var kind: Kind
}

public enum Apnea {
    static func round5(_ s: Double) -> Int { max(5, Int(jsRound(s / 5)) * 5) }

    public static func table(_ type: ApneaType, record: Double, prefs: ApneaPrefs = ApneaPrefs()) -> [ApneaRound] {
        guard record > 0 else { return [] }
        let p = prefs.normalized
        switch type {
        case .co2:
            let hold = round5(record * Double(p.co2Pct) / 100)
            return (0..<p.rounds).map { ApneaRound(breathe: max(p.co2BreathMin, p.co2BreathStart - $0 * p.co2BreathStep), hold: hold) }
        case .o2:
            let first = record * Double(p.o2StartPct) / 100, last = record * Double(p.o2MaxPct) / 100
            return (0..<p.rounds).map { i in
                let t = p.rounds == 1 ? 1 : Double(i) / Double(p.rounds - 1)
                return ApneaRound(breathe: p.o2Breath, hold: round5(first + (last - first) * t))
            }
        }
    }
    // Respirar → aguantar, ronda por ronda.
    public static func phases(_ rounds: [ApneaRound]) -> [ApneaPhase] {
        rounds.enumerated().flatMap { [ApneaPhase(.breathe, $1.breathe, round: $0), ApneaPhase(.hold, $1.hold, round: $0)] }
    }
    public static func total(_ rounds: [ApneaRound]) -> Int { rounds.reduce(0) { $0 + $1.breathe + $1.hold } }

    // Segundos → "3:05".
    public static func time(_ sec: Double) -> String {
        let s = sec.isFinite ? max(0, Int(jsRound(sec))) : 0
        return "\(s / 60):" + String(format: "%02d", s % 60)
    }
    public static func time(_ sec: Int) -> String { time(Double(sec)) }

    // Lo que dice la voz al terminar la prueba.
    public static func spoken(_ sec: Double) -> String {
        let s = max(0, Int(jsRound(sec))), m = s / 60, r = s % 60
        let seconds = "\(r) \(r == 1 ? "segundo" : "segundos")"
        if m == 0 { return seconds }
        return "\(m) \(m == 1 ? "minuto" : "minutos")" + (r == 0 ? "" : " \(seconds)")
    }

    // Cuándo suena cada aviso, en segundos desde ahora. offset: lo que ya pasó
    // de la primera fase.
    public static func cues(_ phases: [ApneaPhase], offset: Double = 0, maxSeconds: Double = 50 * 60) -> [ApneaCue] {
        var out: [ApneaCue] = []
        var t = -offset
        for (i, ph) in phases.enumerated() {
            let sec = Double(ph.sec), end = t + sec
            if i > 0 || offset == 0 {
                if ph.kind == .hold { out.append(ApneaCue(at: t, kind: .hold)) }
                if ph.kind == .breathe || ph.kind == .prep { out.append(ApneaCue(at: t, kind: .breathe)) }
            }
            if ph.kind == .open {
                for m in stride(from: 60.0, through: maxSeconds, by: 60) { out.append(ApneaCue(at: t + m, kind: .minute)) }
            } else {
                if (ph.kind == .breathe || ph.kind == .prep) && ph.sec >= 20 { out.append(ApneaCue(at: end - 10, kind: .ten)) }
                for k in [3, 2, 1] where ph.sec > k { out.append(ApneaCue(at: end - Double(k), kind: .tick)) }
            }
            t = end
        }
        if let last = phases.last, last.kind != .open { out.append(ApneaCue(at: t, kind: .end)) }
        return out.filter { $0.at >= 0 }
    }
}

// Math.round de JavaScript.
func jsRound(_ v: Double) -> Double { (v + 0.5).rounded(.down) }
// Number(v) de JavaScript (nil = NaN).
func jsNumber(_ v: JSON) -> Double? {
    switch v {
    case .null: return 0
    case .string(let s) where s.trimmingCharacters(in: .whitespaces).isEmpty: return 0
    default: return v.number
    }
}
