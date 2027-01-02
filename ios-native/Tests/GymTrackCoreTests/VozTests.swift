import XCTest
@testable import GymTrackCore

// Las frases salen con los mismos pedazos que en la web (Datos/voz.mjs).
final class VozTests: XCTestCase {
    private struct Datos: Decodable { var keys: [String], cases: [String: [String]], none: [String] }
    func testPedazos() throws {
        let u = try XCTUnwrap(Bundle.module.url(forResource: "voz", withExtension: "json", subdirectory: "Datos"))
        let d = try JSONDecoder().decode(Datos.self, from: Data(contentsOf: u)), keys = Set(d.keys)
        XCTAssertGreaterThan(d.cases.count, 3000)
        for (t, p) in d.cases { XCTAssertEqual(VoicePieces.of(t, has: keys.contains), p, t) }
        for t in d.none { XCTAssertNil(VoicePieces.of(t, has: keys.contains), t) }
    }
    // Lo que dice la app del iPhone, que arma sus propias frases.
    func testFrases() throws {
        let u = try XCTUnwrap(Bundle.module.url(forResource: "voz", withExtension: "json", subdirectory: "Datos"))
        let keys = Set(try JSONDecoder().decode(Datos.self, from: Data(contentsOf: u)).keys)
        var say = (0...900).map { Apnea.spoken(Double($0)) } + stride(from: 0, to: 12_000, by: 7).map { RunText.spokenTime(Double($0)) }
        say += stride(from: 50.0, to: 42_200, by: 50).map(RunText.spokenMeters) + RunWorkouts.ready.flatMap(\.steps).map(\.spoken)
        for (type, n) in [(ApneaType.co2, 3), (.o2, 3)] {
            var r = ApneaRun(table: type, record: 120, rounds: Array(repeating: ApneaRound(breathe: 30, hold: 30), count: n), prefs: ApneaPrefs())
            while r.phase != nil { say.append(r.phrase); guard r.advance(r.phaseStart.addingTimeInterval(200)) else { break } }
        }
        for t in say { XCTAssertNotNil(VoicePieces.of(t, has: keys.contains), t) }
    }
}
