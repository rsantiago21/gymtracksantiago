import XCTest
@testable import GymTrackCore

// Casos raros que perdían datos o dejaban una ruta sin subir.
final class RutasRevisionTests: XCTestCase {
    func testFilaSiempreEntraEnLaTabla() {
        var r = Route(name: String(repeating: "👨‍👩‍👧‍👦", count: 80), sport: .bici, source: .imported, startedAt: nil,
                      segments: [[GeoPoint(9.9, -84, 10, 5000), GeoPoint(9.91, -84, 20, 1000)]])
        XCTAssertLessThan(r.stats.totalTime, 0)                 // horas al revés
        r.stats.gain = 5e7
        let row = RouteCloud.row(r, uid: "yo", now: 1_798_600_000_000)
        XCTAssertEqual(row["total_s"].number, 0); XCTAssertLessThan(row["gain_m"].number ?? .infinity, 1_000_000)
        XCTAssertLessThanOrEqual(row["name"].string?.unicodeScalars.count ?? 999, 120)
    }

    func testUnPuntoMaloNoBorraLosDemas() throws {
        let j: JSON = ["id": "abc", "waypoints": [["id": "a", "lat": 9.9, "lon": -84], ["id": "b", "lat": nil], ["id": "c", "lat": 9.8, "lon": -84, "photo": nil, "type": "raro"]]]
        let r = try XCTUnwrap(RouteCloud.light(j))
        XCTAssertEqual(r.waypoints.map(\.id), ["a", "c"]); XCTAssertEqual(r.waypoints[1].type, .otro)
        XCTAssertEqual(RouteCloud.light(["id": "abc", "waypoints": nil, "preview": nil])?.segments.count, 0)
    }

    // Lo escrito sin señal en una ruta que todavía no tenía el archivo completo.
    func testLoCambiadoAcaGana() throws {
        var file = RouteFile()
        file.notes = "vieja"; file.difficulty = .facil; file.segments = DemoRoutes.colors.segments; file.photos = [RoutePhoto(id: "f1")]
        var light = DemoRoutes.colors; light.light = true
        XCTAssertEqual(RouteCloud.full(light, file: file).notes, "vieja"); XCTAssertEqual(RouteCloud.full(light, file: file).difficulty, .facil)
        light.notes = "nueva"; light.difficulty = .dificil; light.photos = [RoutePhoto(id: "f2")]
        let r = RouteCloud.full(light, file: file)
        XCTAssertEqual(r.notes, "nueva"); XCTAssertEqual(r.difficulty, .dificil)
        XCTAssertEqual(r.photos.map(\.id), ["f1", "f2"]); XCTAssertEqual(r.photos.map(\.photoSynced), [true, false])
    }

    func testArchivoSinDatosDeVerdad() throws {
        let g = """
        <gpx version="1.1"><trk><trkseg><trkpt lat="0" lon="0"><ele>5</ele></trkpt><trkpt lat="9.9" lon="-84"><ele>-32768</ele></trkpt>\
        <trkpt lat="9.901" lon="-84"><ele>1e300</ele></trkpt><trkpt lat="9.902" lon="-84"><ele>1500</ele></trkpt></trkseg></trk></gpx>
        """
        let r = try RouteFiles.parse(data: Data(g.utf8), name: "raro.gpx")
        XCTAssertEqual(r.segments[0].count, 3); XCTAssertEqual(r.segments[0].map(\.ele), [nil, nil, 1500]); XCTAssertLessThan(r.stats.distance, 300)
        XCTAssertThrowsError(try RouteFiles.parse(data: Data(#"<gpx><trk><trkseg><trkpt lat="0" lon="0"/></trkseg></trk></gpx>"#.utf8), name: "a.gpx"))
    }

    func testPedazosDanados() {
        let page = Data("<html>".utf8)
        for e in ["pbf", "png", "jpg"] { XCTAssertFalse(Tiles.looksValid(page, ext: e)); XCTAssertFalse(Tiles.looksValid(Data(), ext: e)) }
        XCTAssertTrue(Tiles.looksValid(Data([0x89, 0x50, 0x4E, 0x47, 1]), ext: "png")); XCTAssertTrue(Tiles.looksValid(Data([0xFF, 0xD8, 0xFF]), ext: "jpg"))
        XCTAssertTrue(Tiles.looksValid(Data([0x1A, 0x47]), ext: "pbf"))
    }

    // Doce horas caminando: los números siguen bien y el borrador no crece de más.
    func testRutaDeMuchasHoras() throws {
        let t = RouteTrack(), t0 = 1_798_600_000_000.0, hours = 12
        t.start(sport: .senderismo, autoPause: false, now: t0)
        for s in 0..<(hours * 3600) {
            let now = t0 + Double(s) * 1000
            t.feed(GpsReading(lat: 9.9 + Double(s) * 1.0 / 110_540, lon: -84, ele: 1000, acc: 5, altAcc: 5, speed: 1, time: now), baro: 100 * sin(Double(s) / 3600 * .pi))
            if s % 3600 == 3599 { t.pause(now: now); t.resume(now: now) }
        }
        let end = t0 + Double(hours) * 3_600_000
        let d = try XCTUnwrap(t.draft(now: end, guide: nil)), size = try JSONEncoder().encode(d).count
        XCTAssertLessThan(size, 3_000_000)
        let r = try XCTUnwrap(t.finish(name: "Larga", now: end))
        XCTAssertEqual(r.stats.distance, 43_100, accuracy: 700); XCTAssertEqual(r.stats.totalTime, 43_200, accuracy: 2)
        XCTAssertEqual(r.stats.gain, 1200, accuracy: 80)
    }
}
