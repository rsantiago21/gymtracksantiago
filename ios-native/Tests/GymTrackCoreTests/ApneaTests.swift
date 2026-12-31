// Apnea contra la web: Datos/apnea-web.json sale de correr el JS de
// js/features/apnea con las mismas entradas.
import XCTest
@testable import GymTrackCore

final class ApneaTests: XCTestCase {
    private static let web: JSON = {
        let url = Bundle.module.url(forResource: "apnea-web", withExtension: "json", subdirectory: "Datos")!
        return try! JSONDecoder().decode(JSON.self, from: Data(contentsOf: url))
    }()
    private var web: JSON { Self.web }
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    override func setUp() { NSTimeZone.default = TimeZone(identifier: "UTC")! }
    override func tearDown() { NSTimeZone.resetSystemTimeZone() }

    func testPrefs() {
        for c in web["prefs"].array! { XCTAssertEqual(ApneaPrefs(json: c["in"]).json, c["out"], "\(c["in"])") }
    }
    func testTables() {
        for c in web["tables"].array! {
            let r = Apnea.table(ApneaType(rawValue: c["type"].string!)!, record: c["pb"].number!, prefs: ApneaPrefs(json: c["prefs"]))
            XCTAssertEqual(JSON.from(r), c["rounds"], "\(c["type"]) \(c["pb"]) \(c["prefs"])")
            XCTAssertEqual(Apnea.total(r), c["total"].int)
        }
    }
    func testTimes() {
        for c in web["times"].array! { XCTAssertEqual(Apnea.time(c["s"].number!), c["t"].string) }
        XCTAssertEqual(Apnea.spoken(119.6), "2 minutos")
        XCTAssertEqual(Apnea.spoken(61), "1 minuto 1 segundo")
        XCTAssertEqual(Apnea.spoken(45), "45 segundos")
    }
    func testCues() {
        for c in web["cues"].array! {
            let phases = c["phases"].array!.map { ApneaPhase(.init(rawValue: $0["kind"].string!)!, $0["sec"].int!, round: $0["round"].int ?? 0) }
            let got = Apnea.cues(phases, offset: c["offset"].number!, prefs: ApneaPrefs(json: c["prefs"]), record: c["pb"].number!).map { JSON.object(["at": .number($0.at), "type": .string($0.kind.rawValue)]) }
            XCTAssertEqual(.array(got), c["cues"])
        }
    }
    func testRecordPhases() {
        for c in web["record"].array! {
            XCTAssertEqual(JSON.from(Apnea.recordPhases(c["pb"].number!, prefs: ApneaPrefs(json: c["prefs"]))), c["phases"], "\(c["pb"]) \(c["prefs"])")
        }
    }
    func testPlan() {
        for (i, d) in web["spread"].array!.enumerated() { XCTAssertEqual(ApneaPlan.spread(i), d.array!.map { $0.string! }) }
        for c in web["plan"].array! {
            let data = ApneaData(json: c["data"]), st = ApneaPlanStatus(data, now: Dates.parse(c["now"].string!)!), w = c["status"]
            XCTAssertEqual(data.nextTable.rawValue, c["next"].string)
            XCTAssertEqual(st == nil, w.isNull)
            guard let st else { continue }
            XCTAssertEqual(st.today?.rawValue, w["today"].string, "\(c["now"]) \(c["data"]["plan"])")
            XCTAssertEqual(st.done?.rawValue, w["done"].string)
            XCTAssertEqual(st.next.type.rawValue, w["next"]["type"].string)
            XCTAssertEqual(st.next.inDays, w["next"]["inDays"].int)
            XCTAssertEqual(st.next.day, w["next"]["day"].string)
        }
    }
    func testMerge() {
        for c in web["merge"].array! {
            let d = ApneaData.merge(account: c["account"], phone: c["phone"])
            XCTAssertEqual(d.json, c["out"])
            XCTAssertEqual(d.bestRecord?.raw ?? .null, c["best"])
            XCTAssertEqual(ApneaData(json: d.json), d)                        // ida y vuelta
        }
    }

    // Una tabla hecha en la web mientras el teléfono estaba sin señal no se pierde al subir.
    func testUploadKeepsBoth() {
        var base = ApneaData(); base.add(ApneaRecord(sec: 100, date: t0, id: "r"))
        var web = base, phone = base
        web.add(ApneaSession(type: .co2, record: 100, rounds: [], stopped: false, date: t0, id: "web"))
        web.prefs.rounds = 5
        phone.add(ApneaSession(type: .o2, record: 100, rounds: [], stopped: false, date: t0.addingTimeInterval(60), id: "tel"))
        phone.remove(["r"])
        let up = ApneaData(json: ApneaData.upload(base: base.json, account: web.json, phone: phone.json))
        XCTAssertEqual(up.sessions.map(\.id), ["web", "tel"])
        XCTAssertEqual(up.records.count, 0)
        XCTAssertEqual(up.deleted, ["r"])
        XCTAssertEqual(up.prefs.rounds, 5)
        phone.prefs.rounds = 7
        XCTAssertEqual(ApneaData(json: ApneaData.upload(base: base.json, account: web.json, phone: phone.json)).prefs.rounds, 7)
    }
    func testSameShapeAsWeb() {
        let r = ApneaRecord(sec: 90.4, date: t0, id: "x").raw
        XCTAssertEqual(r.object?["contraction"], .null)                       // la clave va, con null
        XCTAssertEqual(Set(r.object!.keys), ["id", "date", "sec", "contraction", "manual"])
        XCTAssertEqual(r["date"], "2027-01-15T08:00:00.000Z")
        let s = ApneaSession(type: .co2, record: 90, rounds: [.init(breathe: 120, hold: 45, held: 45, full: true)], stopped: false, date: t0, id: "y").raw
        XCTAssertEqual(Set(s.object!.keys), ["id", "date", "type", "pb", "rounds", "completed", "stopped"])
        XCTAssertEqual(s["rounds"][0], ["breathe": 120, "hold": 45, "held": 45, "full": true])
        XCTAssertTrue(ApneaData.newId().hasPrefix("ap_"))
    }
    func testCurrentRecord() {
        var d = ApneaData()
        XCTAssertNil(d.currentRecord())
        d.add(ApneaRecord(sec: 200, date: t0.addingTimeInterval(-90 * 86400), id: "viejo"))
        XCTAssertEqual(d.currentRecord(now: t0)?.id, "viejo")
        d.add(ApneaRecord(sec: 120, date: t0.addingTimeInterval(-5 * 86400), id: "a"))
        d.add(ApneaRecord(sec: 110, date: t0.addingTimeInterval(-86400), id: "b"))
        XCTAssertEqual(d.currentRecord(now: t0)?.id, "a")
        XCTAssertEqual(d.bestRecord?.id, "viejo")
    }

    // ---------- La sesión ----------
    private let two = [ApneaRound(breathe: 30, hold: 20), ApneaRound(breathe: 15, hold: 20)]
    private func at(_ s: Double) -> Date { t0.addingTimeInterval(s) }

    // Prueba de récord con 30 s de respiración y sin apneas suaves.
    private func simple() -> ApneaRun {
        var p = ApneaPrefs(); p.prepSec = 30; p.warmHolds = 0
        return ApneaRun(recordTest: 0, prefs: p, now: t0)
    }

    func testRunSleepsAndWakes() {
        var r = ApneaRun(table: .co2, record: 40, rounds: two, now: t0)
        XCTAssertFalse(r.advance(at(29.9)))
        XCTAssertTrue(r.advance(at(55)))                                      // durmió 25 s: cae en la 2.ª respiración
        XCTAssertEqual(r.phase, ApneaPhase(.breathe, 15, round: 1))
        XCTAssertEqual(r.elapsed(at(55)), 5, accuracy: 0.001)
        XCTAssertEqual(r.phrase, "Respira. Última ronda")
        r.advance(at(500))                                                    // volvió mucho después
        XCTAssertEqual(r.endedAt, at(85))                                     // con la hora en que de verdad terminó
        XCTAssertEqual(r.session?.completed, true)
        XCTAssertEqual(r.session?.stopped, false)
        XCTAssertEqual(r.session?.date, at(85))
    }
    func testRunBreatheEarlyPauseStop() {
        var r = ApneaRun(table: .o2, record: 40, rounds: two, now: t0)
        XCTAssertFalse(r.breathed(at(10)))                                    // respirando no hace nada
        XCTAssertTrue(r.breathed(at(42.4)))                                   // aguantó 12,4 de 20
        XCTAssertEqual(r.results[0], ApneaResult(breathe: 30, hold: 20, held: 12, full: false))
        r.togglePause(at(47.4))
        XCTAssertFalse(r.advance(at(900)))
        XCTAssertEqual(r.elapsed(at(900)), 5, accuracy: 0.001)
        XCTAssertTrue(r.cues(at(900)).isEmpty)
        r.togglePause(at(1000))
        XCTAssertEqual(r.cues(at(1000)).last?.at.timeIntervalSince(at(1000)) ?? 0, 30, accuracy: 0.001)
        r.stop(at(1015))                                                      // 5 s de la última apnea
        XCTAssertEqual(r.results[1].held, 5)
        XCTAssertEqual(r.session?.stopped, true)
        XCTAssertEqual(r.session?.completed, false)
        let same = try! JSONDecoder().decode(ApneaRun.self, from: JSONEncoder().encode(r))
        XCTAssertEqual(same, r)
    }
    func testRunStoppedWithNothing() {
        var r = ApneaRun(table: .co2, record: 40, rounds: two, now: t0)
        r.stop(at(20))
        XCTAssertNil(r.session)
    }
    func testRecordRun() {
        var r = simple()
        XCTAssertEqual(r.cues(t0).first { $0.kind == .hold }?.at, at(30))
        r.markContraction(at(10)); XCTAssertNil(r.contraction)
        r.breathed(at(20))                                                    // saltar la preparación
        XCTAssertEqual(r.phase?.kind, .open)
        r.markContraction(at(80)); r.markContraction(at(90))
        r.breathed(at(125.4))
        XCTAssertEqual(r.newRecord?.sec, 105)
        XCTAssertEqual(r.newRecord?.contraction, 60)
        var short = simple()
        short.breathed(at(1)); short.breathed(at(4))
        XCTAssertNil(short.newRecord)
        var cut = simple()
        cut.breathed(at(1)); cut.stop(at(90))
        XCTAssertNil(cut.newRecord)
    }
    // Tocar "Saltar" o "Tuve que respirar" justo cuando la fase se acabó sola.
    func testLateTap() {
        var r = simple()
        XCTAssertTrue(r.breathed(at(30.05)))
        XCTAssertEqual(r.phase?.kind, .open)                                  // no termina la prueba con 0 s
        XCTAssertFalse(r.isOver)
        XCTAssertEqual(r.elapsed(at(40)), 10, accuracy: 0.001)
        var t = ApneaRun(table: .co2, record: 40, rounds: two, now: t0)
        t.advance(at(31))
        XCTAssertTrue(t.breathed(at(50.05)))
        XCTAssertEqual(t.results[0].full, true)
        XCTAssertEqual(t.phase, ApneaPhase(.breathe, 15, round: 1))
    }
    // Pantalla bloqueada: la fase, la que sigue y el fin, siempre con horas reales.
    func testLock() {
        var r = ApneaRun(table: .co2, record: 40, rounds: two, now: t0)       // respirar 30, aguantar 20, respirar 15, aguantar 20
        var l = r.lock(at(10))!
        XCTAssertEqual(l.step, .init(kind: .breathe, round: 0, start: t0, end: at(30)))
        XCTAssertEqual(l.next, .init(kind: .hold, round: 0, start: at(30), end: at(50)))
        XCTAssertEqual(l.end, at(85)); XCTAssertNil(l.pausedLeft)
        XCTAssertEqual(r.lock(at(25)), l)                                      // nada que mandar mientras no cambie
        // La fase que sigue, vista con la app dormida, es la misma que manda la app despierta.
        r.advance(at(31))
        XCTAssertEqual(r.lock(at(31))!.step, l.next)
        r.togglePause(at(40)); l = r.lock(at(60))!
        XCTAssertEqual(l.pausedLeft!, 10, accuracy: 0.001); XCTAssertNil(l.end)
        r.togglePause(at(100)); l = r.lock(at(100))!
        XCTAssertEqual(l.step.end, at(110)); XCTAssertEqual(l.end, at(145)); XCTAssertNil(l.pausedLeft)
        r.advance(at(130)); l = r.lock(at(130))!
        XCTAssertEqual(l.step.title, "Aguanta"); XCTAssertEqual(l.step.round, 1); XCTAssertNil(l.next)
        r.advance(at(150)); XCTAssertNil(r.lock(at(150)))
    }
    func testLockRecord() {
        var r = simple()
        var l = r.lock(t0)!
        XCTAssertEqual(l.step.title, "Respira tranquilo"); XCTAssertEqual(l.step.end, at(30)); XCTAssertNil(l.end)
        XCTAssertEqual(l.next, .init(kind: .open, round: 0, start: at(30), end: nil))
        r.advance(at(31)); l = r.lock(at(31))!
        XCTAssertEqual(l.step.start, at(30)); XCTAssertNil(l.step.end); XCTAssertNil(l.next)
        r.breathed(at(90)); XCTAssertNil(r.lock(at(90)))
    }
    // Relajarse antes de la tabla: se puede saltar y no cuenta como ronda.
    func testRelax() {
        var p = ApneaPrefs(); p.relaxSec = 60
        var r = ApneaRun(table: .co2, record: 40, rounds: two, prefs: p, now: t0)
        XCTAssertEqual(r.phase?.kind, .prep)
        XCTAssertEqual(r.phrase, "Relájate")
        XCTAssertEqual(r.roundText(.prep, round: 0), "Relajación")
        XCTAssertEqual(r.lock(at(5))!.end, at(145))
        XCTAssertFalse(r.cues(t0).contains { $0.kind == .before && $0.at < at(60) })      // después viene respirar, no aguantar
        XCTAssertTrue(r.breathed(at(10)))
        XCTAssertEqual(r.phase, ApneaPhase(.breathe, 30, round: 0))
        r.advance(at(95))
        XCTAssertEqual(r.session?.completed, true)
        XCTAssertEqual(r.session?.rounds.count, 2)
    }
    // La preparación del récord: las apneas suaves no son el récord ni una tabla.
    func testWarmUp() {
        var r = ApneaRun(recordTest: 142, prefs: ApneaPrefs(), now: t0)                   // 120, 50, 180, 80, 240, máxima
        r.advance(at(125))
        XCTAssertEqual(r.phrase, "Aguanta suave")
        XCTAssertEqual(r.roundText(.hold, round: 0), "Apnea suave 1 de 2")
        XCTAssertTrue(r.breathed(at(130)))                                    // respiró antes: sigue la preparación
        XCTAssertEqual(r.phase, ApneaPhase(.prep, 180, round: 1))
        XCTAssertNil(r.newRecord); XCTAssertNil(r.session)
        r.advance(at(130 + 180 + 80 + 240 + 1))
        XCTAssertEqual(r.phase?.kind, .open)
        XCTAssertEqual(r.phrase, "Aguanta. Tu máximo")
        r.breathed(at(630 + 150))
        XCTAssertEqual(r.newRecord?.sec, 150)
        XCTAssertNil(r.session)
    }
    func testNoticesFit() {
        for t in ApneaType.allCases {
            var p = ApneaPrefs(); p.rounds = 12; p.cueLeft = 10; p.cueEvery = 15; p.cueMarks = [20, 40, 80, 100, 130]
            let run = ApneaRun(table: t, record: 900, rounds: Apnea.table(t, record: 900, prefs: p), prefs: p, now: t0)
            let n = run.notices(t0)
            XCTAssertEqual(n.count, 60)
            XCTAssertEqual(n.filter { $0.kind == .hold }.count, 12)           // ninguna apnea se queda sin aviso
            XCTAssertEqual(n.last?.kind, .end)
            XCTAssertEqual(n.map(\.at), n.map(\.at).sorted())
        }
        let few = ApneaRun(table: .co2, record: 40, rounds: two, now: t0)
        XCTAssertEqual(few.notices(t0).count, few.cues(t0).filter { $0.kind != .tick }.count - 1)      // el de ahora mismo no va
    }
    // Una sesión guardada por la versión anterior se puede seguir.
    func testOldRunFile() throws {
        let r = ApneaRun(table: .co2, record: 40, rounds: two, now: t0)
        XCTAssertNil(r.prefs)
        var o = JSON.from(r).object!; o["prefs"] = nil
        let same = try JSONDecoder().decode(ApneaRun.self, from: JSONEncoder().encode(JSON.object(o)))
        XCTAssertEqual(same.phases, r.phases)
    }

    // ---------- Textos ----------
    func testTexts() {
        let p = ApneaPrefs()
        XCTAssertEqual(ApneaTexts.cues(p), "10 s antes · a la mitad")
        XCTAssertEqual(ApneaTexts.how(.co2, record: 142, prefs: p), "Aguantás siempre 1:10, el 50\u{00a0}% de tu récord de 2:22, y respirás cada vez menos: de 2:00 a 0:15.")
        XCTAssertEqual(ApneaTexts.how(.o2, record: nil, prefs: p), "Respirás siempre 2:00 y aguantás cada vez más: del 40\u{00a0}% al 80\u{00a0}% de tu récord.")
        XCTAssertEqual(ApneaTexts.how(.o2, record: 142, prefs: p), "Respirás siempre 2:00 y aguantás cada vez más: de 0:55 (40\u{00a0}%) a 1:55 (80\u{00a0}%) de tu récord de 2:22.")
        XCTAssertEqual(ApneaTexts.difference(.co2, record: 142, prefs: p), "Aguantás igual, descansás menos.")
        var flat = p; flat.co2BreathStep = 0
        XCTAssertEqual(ApneaTexts.difference(.co2, record: 142, prefs: flat), "Aguantás y descansás igual.")
        let d = ApneaData.demo(now: t0)
        XCTAssertEqual(ApneaToday(d, now: t0)?.state, .today)
        XCTAssertNil(ApneaToday(ApneaData(), now: t0))
        XCTAssertEqual(ApneaData(json: d.json), d)
    }
}
