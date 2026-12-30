import XCTest
@testable import GymTrackCore

final class DatosTests: XCTestCase {
    // Sube solo las entradas tocadas: lo que cambió la web mientras tanto queda.
    func testJuntarAjustes() {
        let base: JSON = ["1": ["n": 1], "2": ["n": 1], "3": ["n": 1]]
        let account: JSON = ["1": ["n": 5], "2": ["n": 1], "3": ["n": 1], "4": ["n": 1]]
        XCTAssertEqual(JSON.merge(base: base, account: account, phone: ["1": ["n": 1], "2": ["n": 9]]), ["1": ["n": 5], "2": ["n": 9], "4": ["n": 1]])
        XCTAssertEqual(JSON.merge(base: base, account: base, phone: ["2": ["n": 9]]), ["2": ["n": 9]])
        XCTAssertEqual(JSON.merge(base: .null, account: .null, phone: base), base)
        XCTAssertEqual(JSON.merge(base: "a", account: "b", phone: "c"), "c")
        XCTAssertEqual(JSON.merge(base: base, account: base, phone: .null), .null)
    }
    // Un número imposible no impide guardar lo demás ni cierra la app.
    func testNumerosImposibles() throws {
        let j: JSON = ["a": .number(.nan), "b": .number(.infinity), "c": 1.5]
        XCTAssertEqual(try JSONDecoder().decode(JSON.self, from: JSONEncoder().encode(j)), ["a": .null, "b": .null, "c": 1.5])
        XCTAssertFalse(Num.text(1e20).isEmpty); XCTAssertFalse(Num.text(.infinity).isEmpty); XCTAssertFalse(Num.grouped(.nan).isEmpty)
        XCTAssertEqual(Num.text(62.5), "62,5"); XCTAssertEqual(Num.grouped(12500), "12\u{00a0}500")
    }
}
