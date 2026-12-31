import XCTest
@testable import GymTrackCore

final class CorrerTests: XCTestCase {
    private let t0 = 1_798_600_000_000.0
    // Corre a v m/s (según el teléfono) desde a hasta b y junta los avisos con su segundo.
    private func go(_ e: inout RunEngine, _ a: Double, _ b: Double, v: Double, from d: Double, by dt: Double = 0.2) -> [(Double, RunEvent)] {
        var out: [(Double, RunEvent)] = [], i = 1
        while true {
            let t = a + Double(i) * dt; if t > b + 1e-9 { break }
            for x in e.update(elapsed: t, raw: d + (t - a) * v) { out.append((t, x)) }
            i += 1
        }
        return out
    }
    private func steps(_ l: [(Double, RunEvent)]) -> [String] { l.compactMap { if case .step(let s) = $0.1 { return s.title }; return $0.1 == .done ? "FIN" : nil } }

    func testCarrerasListas() throws {
        XCTAssertEqual(Set(RunWorkouts.ready.map(\.id)).count, RunWorkouts.ready.count)
        for w in RunWorkouts.ready {
            XCTAssertEqual(RunWorkout(json: w.json), w)
            XCTAssertTrue(RouteCloud.isSafe(w.id))
        }
        let w = try XCTUnwrap(RunWorkouts.find("8x400", .null))
        XCTAssertEqual(w.steps.count, 1 + 8 + 7 + 1)                    // sin descanso después de la última
        XCTAssertEqual(w.detail, "Calentar 10 min · 8 × 400 m · descanso 1:30 min · enfriar 5 min")
        XCTAssertEqual(w.steps[1].title, "Rápido 1 de 8"); XCTAssertEqual(w.steps[1].spoken, "Rápido. 400 metros"); XCTAssertEqual(w.steps[2].spoken, "Descanso. un minuto 30 segundos")
    }
    func testGuardarLasPropias() {
        var s: JSON = ["runWorkouts": [["id": "raro", "algo": 1], ["id": "8x400", "name": "No pisa la lista", "work": ["s": 5]]]]
        var w = RunWorkout(name: "Martes", reps: 6, work: .distance(200), rest: .open)
        RunWorkouts.save(w, &s); w.reps = 5; RunWorkouts.save(w, &s)
        XCTAssertEqual(RunWorkouts.own(s), [w]); XCTAssertEqual(s["runWorkouts"].array?.count, 3)
        XCTAssertEqual(RunWorkouts.find("8x400", s)?.name, "8 × 400 m")
        RunWorkouts.delete(w.id, &s); XCTAssertEqual(RunWorkouts.own(s), []); XCTAssertEqual(s["runWorkouts"].array?.count, 2)
        // Números imposibles se acomodan; sin meta no sirve.
        XCTAssertEqual(RunWorkout(json: ["id": "a", "reps": 999, "work": ["m": 3]])?.reps, 50)
        XCTAssertNil(RunWorkout(json: ["id": "a", "work": [:]])); XCTAssertNil(RunWorkout(json: ["id": "../x", "work": ["s": 60]]))
    }

    // Por tiempo: cada paso cambia en su segundo justo y avisa 3, 2, 1.
    func testSeriesPorTiempo() {
        var e = RunEngine(workout: RunWorkout(name: "x", warm: .time(30), reps: 2, work: .time(60), rest: .time(30), cool: .time(20)))
        XCTAssertEqual(e.start(), [.step(RunStep(kind: .warm, rep: 0, reps: 2, goal: .time(30)))])
        let l = go(&e, 0, 230, v: 3, from: 0)
        XCTAssertEqual(steps(l), ["Rápido 1 de 2", "Descanso", "Rápido 2 de 2", "Enfriar", "FIN"])
        let when = l.compactMap { x -> Double? in if case .step = x.1 { return x.0 }; return nil }
        for (a, b) in zip(when, [30.0, 90, 120, 180]) { XCTAssertEqual(a, b, accuracy: 0.21) }
        XCTAssertEqual(l.filter { $0.1 == .tick }.count, 15); XCTAssertEqual(l.filter { $0.1 == .ten }.map { $0.0.rounded() }, [20, 110])
        let r = e.finish(at: 230)
        XCTAssertEqual(r.laps.map(\.kind), [.warm, .work, .rest, .work, .cool, .extra])
        XCTAssertEqual(r.laps.map { $0.s.rounded() }, [30, 60, 30, 60, 20, 30]); XCTAssertEqual(r.laps[1].m, 180, accuracy: 1); XCTAssertEqual(r.distance, 690, accuracy: 1)
        XCTAssertEqual(r.fast?.count, 2)
    }
    // Si iOS durmió la app 100 segundos, los pasos igual terminan en su momento, sin pitidos viejos.
    func testDormida() {
        var e = RunEngine(workout: RunWorkout(name: "x", reps: 3, work: .time(40), rest: .time(20)))
        _ = e.start(); _ = go(&e, 0, 10, v: 4, from: 0)
        let l = e.update(elapsed: 130, raw: 520)
        XCTAssertEqual(l.count, 4); XCTAssertFalse(l.contains(.tick)); XCTAssertEqual(e.step?.rep, 3); XCTAssertEqual(e.stepTime(130), 10, accuracy: 0.01)
        XCTAssertEqual(e.laps.map { $0.s.rounded() }, [40, 20, 40, 20]); XCTAssertEqual(e.laps[0].m, 160, accuracy: 1)
    }
    func testSeriesPorDistancia() {
        var e = RunEngine(workout: RunWorkout(name: "x", reps: 2, work: .distance(400), rest: .time(60)))
        _ = e.start()
        let l = go(&e, 0, 300, v: 4, from: 0)
        XCTAssertEqual(steps(l), ["Descanso", "Rápido 2 de 2", "FIN"])
        XCTAssertEqual(l.first { $0.1 == .hundred }!.0, 75, accuracy: 0.3)
        XCTAssertEqual(e.laps[0].s, 100, accuracy: 0.1); XCTAssertEqual(e.laps[0].m, 400, accuracy: 0.1); XCTAssertEqual(e.laps[2].s, 100, accuracy: 0.1)
    }
    func testSaltar() {
        var e = RunEngine(workout: RunWorkout(name: "x", warm: .open, reps: 1, work: .time(60)))
        _ = e.start(); XCTAssertTrue(go(&e, 0, 500, v: 2, from: 0).allSatisfy { if case .km = $0.1 { return true }; return false })
        XCTAssertEqual(steps(e.skip(at: 500).map { (0, $0) }), ["Correr"]); XCTAssertEqual(steps(e.skip(at: 510).map { (0, $0) }), ["FIN"])
        XCTAssertTrue(e.isDone); XCTAssertEqual(e.skip(at: 511), []); XCTAssertEqual(e.laps.map { $0.s.rounded() }, [500, 10]); XCTAssertEqual(e.laps.map(\.title), ["Calentar", "Correr"])
    }
    func testKilometros() {
        var e = RunEngine()
        let l = go(&e, 0, 900, v: 3, from: 0)
        XCTAssertEqual(l.map(\.1).count, 2); XCTAssertEqual(l[0].0, 333.4, accuracy: 0.3)
        let r = e.finish(at: 900)
        XCTAssertEqual(r.laps.map(\.title), ["Km 1", "Km 2", "Final"]); XCTAssertEqual(r.laps[2].m, 700, accuracy: 1); XCTAssertEqual(r.laps[0].s, 333.3, accuracy: 0.1)
        // Con intervalos no se dicen los kilómetros.
        var i = RunEngine(workout: RunWorkout(name: "x", reps: 2, work: .distance(2000)))
        _ = i.start(); XCTAssertFalse(go(&i, 0, 600, v: 3, from: 0).contains { if case .km = $0.1 { return true }; return false })
    }

    // ---------- Pista ----------
    // El teléfono mide 6 % de más: valen las vueltas.
    func testPistaLibre() {
        var e = RunEngine(track: 400)
        for n in 1...3 {
            XCTAssertTrue(go(&e, Double(n - 1) * 100, Double(n) * 100, v: 4.24, from: Double(n - 1) * 424).isEmpty)
            XCTAssertEqual(e.lap(at: Double(n) * 100), [.lap(n, 100)]); XCTAssertEqual(e.distance, Double(n) * 400, accuracy: 0.01)
        }
        XCTAssertEqual(e.lap(at: 302), [], "un toque doble no son dos vueltas")
        _ = go(&e, 300, 350, v: 4.24, from: 1272)
        XCTAssertEqual(e.distance, 1412, accuracy: 1)
        let r = e.finish(at: 350)
        XCTAssertEqual(r.laps.map(\.title), ["Vuelta 1", "Vuelta 2", "Vuelta 3", "Final"]); XCTAssertEqual(r.distance, 1412, accuracy: 1); XCTAssertEqual(r.lapM, 400)
    }
    func testPistaVueltaOlvidada() {
        var e = RunEngine(track: 400)
        _ = go(&e, 0, 200, v: 4.1, from: 0)
        XCTAssertEqual(e.lap(at: 200), [.lap(2, 100)]); XCTAssertEqual(e.distance, 800); XCTAssertEqual(e.laps.count, 2)
    }
    // 2 × 800 m (dos vueltas cada una) con descanso por tiempo, y después 200 m sueltos.
    func testPistaConSeries() {
        var e = RunEngine(workout: RunWorkout(name: "x", warm: .time(120), reps: 2, work: .distance(800), rest: .time(60)), track: 400)
        _ = e.start()
        var d = 0.0, t = 0.0
        func run(_ s: Double, _ v: Double) -> [(Double, RunEvent)] { let l = go(&e, t, t + s, v: v, from: d); t += s; d += s * v; return l }
        XCTAssertEqual(steps(run(121, 2.5)), ["Rápido 1 de 2"]); XCTAssertEqual(e.lapLabel, "Vuelta 1 de 2")
        XCTAssertTrue(run(100, 4.6).isEmpty, "sin marcar no termina sola"); XCTAssertEqual(e.lap(at: t), [.lap(1, 101)]); XCTAssertEqual(e.lapLabel, "Vuelta 2 de 2")
        _ = run(95, 4.2)
        XCTAssertEqual(steps(e.lap(at: t).map { (0, $0) }), ["Descanso"])
        XCTAssertEqual(e.laps[1], RunLap(kind: .work, n: 1, s: e.laps[1].s, m: 800)); XCTAssertEqual(e.laps[1].s, 196, accuracy: 0.3)
        XCTAssertEqual(steps(run(61, 0)), ["Rápido 2 de 2"])
        // Se olvidó de marcar la primera: a los 800 m estimados un solo toque la termina.
        _ = run(200, 4.1); XCTAssertEqual(e.lap(at: t), [.done]); XCTAssertEqual(e.laps.last!.m, 800, accuracy: 0.01)
    }
    func testPistaMedia() {
        var e = RunEngine(workout: RunWorkout(name: "x", reps: 2, work: .distance(200), rest: .open), track: 400)
        _ = e.start(); XCTAssertEqual(e.lapLabel, "Listo: 200 m")
        _ = go(&e, 0, 40, v: 5.5, from: 0)
        XCTAssertEqual(steps(e.lap(at: 40).map { (0, $0) }), ["Descanso"]); XCTAssertEqual(e.laps[0].m, 200)
        _ = go(&e, 40, 100, v: 1, from: 220); XCTAssertEqual(steps(e.skip(at: 100).map { (0, $0) }), ["Rápido 2 de 2"])
        XCTAssertEqual(e.distance, 260, accuracy: 0.1); _ = go(&e, 100, 140, v: 5, from: 280); _ = e.lap(at: 140); XCTAssertEqual(e.distance, 460, accuracy: 0.1)
    }

    // Una pista de 400 m de verdad (dos rectas de 84 m) con el GPS bailando 4 m.
    private func oval(_ s: Double) -> (Double, Double) {
        let L = 84.39, R = 36.8; var d = s.truncatingRemainder(dividingBy: 2 * L + 2 * .pi * R)
        if d < L { return (d, 0) }; d -= L
        if d < .pi * R { let a = d / R; return (L + R * sin(a), R - R * cos(a)) }; d -= .pi * R
        if d < L { return (L - d, 2 * R) }; d -= L
        let a = d / R; return (-R * sin(a), R + R * cos(a))
    }
    func testVueltasSolas() {
        var g = SystemRandomNumberGenerator()
        for speed in [2.5, 3.6, 5.5] {
            for start in [0.0, 120, 250] {
                var w = LapWatch(), marks: [Double] = [], since = 0.0, bias = (0.0, 0.0)
                let total = 400.0 * 6 + 30
                for s in 0..<Int(total / speed) {
                    let p = oval(start + Double(s) * speed)
                    bias = (bias.0 * 0.95 + .random(in: -0.8...0.8, using: &g), bias.1 * 0.95 + .random(in: -0.8...0.8, using: &g))
                    let r = GpsReading(lat: 9.86 + (p.1 + bias.1 + .random(in: -1.5...1.5, using: &g)) / 110_540, lon: -83.92 + (p.0 + bias.0 + .random(in: -1.5...1.5, using: &g)) / (111_320 * cos(9.86 * .pi / 180)), ele: nil, acc: 6, altAcc: nil, speed: speed, time: t0 + Double(s) * 1000)
                    if let at = w.feed(r, run: Double(s) * speed * 1.04 - since, lap: 400) { marks.append((at - t0) / 1000); since = Double(s) * speed * 1.04 }
                }
                XCTAssertEqual(marks.count, 6, "\(speed) m/s desde \(start)")
                for (i, m) in marks.enumerated() { XCTAssertEqual(m, Double(i + 1) * 400 / speed, accuracy: 5, "vuelta \(i + 1) a \(speed)") }
            }
        }
        // Parado en la línea o caminando cerca no cuenta.
        var w = LapWatch()
        for s in 0..<300 { XCTAssertNil(w.feed(GpsReading(lat: 9.86 + .random(in: -0.0001...0.0001, using: &g), lon: -83.92, ele: nil, acc: 6, altAcc: nil, speed: 0, time: t0 + Double(s) * 1000), run: Double(s), lap: 400)) }
    }

    // ---------- Guardar ----------
    func testGuardarPista() throws {
        let t = RouteTrack()
        t.start(sport: .correr, autoPause: false, now: t0)
        t.feed(GpsReading(lat: 9.86, lon: -83.92, ele: 1400, acc: 8, altAcc: 5, speed: 0, time: t0 + 1000), baro: 0)
        var e = RunEngine(track: 400)
        for n in 1...5 { _ = e.update(elapsed: Double(n) * 100, raw: 0); _ = e.lap(at: Double(n) * 100) }        // sin nada del teléfono
        // Cerrarse por la mitad no pierde las vueltas.
        let d = try JSONDecoder().decode(RouteDraft.self, from: JSONEncoder().encode(XCTUnwrap(t.draft(now: t0 + 500_000, guide: nil, run: e))))
        XCTAssertEqual(d.run?.distance, 2000); XCTAssertEqual(d.run?.laps, e.laps)
        let r = try XCTUnwrap(t.finish(name: "Pista", now: t0 + 500_000, run: e.finish(at: 500)))
        XCTAssertEqual(r.stats.distance, 2000); XCTAssertEqual(r.stats.movingTime, 500); XCTAssertFalse(r.hasLine); XCTAssertEqual(r.segments.first?.count, 2)
        let i = RouteInfo(r); XCTAssertEqual(try XCTUnwrap(i.avg), 4, accuracy: 0.01); XCTAssertFalse(i.hasEle); XCTAssertNil(i.vmax)
        // Va y vuelve de la cuenta.
        let f = try RouteFiles.read(data: Data(RouteFiles.gpx(r).utf8), name: "ruta.gpx"), row = try XCTUnwrap(RouteCloud.light(RouteCloud.row(r, uid: "u", now: t0)))
        let back = RouteCloud.full(row, file: f)
        XCTAssertEqual(back.run, r.run); XCTAssertEqual(back.stats.distance, 2000)
        XCTAssertEqual(try JSONDecoder().decode(Route.self, from: JSONEncoder().encode(r)).run, r.run)
    }
    // Sin permiso de ubicación tampoco se pierde.
    func testGuardarSinGPS() throws {
        let t = RouteTrack(); t.start(sport: .correr, autoPause: false, now: t0)
        var e = RunEngine(workout: RunWorkouts.ready[2], track: 200); _ = e.start(); _ = e.update(elapsed: 900, raw: 0)
        let r = try XCTUnwrap(t.finish(name: "Adentro", now: t0 + 900_000, run: e.finish(at: 900)))
        XCTAssertTrue(r.segments.isEmpty); XCTAssertNil(Geo.bounds(r.segments)); XCTAssertEqual(r.stats.totalTime, 900)
        XCTAssertEqual(try RouteFiles.read(data: Data(RouteFiles.gpx(r).utf8)).run?.name, "10 × 1 min")
        // Empezada y terminada sin correr: nada que guardar.
        t.start(sport: .correr, autoPause: false, now: t0); var z = RunEngine(track: 400)
        XCTAssertNil(t.finish(name: "x", now: t0 + 8000, run: z.finish(at: 8)))
    }
    // Una grabación o una ruta de antes de esto se sigue abriendo.
    func testViejas() throws {
        let j = #"{"id":"a","name":"R","sport":"correr","source":"recorded","createdAt":1,"segments":[],"waypoints":[],"photos":[],"notes":"","stats":{"distance":1,"movingTime":1,"totalTime":1,"gain":0,"loss":0},"light":false,"synced":true}"#
        XCTAssertNil(try JSONDecoder().decode(Route.self, from: Data(j.utf8)).run)
        XCTAssertNil(RunRecord(text: "{}")); XCTAssertNil(RunRecord(text: #"{"laps":[{"kind":"raro","n":1,"s":1,"m":1}]}"#))
    }
}
