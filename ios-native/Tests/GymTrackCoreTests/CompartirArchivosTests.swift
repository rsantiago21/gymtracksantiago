// Los archivos compartir-* de Datos se leyeron con el JS de la web
// (parseRouteBuffer y buildGpx) y el resultado quedó en compartir-archivos.json.
import XCTest
@testable import GymTrackCore

final class CompartirArchivosTests: XCTestCase {
    static func file(_ n: String) throws -> Data {
        try Data(contentsOf: Bundle.module.bundleURL.appendingPathComponent("Datos/\(n)"))
    }
    static func json(_ n: String) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: file(n)) as! [String: Any]
    }
    private func points(_ v: Any?) -> [[GeoPoint]] {
        (v as? [[[Any]]] ?? []).map { $0.map { p in GeoPoint((p[0] as! NSNumber).doubleValue, (p[1] as! NSNumber).doubleValue, (p[2] as? NSNumber)?.doubleValue, (p[3] as? NSNumber)?.doubleValue) } }
    }
    private func same(_ a: [[GeoPoint]], _ b: [[GeoPoint]], _ f: String) {
        XCTAssertEqual(a.map(\.count), b.map(\.count), f)
        for (p, q) in zip(a.flatMap { $0 }, b.flatMap { $0 }) {
            XCTAssertEqual(p.lat, q.lat, accuracy: 1e-9, f); XCTAssertEqual(p.lon, q.lon, accuracy: 1e-9, f)
            XCTAssertEqual(p.ele ?? -9999, q.ele ?? -9999, accuracy: 1e-6, f); XCTAssertEqual(p.time ?? 0, q.time ?? 0, accuracy: 0.5, f)
        }
    }

    func testSameAsWeb() throws {
        let all = try Self.json("compartir-archivos.json")
        for f in ["ruta.gpx", "plan.gpx", "linea.kml", "tiempos.kml", "reloj.fit", "propia.gpx"] {
            let e = all[f] as! [String: Any]
            let g = try RouteFiles.read(data: Self.file("compartir-\(f)"), name: f)
            XCTAssertEqual(g.name, e["name"] as? String, f)
            XCTAssertEqual(g.notes, e["notes"] as? String ?? "", f)
            XCTAssertEqual(g.typeHint, e["typeHint"] as? String, f)
            XCTAssertEqual(g.difficulty?.rawValue, e["difficulty"] as? String, f)
            same(g.segments, points(e["segments"]), f)
            let w = e["waypoints"] as! [[String: Any]]
            XCTAssertEqual(g.waypoints.map(\.name), w.map { $0["name"] as! String }, f)
            XCTAssertEqual(g.waypoints.map(\.desc), w.map { $0["desc"] as! String }, f)
            XCTAssertEqual(g.waypoints.map(\.type.rawValue), w.map { $0["type"] as! String }, f)
            XCTAssertEqual(g.waypoints.map { $0.time ?? 0 }, w.map { ($0["time"] as? NSNumber)?.doubleValue ?? 0 }, f)
            let ph = e["photos"] as! [[String: Any]]
            XCTAssertEqual(g.photos.map(\.id), ph.map { $0["id"] as! String }, f)
            XCTAssertEqual(g.photos.map { $0.time ?? 0 }, ph.map { ($0["time"] as? NSNumber)?.doubleValue ?? 0 }, f)
            // El archivo que se exporta es idéntico al de la web.
            var r = Route(name: g.name, sport: .correr, source: .imported, startedAt: nil, segments: g.segments, waypoints: g.waypoints)
            r.notes = g.notes; r.difficulty = g.difficulty
            XCTAssertEqual(RouteFiles.gpx(r), e["gpx"] as? String, f)
        }
    }

    func testOwnFileRoundTrip() throws {
        let text = try Self.json("compartir-archivos.json")["propiaTexto"] as! String
        let g = try RouteFiles.read(data: Data(text.utf8), name: "x.gpx")
        var r = Route(name: g.name, sport: .bici, source: .recorded, startedAt: IsoTime.parse("2026-12-05T13:00:01.007Z"), segments: g.segments, waypoints: g.waypoints)
        r.notes = g.notes; r.difficulty = g.difficulty; r.photos = g.photos
        r.waypoints[0].name = ""
        XCTAssertEqual(RouteFiles.gpx(r, photos: true), text)
        XCTAssertFalse(RouteFiles.gpx(r).contains("gt:foto"))
    }

    func testParseMakesARoute() throws {
        let r = try RouteFiles.parse(data: Self.file("compartir-ruta.gpx"), name: "ruta.gpx")
        XCTAssertEqual(r.sport, .correr); XCTAssertEqual(r.source, .imported)
        XCTAssertEqual(r.stats.distance, ((try Self.json("compartir-archivos.json")["ruta.gpx"] as! [String: Any])["stats"] as! [String: Any])["distance"] as! Double, accuracy: 1e-6)
        let f = try RouteFiles.parse(data: Self.file("compartir-reloj.fit"), name: "Vuelta en bici.FIT")
        XCTAssertEqual(f.name, "Vuelta en bici"); XCTAssertEqual(f.sport, .bici); XCTAssertNotNil(f.startedAt)
    }

    func testCompressed() throws {
        let kml = try RouteFiles.read(data: Self.file("compartir-linea.kml"), name: "a.kml")
        let kmz = try RouteFiles.read(data: Self.file("compartir-linea.kmz"), name: "a.kmz")
        XCTAssertEqual(kml.segments, kmz.segments); XCTAssertEqual(kml.name, kmz.name)
        let gz = try RouteFiles.parse(data: Self.file("compartir-ruta.gpx.gz"), name: "12345.gpx.gz")
        XCTAssertEqual(gz.segments, try RouteFiles.read(data: Self.file("compartir-ruta.gpx")).segments)
        // Cortado en cualquier parte: avisa y no se cierra.
        for f in ["compartir-linea.kmz", "compartir-ruta.gpx.gz"] {
            let d = try Self.file(f)
            for n in stride(from: 1, to: d.count, by: 97) { XCTAssertThrowsError(try RouteFiles.read(data: d.prefix(n), name: f)) { XCTAssert($0 is RouteFileError) } }
        }
    }

    func testBadFiles() throws {
        func message(_ s: String, _ n: String) -> String {
            do { _ = try RouteFiles.read(data: Data(s.utf8), name: n); return "ok" } catch { return error.localizedDescription }
        }
        XCTAssertEqual(message("", "a.gpx"), "El archivo está vacío.")
        XCTAssertEqual(message("hola", "a.gpx"), "El archivo no es un GPX válido.")
        XCTAssertEqual(message("<gpx><trk><trkseg>", "a.gpx"), "El archivo no es un GPX válido.")
        XCTAssertEqual(message("<!DOCTYPE html><html><body>x</body></html>", "a.gpx"), "El archivo no es un GPX, KML ni FIT.")
        XCTAssertEqual(message("<gpx></gpx>", "a.gpx"), "El GPX no tiene ruta ni puntos.")
        XCTAssertEqual(message("<kml><Document/></kml>", "a.kml"), "El KML no tiene ruta ni puntos.")
        XCTAssertEqual(message("nada", "a.fit"), "El archivo no es un FIT válido.")
        // FIT cortado o con basura: puntos parciales o un aviso, nunca se cierra.
        let fit = [UInt8](try Self.file("compartir-reloj.fit"))
        for n in stride(from: 1, to: fit.count, by: 13) { _ = try? RouteFiles.read(data: Data(fit.prefix(n)), name: "a.fit") }
        XCTAssertGreaterThan(try RouteFiles.read(data: Data(fit.prefix(500)), name: "a.fit").segments[0].count, 10)
        var seed: UInt64 = 7
        for _ in 0..<400 {
            var b = fit
            for _ in 0..<6 { seed = seed &* 6364136223846793005 &+ 1442695040888963407; b[14 + Int(seed >> 33) % (b.count - 14)] = UInt8(truncatingIfNeeded: seed >> 20) }
            _ = try? RouteFiles.read(data: Data(b), name: "a.fit")
        }
    }

    // Letras raras: Latin-1, UTF-16, espacios antes del encabezado y prefijos.
    func testEncodings() throws {
        let body = "<gpx><trk><name>Río Ñandú</name><trkseg><trkpt lat=\"9\" lon=\"-84\"/><trkpt lat=\"9.1\" lon=\"-84\"/></trkseg></trk></gpx>"
        let latin = ("<?xml version=\"1.0\" encoding=\"ISO-8859-1\"?>" + body).data(using: .isoLatin1)!
        let utf16 = ("<?xml version=\"1.0\" encoding=\"UTF-16\"?>" + body).data(using: .utf16)!
        for d in [latin, utf16, Data(("\n  <?xml version=\"1.0\"?>" + body).utf8), Data([0xEF, 0xBB, 0xBF]) + Data(body.utf8)] {
            XCTAssertEqual(try RouteFiles.read(data: d, name: "a.gpx").name, "Río Ñandú")
        }
        let p = body.replacingOccurrences(of: "</", with: "</g:").replacingOccurrences(of: "<([a-z])", with: "<g:$1", options: .regularExpression).replacingOccurrences(of: "<g:gpx>", with: "<g:gpx xmlns:g=\"u\">")
        XCTAssertEqual(try RouteFiles.read(data: Data(p.utf8), name: "a.gpx").segments.first?.count, 2)
    }

    func testBigFile() throws {
        let pts: [GeoPoint] = (0..<120_000).map { (i: Int) -> GeoPoint in
            let k = Double(i)
            return GeoPoint(9 + k * 1e-5, -84 + sin(k / 500) * 0.01, 1000 + Double(i % 900), 1.75e12 + k * 1000)
        }
        let t0 = Date()
        let text = RouteFiles.gpx(Route(name: "Larga", sport: .bici, source: .recorded, startedAt: pts[0].time, segments: [pts], stats: RouteStats()))
        let t1 = Date()
        let r = try RouteFiles.parse(data: Data(text.utf8), name: "larga.gpx")
        XCTAssertEqual(r.segments[0].count, pts.count); XCTAssertEqual(r.sport, Sport.bici)
        XCTAssertEqual(r.segments[0].last?.time, pts.last?.time)
        print("GPX de \(text.utf8.count / 1_000_000) MB: escribir \(t1.timeIntervalSince(t0)) s, leer \(Date().timeIntervalSince(t1)) s")
    }

    func testTimes() {
        XCTAssertEqual(IsoTime.parse("2026-12-05T13:00:01.007Z"), 1796475601007)
        XCTAssertEqual(IsoTime.parse("2026-12-05T07:00:01-06:00"), 1796475601000)
        XCTAssertEqual(IsoTime.parse("1970-01-01"), 0)
        XCTAssertNil(IsoTime.parse("ayer")); XCTAssertNil(IsoTime.parse("2026-13-05T00:00:00Z"))
        for t in [0.0, 951782400000, 1709164800123, -1000, 4102444799999] { XCTAssertEqual(IsoTime.parse(IsoTime.text(t)), t) }
        XCTAssertEqual(IsoTime.text(951782400000), "2000-02-29T00:00:00.000Z")
    }

    func testFileName() {
        func n(_ s: String) -> String { RouteFiles.fileName(Route(name: s, sport: .bici, source: .demo, startedAt: nil, segments: [], stats: RouteStats()), "gpx") }
        XCTAssertEqual(n("Cerro  Chirripó: día 1/2"), "Cerro-Chirripó-día-12.gpx"); XCTAssertEqual(n("***"), "ruta.gpx")
    }

    func testDemo() throws {
        let d = try Self.json("compartir-archivos.json")["demo"] as! [String: Any], s = d["stats"] as! [String: Double]
        let r = DemoRoutes.colors
        XCTAssertEqual(r.stats.distance, s["distance"]!, accuracy: 1e-6); XCTAssertEqual(r.stats.gain, s["gain"]!, accuracy: 1e-6)
        XCTAssertEqual(r.stats.movingTime, s["movingTime"]!, accuracy: 0.01)
        XCTAssertEqual(r.segments[0].map { $0.time! - r.startedAt! }, d["dt"] as! [Double])
        XCTAssertEqual(r.waypoints.compactMap(\.sample), [1, 3, 5])
        let p = DemoRoutes.withPhotos(r)
        XCTAssertEqual(p?.waypoints.count, 6); XCTAssertEqual(p?.demo, true)
    }
}
