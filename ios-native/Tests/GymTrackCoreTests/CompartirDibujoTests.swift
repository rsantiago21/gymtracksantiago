// compartir-dibujo.json: lo que calcula y escribe share-draw.js de la web.
import XCTest
@testable import GymTrackCore

final class CompartirDibujoTests: XCTestCase {
    private func routes() throws -> [String: Route] {
        // La ruta de prueba sale siempre hoy; los datos de la web son del 30 de diciembre de 2026.
        var demo = DemoRoutes.colors
        let start = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 7))!.timeIntervalSince1970 * 1000
        let shift = start - demo.startedAt!
        demo.startedAt = start
        demo.segments = demo.segments.map { $0.map { var q = $0; q.time = q.time.map { $0 + shift }; return q } }
        let p = demo.segments[0]
        var two = Route(name: demo.name, sport: .senderismo, source: .recorded, startedAt: demo.startedAt, segments: [Array(p[..<100]), Array(p[140..<200])])
        two.waypoints = demo.waypoints
        let flat = Route(name: demo.name, sport: .senderismo, source: .demo, startedAt: demo.startedAt, segments: [p.map { GeoPoint($0.lat, $0.lon) }])
        var fit = try RouteFiles.parse(data: CompartirArchivosTests.file("compartir-reloj.fit"), name: "Fit.fit")
        fit.name = "Fit"
        return ["demo": demo, "dos": two, "plana": flat, "fit": fit]
    }
    private func scene(_ r: Route) -> ShareScene { ShareScene(r, info: RouteInfo(r), usesPace: r.sport.pace)! }

    func testSameAsWeb() throws {
        let all = try CompartirArchivosTests.json("compartir-dibujo.json")
        for (k, r) in try routes() {
            let e = all[k] as! [String: Any], s = scene(r)
            XCTAssertEqual(s.path.count, e["n"] as! Int, k)
            XCTAssertEqual(s.total, e["total"] as! Double, accuracy: 1e-5, k)
            XCTAssertEqual(s.worldM, e["worldM"] as! Double, accuracy: 1e-3, k)
            for (i, q) in (e["path"] as! [[Double]]).enumerated() {
                let p = s.path[i * 29]
                XCTAssertEqual(p.x, q[0], accuracy: 1e-12); XCTAssertEqual(p.y, q[1], accuracy: 1e-12)
                XCTAssertEqual(p.d, q[2], accuracy: 1e-5); XCTAssertEqual(p.t, q[3], accuracy: 1e-3); XCTAssertEqual(p.up, q[4], accuracy: 1e-6)
                XCTAssertEqual(ShareScene.hex(p.color), SlopeClass.all[Int(q[5])].hex, k); XCTAssertEqual(p.gap, q[6] == 1, k)
            }
            let f = FlatFlight(s, mapTop: 540), v = e["view"] as! [Double]
            XCTAssertEqual(f.base.k / v[0], 1, accuracy: 1e-9); XCTAssertEqual(f.base.ox, v[3], accuracy: 1e-9); XCTAssertEqual(f.base.oy, v[4], accuracy: 1e-9)
            XCTAssertEqual(f.zoom, e["zoom"] as! Double, accuracy: 1e-9)
            for x in e["frames"] as! [[Any]] {
                let sec = (x[0] as! NSNumber).doubleValue, t = (x[1] as! NSNumber).doubleValue
                let q = f.frame(t, seconds: sec)
                XCTAssertEqual(s.counters(q.p, q.head).flatMap { [$0.label, $0.value] }, x[2] as! [String], "\(k) \(t) de \(sec)")
            }
            let sticker = (e["sticker"] as! [String]).dropLast(), card = e["card"] as! [String]
            XCTAssertEqual(s.stickerCells.flatMap { [$0.label, $0.value] }, Array(sticker), k)
            XCTAssertEqual(s.cardCells.flatMap { [$0.label, $0.value] }, Array(card.dropFirst(3)), k)
            XCTAssertEqual([s.sport, s.date].filter { !$0.isEmpty }.joined(separator: " · "), card[2], k)
        }
    }

    func testStrokesJoinAndStop() throws {
        let s = scene(try routes()["dos"]!), v = s.view(in: CGRect(x: 0, y: 0, width: 1000, height: 1000))
        let all = s.strokes(v)
        XCTAssertEqual(all.reduce(0) { $0 + $1.points.count - 1 }, s.path.count - s.path.filter(\.gap).count)
        let half = s.strokes(v, to: s.at(s.total / 2))
        let h = s.at(s.total / 2), last = half.last!.points.last!
        XCTAssertEqual(last.x, v.point(h.x, h.y).x, accuracy: 1e-9)
        XCTAssertEqual(s.path[10].lat, 9.92015, accuracy: 0.001)
        XCTAssertNil(ShareScene(Route(name: "x", sport: .bici, source: .demo, startedAt: nil, segments: []), info: RouteInfo(Route(name: "x", sport: .bici, source: .demo, startedAt: nil, segments: [])), usesPace: false))
    }

    // ---------- Vuelo ----------
    private struct Eye {
        // Proyección propia: dónde cae un punto del suelo en el cuadro (-1...1 en y, ±9/16 en x).
        static func project(_ s: DroneShot, _ lat: Double, _ lon: Double) -> (x: Double, y: Double)? {
            let k = 40075016.7 * cos(s.lat * .pi / 180)
            let e = (ShareScene.mercX(lon) - ShareScene.mercX(s.lon)) * k, n = (ShareScene.mercY(s.lat) - ShareScene.mercY(lat)) * k
            let h = s.heading * .pi / 180, p = s.pitch * .pi / 180
            let right = e * cos(h) - n * sin(h), fwd = e * sin(h) + n * cos(h)
            let depth = s.distance + fwd * sin(p), up = fwd * cos(p)
            guard depth > 0 else { return nil }
            let f = 1 / tan(DroneFlight.fov / 2 * .pi / 180)
            return (right / depth * f, up / depth * f)
        }
    }
    private func shapes() throws -> [String: Route] {
        var r = try routes()
        // Ida y vuelta por el mismo camino, zigzag, muy corta y muy larga.
        let a = (0..<200).map { GeoPoint(9.6 + Double($0) * 0.0002, -83.7, 1000 + Double($0) * 4) }
        r["vuelta"] = Route(name: "v", sport: .senderismo, source: .recorded, startedAt: nil, segments: [a + a.reversed()])
        r["zigzag"] = Route(name: "z", sport: .senderismo, source: .recorded, startedAt: nil, segments: [(0..<300).map { i -> GeoPoint in
            let row = i / 15, col = row % 2 == 0 ? i % 15 : 14 - i % 15
            return GeoPoint(9.6 + Double(row) * 0.0004, -83.7 + Double(col) * 0.0002, 1000 + Double(i) * 2)
        }])
        r["corta"] = Route(name: "c", sport: .correr, source: .recorded, startedAt: nil, segments: [(0..<40).map { GeoPoint(9.6 + Double($0) * 0.00005, -83.7) }])
        r["larga"] = Route(name: "l", sport: .bici, source: .recorded, startedAt: nil, segments: [(0..<4000).map { i -> GeoPoint in
            let k = Double(i)
            return GeoPoint(9.0 + k * 0.0002, -83.7 + sin(k / 90) * 0.02, 500 + 400 * sin(k / 200))
        }])
        return r
    }

    func testDroneIsSmoothAndKeepsTheRouteInView() throws {
        for (k, r) in try shapes() {
            let s = scene(r)
            for sec in [10.0, 15, 30, 60] {
                let f = DroneFlight(s, seconds: sec), tag = "\(k) \(sec)"
                XCTAssertEqual(f.shots.count, Int(sec * 30) + 1, tag)
                var worst = 0.0, far = 0.0
                for (a, b) in zip(f.shots, f.shots.dropFirst()) {
                    XCTAssert(b.distance.isFinite && b.pitch.isFinite && b.heading.isFinite && b.lat.isFinite && b.lon.isFinite, tag)
                    XCTAssert((30...70).contains(b.pitch) && b.distance >= 400, "\(tag) \(b)")
                    worst = max(worst, abs(DroneFlight.turn(from: a.heading, to: b.heading)) * 30)
                    far = max(far, Geo.dist(a.lat, a.lon, b.lat, b.lon) / b.distance * 30)
                    XCTAssertGreaterThanOrEqual(b.progress, a.progress, tag)
                }
                XCTAssertLessThan(worst, 90, "\(tag): gira muy rápido")
                XCTAssertLessThan(far, 1.6, "\(tag): se mueve muy rápido")
                // Al inicio y al final se ve toda la ruta, dentro de la parte libre del cuadro.
                for shot in [f.shots[0], f.shots.last!] {
                    for p in s.path {
                        let q = try XCTUnwrap(Eye.project(shot, p.lat, p.lon), tag)
                        XCTAssert(abs(q.x) < 0.56 && q.y > -0.36 && q.y < 0.72, "\(tag): fuera \(q)")
                    }
                }
                // Siguiendo la ruta, el punto está siempre a la vista.
                for t in stride(from: 0, through: sec, by: 0.2) {
                    let shot = f.shot(t)
                    let q = try XCTUnwrap(Eye.project(shot, shot.headLat, shot.headLon), tag)
                    XCTAssert(abs(q.x) < 0.5 && q.y > -0.36 && q.y < 0.72, "\(tag) t=\(t): punto fuera \(q)")
                }
                XCTAssertEqual(f.shots.last!.progress, 1)
                if sec == 15 { print(tag, "distancia", Int(f.distance), "vista", Int(f.shots[0].distance), "giro", Int(worst), "avance", (far * 100).rounded() / 100) }
            }
        }
    }

    func testMoments() throws {
        let r = DemoRoutes.withPhotos(DemoRoutes.colors)!, s = scene(r)
        for sec in [10.0, 15, 30, 60] {
            let m = ShareMoment.plan(r, total: s.total, intro: DroneFlight.intro, end: sec - DroneFlight.outro)
            print(sec, m.map { "\($0.label) \(($0.start * 10).rounded() / 10)-\(($0.end * 10).rounded() / 10)" })
            XCTAssertGreaterThanOrEqual(m.count, sec < 15 ? 3 : 6)
            for (a, b) in zip(m, m.dropFirst()) { XCTAssertLessThanOrEqual(a.end, b.start + 1e-9) }
            XCTAssertLessThan(m.last!.end, sec)
        }
        XCTAssertEqual(ShareMoment.plan(DemoRoutes.colors, total: s.total, intro: 2, end: 27).count, 5)
    }

    // ---------- Datos elegidos para el video ----------
    func testVideoData() throws {
        let all = Set(VideoDatum.allCases), r = try routes(), s = scene(r["demo"]!), flat = scene(r["plana"]!)
        XCTAssertEqual(s.available(places: true), VideoDatum.allCases)
        XCTAssertEqual(s.title(.sub), "Deporte")                       // la de prueba no lleva fecha
        XCTAssertEqual(scene(r["dos"]!).title(.sub), "Deporte y fecha")
        // Sin alturas ni horas quedan solo los que de verdad tiene.
        XCTAssertEqual(flat.available(places: false), [.dist, .name, .sub])
        XCTAssertEqual(flat.cells(1, all).map(\.label), ["Distancia"])
        for (k, x) in r {
            let q = scene(x), has = q.available(places: false).filter(VideoDatum.numbers.contains)
            for p in [0, 0.001, 0.37, 0.8, 1.0] {
                let c = q.cells(p, all)
                XCTAssertEqual(c.count, has.count, "\(k) \(p)"); XCTAssert(c.allSatisfy { !$0.value.isEmpty })
                XCTAssertEqual(q.cells(p, []), [])
            }
            // Al final son los totales de la ruta.
            XCTAssertEqual(q.cells(1, [.dist, .up, .time, .speed, .top]), [q.dist, q.up, q.time, q.pace, q.top].compactMap { $0 }, k)
            // Los que ya salían siguen dando lo mismo.
            XCTAssertEqual(q.cells(0.5, [.dist, .up, .time]), q.counters(0.5, q.at(q.total * 0.5)), k)
        }
        let tops = stride(from: 0, through: 1, by: 0.05).map { Int(s.cells($0, [.top])[0].value.dropLast(2))! }
        XCTAssertEqual(tops, tops.sorted())
        XCTAssertEqual(VideoDatum.parse(VideoDatum.text([.up, .places])), [.up, .places])
        XCTAssertEqual(VideoDatum.parse(VideoDatum.text([])), [])
        XCTAssertEqual((0...6).map { VideoDatum.rows($0) }, [[], [1], [2], [3], [2, 2], [3, 2], [3, 3]])
    }

    // El pedazo de línea que se dibuja junto con el punto.
    func testTrail() throws {
        for (k, r) in try shapes() {
            let s = scene(r)
            for i in 0..<60 {
                let b = s.total * Double(i + 1) / 60, a = max(0, b - s.total * 0.04)
                let runs = s.trail(a, b)
                XCTAssertFalse(runs.isEmpty, "\(k) \(i)")
                XCTAssert(runs.allSatisfy { $0.count > 1 }, k)
                let all = runs.flatMap { $0 }
                XCTAssert(zip(all, all.dropFirst()).allSatisfy { $0.d <= $1.d + 1e-9 }, k)
                // Empieza y termina justo donde va la línea.
                let e = s.at(b), l = all.last!
                XCTAssertLessThan(Geo.dist(l.lat, l.lon, atan(sinh(.pi * (1 - 2 * e.y))) * 180 / .pi, e.x * 360 - 180), 0.01, "\(k) \(i)")
                // Sin saltos: lo que mide es lo que avanza.
                for run in runs { for (p, q) in zip(run, run.dropFirst()) { XCTAssertLessThan(Geo.dist(p.lat, p.lon, q.lat, q.lon), q.d - p.d + 1, k) } }
            }
            XCTAssertEqual(s.trail(5, 5), [])
        }
        let two = scene(try routes()["dos"]!), cut = two.path.first { $0.gap && $0.d > 0 }!.d
        XCTAssertEqual(two.trail(cut - 200, cut + 200).count, 2)
        let known = [(d: 0.0, x: 0.0, y: 10.0), (d: 10, x: 4, y: 20)]
        XCTAssertEqual(ShareScene.blend(known, at: 5)!.x, 2); XCTAssertEqual(ShareScene.blend(known, at: 5)!.y, 15)
        XCTAssertEqual(ShareScene.blend(known, at: -3)!.x, 0); XCTAssertEqual(ShareScene.blend(known, at: 99)!.x, 4)
        XCTAssertNil(ShareScene.blend([], at: 1))
    }

    func testSpeed() {
        let s = scene(DemoRoutes.colors)
        for d in stride(from: 0, through: s.total, by: 500) { XCTAssert((0.4...1.8).contains(s.speed(at: d) ?? 0)) }
        XCTAssertEqual(s.elevation(at: 0) ?? 0, 2219.9, accuracy: 0.01)
    }
}
