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
    public var relaxSec = 120              // relajación antes de la tabla; 0 = sin ella
    public var warmHolds = 2               // apneas suaves antes de la apnea máxima (0 a 3)
    public var finalSec = 240              // descanso antes de la apnea máxima, si hubo apneas suaves
    // Avisos (ver Apnea.cues). Los de segundos: 0 = no.
    public var cueBefore = 10              // antes de aguantar
    public var cueHalf = true              // a la mitad de la apnea; en el récord, a la mitad del récord
    public var cueLeft = 0                 // antes de respirar
    public var cueEvery = 0                // en las tablas, cada tantos segundos de apnea
    public var cueTicks = true             // los últimos 3 segundos de cada fase
    public var cueMinute = true            // cada minuto en la apnea máxima
    public var cueBest = false             // al pasar el récord
    public var cueMarks: [Int] = []        // los suyos: segundos desde que empieza la apnea
    public static let maxPct = 85, maxMarks = 5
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
        relaxSec = n("relaxSec", d.relaxSec, 0, 600)
        warmHolds = n("warmHolds", d.warmHolds, 0, 3)
        finalSec = n("finalSec", d.finalSec, 60, 600)
        // Menos de 5 s se confunde con los tics del final.
        func cue(_ key: String, _ def: Int, _ top: Int) -> Int { let v = n(key, def, 0, top); return v > 0 ? max(5, v) : 0 }
        cueBefore = cue("cueBefore", d.cueBefore, 60)
        cueHalf = o["cueHalf"] != .bool(false)
        cueLeft = cue("cueLeft", d.cueLeft, 60)
        cueEvery = cue("cueEvery", d.cueEvery, 120)
        cueTicks = o["cueTicks"] != .bool(false)
        cueMinute = o["cueMinute"] != .bool(false)
        cueBest = o["cueBest"] == .bool(true)
        let marks = (o["cueMarks"]?.array ?? []).compactMap { v -> Int? in
            guard case .number(let x) = v, x.isFinite else { return nil }
            return Int(min(900, max(5, jsRound(x))))
        }
        cueMarks = Array(Set(marks).sorted().prefix(Self.maxMarks))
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
    // prep: respirar tranquilo antes de la tabla o de una apnea del récord. open: aguantar sin límite.
    public enum Kind: String, Codable, Sendable { case breathe, hold, prep, open }
    public var kind: Kind
    public var sec: Int
    public var round: Int
    public init(_ kind: Kind, _ sec: Int, round: Int = 0) { self.kind = kind; self.sec = sec; self.round = round }
    public var isHold: Bool { kind == .hold || kind == .open }
}

public struct ApneaCue: Hashable, Sendable {
    // before: antes de aguantar. left: antes de respirar. mark: los suyos. best: pasó el récord.
    public enum Kind: String, Sendable { case hold, breathe, before, half, left, mark, every, best, tick, end }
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
    // Relajarse, y respirar → aguantar, ronda por ronda.
    public static func phases(_ rounds: [ApneaRound], relax: Int = 0) -> [ApneaPhase] {
        (relax > 0 ? [ApneaPhase(.prep, relax)] : []) + rounds.enumerated().flatMap { [ApneaPhase(.breathe, $1.breathe, round: $0), ApneaPhase(.hold, $1.hold, round: $0)] }
    }
    public static func total(_ rounds: [ApneaRound], relax: Int = 0) -> Int { rounds.reduce(relax) { $0 + $1.breathe + $1.hold } }

    // Preparación del récord: respirar tranquilo, apneas suaves (cada una más
    // larga, nunca más del 60 % del récord) y un descanso largo. Las apneas
    // suaves acostumbran al CO2; no "llenan" de oxígeno. Entre apneas, por lo
    // menos el doble de lo que se aguantó. Igual que recordPhases en la web.
    public static func recordPhases(_ record: Double, prefs: ApneaPrefs = ApneaPrefs()) -> [ApneaPhase] {
        let p = prefs.normalized, pb = record > 0 ? record : 60
        let pct: [[Double]] = [[], [50], [35, 55], [30, 45, 60]]
        let holds = pct[p.warmHolds].map { round5(pb * $0 / 100) }
        var out: [ApneaPhase] = []
        for (i, sec) in holds.enumerated() {
            out.append(ApneaPhase(.prep, i > 0 ? max(180, 2 * holds[i - 1]) : p.prepSec, round: i))
            out.append(ApneaPhase(.hold, sec, round: i))
        }
        out.append(ApneaPhase(.prep, holds.last.map { max(p.finalSec, 2 * $0) } ?? p.prepSec, round: holds.count))
        out.append(ApneaPhase(.open, 0, round: holds.count))
        return out
    }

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
    // de la primera fase. record: para la mitad y el paso del récord en la apnea
    // máxima. Igual que cueTimes en la web.
    public static func cues(_ phases: [ApneaPhase], offset: Double = 0, prefs: ApneaPrefs = ApneaPrefs(),
                            record: Double = 0, maxSeconds: Double = 50 * 60) -> [ApneaCue] {
        let p = prefs.normalized, pb = jsRound(record)
        var out: [ApneaCue] = []
        var t = -offset
        for (i, ph) in phases.enumerated() {
            let sec = Double(ph.sec), open = ph.kind == .open, start = t
            func add(_ at: Double, _ kind: ApneaCue.Kind) { out.append(ApneaCue(at: start + at, kind: kind)) }
            if i > 0 || offset == 0 { add(0, ph.isHold ? .hold : .breathe) }
            if ph.isHold {
                // Dos avisos casi juntos confunden: queda el más importante (el primero).
                var taken: [Double] = []
                func extra(_ at: Double, _ kind: ApneaCue.Kind) {
                    guard at >= 5, at <= (open ? maxSeconds : sec - 4), !taken.contains(where: { abs($0 - at) < 2 }) else { return }
                    taken.append(at)
                    add(at, kind)
                }
                if !open, p.cueLeft > 0, ph.sec >= p.cueLeft + 10 { extra(sec - Double(p.cueLeft), .left) }
                if open, p.cueBest, pb > 0 { extra(pb, .best) }
                let whole = open ? pb : sec
                if p.cueHalf, whole >= 20 { extra(whole / 2, .half) }
                for m in p.cueMarks { extra(Double(m), .mark) }
                let step = Double(open ? (p.cueMinute ? 60 : 0) : p.cueEvery)
                if step > 0 { for m in stride(from: step, through: open ? maxSeconds : sec, by: step) { extra(m, .every) } }
            } else if p.cueBefore > 0, ph.sec >= p.cueBefore + 5, i + 1 < phases.count, phases[i + 1].isHold {
                add(sec - Double(p.cueBefore), .before)
            }
            if !open, p.cueTicks { for k in [3, 2, 1] where ph.sec > k { add(sec - Double(k), .tick) } }
            t += sec
        }
        if let last = phases.last, last.kind != .open { out.append(ApneaCue(at: t, kind: .end)) }
        // Por hora; si empatan, como se agregaron.
        return out.enumerated().filter { $1.at >= 0 }
            .sorted { $0.element.at == $1.element.at ? $0.offset < $1.offset : $0.element.at < $1.element.at }.map(\.element)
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
