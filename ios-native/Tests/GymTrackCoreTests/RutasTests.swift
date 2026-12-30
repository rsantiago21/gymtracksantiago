import XCTest
@testable import GymTrackCore

final class RutasTests: XCTestCase {
    private let t0 = 1_798_600_000_000.0
    private func fix(_ x: Double, _ y: Double, _ s: Double, acc: Double = 5, ele: Double? = 100, speed: Double? = nil) -> GpsReading {
        GpsReading(lat: 9.9 + y / 110_540, lon: -84 + x / (111_320 * cos(9.9 * .pi / 180)), ele: ele, acc: acc, altAcc: ele == nil ? nil : 4, speed: speed, time: t0 + s * 1000)
    }
    // Camina hacia el este a v m/s desde el segundo a hasta b.
    private func walk(_ t: RouteTrack, from a: Int, to b: Int, x0: Double, v: Double, climb: Double? = nil) {
        for s in a..<b { let d = Double(s - a) * v; t.feed(fix(x0 + d, 0, Double(s), speed: v), baro: climb.map { d * $0 }) }
    }

    func testQuietoNoSuma() {
        let t = RouteTrack()
        t.start(sport: .senderismo, autoPause: false, now: t0)
        var g = SystemRandomNumberGenerator()
        for s in 0..<300 { t.feed(fix(Double.random(in: -4...4, using: &g), Double.random(in: -4...4, using: &g), Double(s), acc: 8), baro: 0) }
        let st = t.stats(now: t0 + 300_000)
        XCTAssertLessThan(st.distance, 12); XCTAssertEqual(st.gain, 0); XCTAssertEqual(st.totalTime, 300, accuracy: 0.01)
        XCTAssertLessThan(st.movingTime, 40)
    }

    // Caminar adentro de la casa: vueltas de 8 m con el GPS malo de un cuarto.
    // El GPS solo no puede distinguirlo de estar quieto; los pasos sí.
    private func house(_ t: RouteTrack, steps: Bool, acc: Double, seconds: Int = 180, stairs: Bool = false) {
        var g = SystemRandomNumberGenerator()
        for s in 0..<seconds {
            let x = 4 * sin(Double(s) / 4), y = 3 * cos(Double(s) / 4)
            let baro = stairs ? min(3, Double(s) / 20) : 0
            t.feed(fix(x + .random(in: -3...3, using: &g), y + .random(in: -3...3, using: &g), Double(s), acc: acc), baro: baro)
            if steps, s % 3 == 2 { t.step(total: Double(s + 1) * 0.9, baro: baro, now: t0 + Double(s) * 1000) }
        }
    }
    func testCaminarEnLaCasa() throws {
        for acc in [8.0, 14, 40] {                                      // con 40 m ninguna lectura del GPS sirve
            let t = RouteTrack()
            t.start(sport: .caminata, autoPause: false, now: t0)
            house(t, steps: true, acc: acc, stairs: true)
            let st = t.stats(now: t0 + 180_000)
            XCTAssertEqual(st.distance, 162, accuracy: 30, "±\(acc)"); XCTAssertEqual(st.gain, 3, accuracy: 1.1, "±\(acc)")
            XCTAssertGreaterThan(st.movingTime, 150); XCTAssertTrue(t.isBySteps(now: t0 + 180_000) || acc < 10)
            // Cerrarse grabando no lo pierde.
            let back = RouteTrack(); back.restore(try JSONDecoder().decode(RouteDraft.self, from: JSONEncoder().encode(XCTUnwrap(t.draft(now: t0 + 180_000, guide: nil)))))
            XCTAssertEqual(back.stats(now: t0 + 180_000).distance, st.distance, accuracy: 1)
            if acc < 25 {
                let r = try XCTUnwrap(t.finish(name: "Casa", now: t0 + 180_000), "se guarda aunque no haya línea")
                XCTAssertEqual(r.stats.distance, st.distance, accuracy: 1)
            }
        }
    }
    // Sin pasos, con el mismo GPS, sigue en cero: es estar quieto.
    func testQuietoSinPasos() {
        let t = RouteTrack()
        t.start(sport: .caminata, autoPause: false, now: t0)
        house(t, steps: false, acc: 14)
        XCTAssertLessThan(t.stats(now: t0 + 180_000).distance, 12)
    }
    // De la casa a la calle: los pasos y la línea no se suman dos veces.
    func testPasosYLineaNoSeRepiten() throws {
        let t = RouteTrack()
        t.start(sport: .caminata, autoPause: false, now: t0)
        for s in 0..<600 {
            t.feed(fix(Double(s) * 1.2, 0, Double(s), speed: 1.2), baro: 0)
            if s % 3 == 2 { t.step(total: Double(s + 1) * 1.25, baro: 0, now: t0 + Double(s) * 1000) }
        }
        XCTAssertEqual(t.stats(now: t0 + 600_000).distance, 719, accuracy: 25)
        // Un túnel de un minuto sin GPS: lo cubren los pasos y al salir no se duplica.
        for s in 600..<660 where s % 3 == 2 { t.step(total: Double(s + 1) * 1.25, baro: 0, now: t0 + Double(s) * 1000) }
        XCTAssertGreaterThan(t.stats(now: t0 + 660_000).distance, 750)
        for s in 660..<720 { t.feed(fix(Double(s) * 1.2, 0, Double(s), speed: 1.2), baro: 0) }
        XCTAssertEqual(t.stats(now: t0 + 720_000).distance, 863, accuracy: 30)
        t.pause(now: t0 + 720_000); let d = t.stats(now: t0 + 720_000).distance
        t.step(total: 5000, baro: 0, now: t0 + 730_000)
        XCTAssertEqual(t.stats(now: t0 + 730_000).distance, d, accuracy: 0.01, "en pausa no cuenta")
    }

    func testCaminarPausarTerminar() throws {
        let t = RouteTrack()
        t.start(sport: .senderismo, autoPause: false, now: t0)
        walk(t, from: 0, to: 600, x0: 0, v: 1.2, climb: 0.1)            // 719 m, sube 72 m
        t.pause(now: t0 + 600_000)
        // En pausa se mueve 500 m: no cuenta.
        walk(t, from: 600, to: 900, x0: 720, v: 1.7, climb: 0.1)
        let mid = t.stats(now: t0 + 900_000)
        XCTAssertEqual(mid.distance, 719, accuracy: 25); XCTAssertEqual(mid.gain, 71, accuracy: 5); XCTAssertEqual(mid.totalTime, 600, accuracy: 0.01)
        t.resume(now: t0 + 900_000)
        walk(t, from: 900, to: 1100, x0: 1230, v: 1.2, climb: 0.1)
        XCTAssertNotNil(t.addWaypoint(type: .agua, name: "Río", desc: "", photo: false, now: t0 + 1_100_000))
        let live = t.stats(now: t0 + 1_100_000)
        XCTAssertEqual(live.distance, 719 + 239, accuracy: 40)
        let draft = try XCTUnwrap(t.draft(now: t0 + 1_100_000, guide: nil))
        let r = try XCTUnwrap(t.finish(name: "Prueba", now: t0 + 1_100_000))
        XCTAssertEqual(r.segments.count, 2); XCTAssertEqual(r.stats.distance, live.distance, accuracy: 1); XCTAssertEqual(r.stats.totalTime, 800, accuracy: 0.01)
        XCTAssertEqual(r.stats.gain, live.gain, accuracy: 0.01); XCTAssertEqual(r.waypoints.count, 1); XCTAssertEqual(t.state, .idle)
        XCTAssertEqual(try XCTUnwrap(r.stats.maxEle) - XCTUnwrap(r.stats.minEle), 72, accuracy: 6)

        // Si iOS cierra la app: vuelve en pausa con lo mismo y se puede seguir.
        let data = try JSONEncoder().encode(draft), back = RouteTrack()
        back.restore(try JSONDecoder().decode(RouteDraft.self, from: data))
        XCTAssertEqual(back.state, .paused); XCTAssertEqual(back.id, r.id)
        let s = back.stats(now: t0 + 9_000_000)
        XCTAssertEqual(s.distance, live.distance, accuracy: 1); XCTAssertEqual(s.totalTime, 800, accuracy: 0.01); XCTAssertEqual(s.gain, live.gain, accuracy: 0.01)
        back.resume(now: t0 + 9_000_000)
        for i in 0..<100 { back.feed(fix(1500 + Double(i) * 1.2, 0, 9000 + Double(i), speed: 1.2), baro: 0) }
        XCTAssertEqual(back.stats(now: t0 + 9_100_000).distance, live.distance + 119, accuracy: 15)
    }

    func testLecturasMalas() {
        let t = RouteTrack()
        t.start(sport: .senderismo, autoPause: false, now: t0)
        walk(t, from: 0, to: 60, x0: 0, v: 1.2)
        let d = t.stats(now: t0 + 60_000).distance
        t.feed(fix(5000, 0, 60), baro: nil)                              // salto imposible
        t.feed(fix(90, 300, 61, acc: 60), baro: nil)                     // muy imprecisa
        XCTAssertEqual(t.stats(now: t0 + 62_000).distance, d, accuracy: 0.01)
        XCTAssertEqual(t.last?.acc, 60)
    }

    func testDescartarVacia() {
        let t = RouteTrack()
        t.start(sport: .bici, autoPause: true, now: t0)
        XCTAssertNil(t.finish(name: "x", now: t0 + 5000)); XCTAssertEqual(t.state, .idle)
    }

    func testSeguirAvisa() {
        let line = stride(from: 0.0, through: 1000, by: 10).map { x in let f = fix(x, 0, 0); return GeoPoint(f.lat, f.lon) }
        let f = RouteFollow(RouteGuide(routeId: "a", name: "A", segments: [line], meters: 25, seconds: 10))
        XCTAssertEqual(f.total, 1000, accuracy: 3)
        XCTAssertNil(f.handle(fix(300, 5, 0))); XCTAssertEqual(f.remaining, 700, accuracy: 3); XCTAssertEqual(f.distance ?? 0, 5, accuracy: 0.5)
        var events: [RouteFollow.Event] = []
        for s in 1...20 { if let e = f.handle(fix(300, 60, Double(s))) { events.append(e) } }
        XCTAssertEqual(events.count, 1); XCTAssertTrue(f.offRoute)
        XCTAssertEqual(f.handle(fix(320, 3, 21)), .back); XCTAssertFalse(f.offRoute)
        // Una lectura mala no avisa.
        XCTAssertNil(f.handle(fix(320, 900, 22, acc: 80)))
    }
    // Ida y vuelta por el mismo sendero: lo que falta sigue bajando.
    func testSeguirIdaYVuelta() {
        let xs = Array(stride(from: 0.0, through: 500, by: 10)) + Array(stride(from: 490.0, through: 0, by: -10))
        let f = RouteFollow(RouteGuide(routeId: "a", name: "A", segments: [xs.map { let p = fix($0, 0, 0); return GeoPoint(p.lat, p.lon) }], meters: 25, seconds: 10))
        for (i, x) in xs.enumerated() { _ = f.handle(fix(x, 2, Double(i))) }
        XCTAssertLessThan(f.remaining, 30)
    }

    func testZonas() {
        let b = GeoBox(west: -83.8, south: 9.7, east: -83.7, north: 9.8)
        let a = MapArea(name: "Tapantí", box: b, satellite: true), e = MapEstimate(b, satellite: true)
        XCTAssertEqual(a.vector.count, e.vector); XCTAssertEqual(a.dem.count, e.dem); XCTAssertEqual(a.sat.count, e.sat); XCTAssertEqual(a.total, e.tiles)
        XCTAssertTrue(e.fits); XCTAssertFalse(MapEstimate(b.expanded(km: 80), satellite: true).fits)
        let p = Tiles.xy(lat: 9.75, lon: -83.75, zoom: 14), t = TileId(14, Int(p.x), Int(p.y))
        XCTAssertTrue(a.vector.contains(t)); XCTAssertTrue(t.box.west <= -83.75 && t.box.east >= -83.75 && t.box.south <= 9.75 && t.box.north >= 9.75)
        XCTAssertEqual(t.parent(12), TileId(12, t.x / 4, t.y / 4))
    }

    func testVectorTile() throws {
        let data = Data(base64Encoded: "Gkd4AgoOdHJhbnNwb3J0YXRpb24SExIEAAABARgCIgkJFCgSCgnIAQAaBWNsYXNzGgFuIgYKBHBhdGgiCRkAAAAAAAAEQCiAIBoKeAIKA3BvaSiABBoieAIKBXdhdGVyEhQSABgDIg4JAAAayAEAAMgBxwEADyiABA==")!
        let v = try XCTUnwrap(VectorTile(data, only: ["transportation", "water"]))
        let road = try XCTUnwrap(v.layers["transportation"]?.features.first)
        XCTAssertEqual(road["class"], "path"); XCTAssertEqual(road.number("n"), 2.5); XCTAssertEqual(road.kind, .line)
        XCTAssertEqual(road.parts, [[SIMD2(10, 20), SIMD2(15, 15), SIMD2(115, 15)]])
        let w = try XCTUnwrap(v.layers["water"]?.features.first)
        XCTAssertEqual(w.kind, .polygon); XCTAssertEqual(w.parts[0].count, 5); XCTAssertEqual(w.parts[0].first, w.parts[0].last)
        XCTAssertNil(v.layers["poi"])
        for n in 0..<data.count { _ = VectorTile(data.prefix(n), only: ["transportation", "water"]) }        // cortado: no se cae
    }

    func testRelieve() throws {
        // Un cerro de 1000 m en el medio del pedazo (z14 sobre alturas z12).
        let t = TileId(14, 4380, 7740), cx = Double(4380 * 64 + 32), cy = Double(7740 * 64 + 32)
        let g = HeightGrid(tile: t, demZoom: 12, n: 64) { x, y in
            let d = ((Double(x) + 0.5 - cx) * (Double(x) + 0.5 - cx) + (Double(y) + 0.5 - cy) * (Double(y) + 0.5 - cy)).squareRoot()
            return Float(1000 - d * 20)
        }
        XCTAssertEqual(g.at(32, 32), 1000, accuracy: 20)
        let c = g.contours(step: 100)
        let ring = try XCTUnwrap(c.first { $0.ele == 800 })
        let joined = ring.joined()
        XCTAssertEqual(joined.count, 1); XCTAssertEqual(joined[0].first!.x, joined[0].last!.x, accuracy: 0.01)     // cerrada
        for p in joined[0] { XCTAssertEqual(((p.x - 32) * (p.x - 32) + (p.y - 32) * (p.y - 32)).squareRoot(), 10, accuracy: 1) }
        XCTAssertTrue(try XCTUnwrap(c.first { $0.ele == 500 }).index); XCTAssertFalse(ring.index)
        // Luz del noroeste: esa ladera queda clara y la de enfrente oscura.
        let s = g.shade()
        XCTAssertGreaterThan(s[20 * 65 + 20], 0.1); XCTAssertLessThan(s[44 * 65 + 44], -0.1)
        // Dos pedazos vecinos empalman.
        let e = HeightGrid(tile: TileId(14, 4381, 7740), demZoom: 12, n: 64) { x, y in Float(x % 97 + y % 31) }
        let w = HeightGrid(tile: t, demZoom: 12, n: 64) { x, y in Float(x % 97 + y % 31) }
        for j in 0...64 { XCTAssertEqual(w.at(64, j), e.at(0, j), accuracy: 0.001) }
    }
    func testCorreccionDeAltura() {
        let seg = (0..<50).map { GeoPoint(9.9 + Double($0) / 1e4, -84, 500 + Double($0)) }
        XCTAssertEqual(Terrain.offset(route: [seg]) { lat, _ in 530 + (lat - 9.9) * 1e4 } ?? 0, 30, accuracy: 0.001)
        XCTAssertNil(Terrain.offset(route: [seg]) { _, _ in nil })
    }

    func testNube() throws {
        var r = DemoRoutes.colors; r.source = .imported; r.notes = "Hola & chao"; r.difficulty = .dificil
        r.id = "11111111-2222-3333-4444-555555555555"
        r.photos = [RoutePhoto(id: "foto", lat: 9.9, lon: -84, time: 1)]
        let row = RouteCloud.row(r, uid: "yo", now: t0)
        XCTAssertEqual(row["gpx_path"].string, "yo/\(r.id).gpx"); XCTAssertEqual(row["updated_at"].string.flatMap(Dates.parse)?.timeIntervalSince1970, t0 / 1000)
        var back = try XCTUnwrap(RouteCloud.light(JSONDecoder().decode(JSON.self, from: JSONEncoder().encode(row))))
        XCTAssertTrue(back.light && back.synced); XCTAssertEqual(back.name, r.name); XCTAssertEqual(back.stats.distance, r.stats.distance, accuracy: 0.1)
        XCTAssertEqual(back.waypoints.count, r.waypoints.count)
        let file = try RouteFiles.read(data: Data(RouteFiles.gpx(r, photos: true).utf8), name: "a.gpx")
        back = RouteCloud.full(back, file: file)
        XCTAssertFalse(back.light); XCTAssertEqual(back.notes, r.notes); XCTAssertEqual(back.difficulty, .dificil); XCTAssertEqual(back.photos.map(\.id), ["foto"])
        XCTAssertEqual(back.segments.flatMap { $0 }.count, r.segments.flatMap { $0 }.count)
        XCTAssertFalse(RouteCloud.isSafe("../x")); XCTAssertNil(RouteCloud.light(["id": "../../x"]))
        let item = RouteItem(back)
        XCTAssertLessThan(item.route.segments.flatMap { $0 }.count, back.segments.flatMap { $0 }.count)
        XCTAssertFalse(item.dateText.isEmpty)
    }

    func testClima() throws {
        let j: JSON = ["utc_offset_seconds": -21600, "daily": ["time": ["2026-12-30", "2026-12-31", "2027-01-01"], "weather_code": [61, 0, 95],
            "temperature_2m_max": [24.1, 25, nil], "temperature_2m_min": [14, 15, 12], "precipitation_probability_max": [80, nil, 3]]]
        let now = Dates.parse("2026-12-31T03:00:00Z")!.timeIntervalSince1970 * 1000      // allá todavía es 30
        let f = try XCTUnwrap(Forecast(j, now: now))
        XCTAssertEqual(f.days.count, 2); XCTAssertEqual(f.usable(now: now).count, 2); XCTAssertEqual(f.name(f.days[0], now: now), "Hoy"); XCTAssertEqual(f.name(f.days[1], now: now), "Jue")
        XCTAssertEqual(f.usable(now: now + 86_400_000).count, 1); XCTAssertNil(f.days[1].rain)
        XCTAssertEqual(Forecast.url(9.876, -83.7654, 1234)?.absoluteString.contains("latitude=9.88&longitude=-83.77&elevation=1230&daily"), true)
        XCTAssertNil(Forecast([:], now: now))
    }
}

extension RutasTests {
    func testFotos() {
        var r = DemoRoutes.colors
        let line = r.segments[0], far = line[line.count / 2], near = line[line.count / 4]
        r.waypoints = [Waypoint(id: "w", lat: far.lat, lon: far.lon, name: "Mirador", type: .mirador, photo: true), Waypoint(id: "x", lat: 0, lon: 0)]
        let a = RoutePhotos.entry(id: "a", lat: near.lat, lon: near.lon, time: 5, in: r.segments)
        let b = RoutePhotos.entry(id: "b", lat: near.lat + 0.1, lon: near.lon, time: 9, in: r.segments)
        XCTAssertNotNil(a.lat); XCTAssertNil(b.lat)
        r.photos = [b, a, RoutePhotos.entry(id: "c", lat: nil, lon: nil, time: 2, in: r.segments)]
        let l = RoutePhotos.list(r)
        XCTAssertEqual(l.map(\.id), ["a", "w", "c", "b"]); XCTAssertTrue(l[0].label.hasPrefix("A ")); XCTAssertEqual(l[1].label, "Mirador"); XCTAssertEqual(l[2].label, "")
    }
}
