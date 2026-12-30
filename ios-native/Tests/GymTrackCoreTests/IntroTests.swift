import XCTest
@testable import GymTrackCore

final class IntroTests: XCTestCase {
    func testSeArmaDelTroncoHaciaAfuera() {
        for far in [0.0, 0.4, 1] { XCTAssertEqual(IntroMotion.piece(0, far: far), 0); XCTAssertEqual(IntroMotion.piece(1, far: far), 1) }
        XCTAssertGreaterThan(IntroMotion.piece(0.4, far: 0), IntroMotion.piece(0.4, far: 0.8))
        var before = 0.0
        for i in 0...100 { let v = IntroMotion.piece(Double(i) / 100, far: 0.7); XCTAssertGreaterThanOrEqual(v, before); before = v }
        XCTAssertEqual(IntroMotion.piece(0.999, far: 1), 1, accuracy: 0.01)          // sin salto al final
    }
}
