import XCTest
@testable import GymTrackCore

final class RecordatoriosTests: XCTestCase {
    private func at(_ h: Int, _ m: Int = 0) -> Date {              // sábado 2 de enero de 2027
        Dates.calendar.date(from: DateComponents(year: 2027, month: 1, day: 2, hour: h, minute: m))!
    }
    private func log(_ meals: String..., day: String = "2027-01-02") -> Food.Log {
        var l = Food.Log()
        l.entries = meals.map { Food.Entry(date: day, meal: $0, createdAt: nil, what: Food.Eaten(name: "x")) }
        return l
    }

    func testComidasYHoras() {
        var l = Food.Log(), r = Food.Reminders()
        XCTAssertEqual(r.list(l).map(\.name), ["Desayuno", "Almuerzo", "Merienda", "Cena"])
        XCTAssertEqual(r.list(l).map(\.minutes), [480, 750, 960, 1170])
        l.plan = Food.MealPlan(meals: 5)
        XCTAssertEqual(r.list(l).map(\.name), ["Desayuno", "Media mañana", "Almuerzo", "Merienda", "Cena"])
        XCTAssertEqual(r.list(l)[1].minutes, 615)                  // entre el desayuno y el almuerzo
        r.set(r.list(l)[2], minutes: 800); r.set(r.list(l)[4], on: false)
        l.plan = nil                                               // lo cambiado sigue igual sin el plan
        XCTAssertEqual(r.list(l).map(\.minutes), [480, 800, 960, 1170])
        XCTAssertEqual(r.list(l).map(\.on), [true, true, true, false])
        XCTAssertEqual(Food.Reminders.usual(["Pre entreno", "Post entreno"]), [480, 600])
        XCTAssertEqual(Food.Reminders.usual(["Batido", "Desayuno", "Cena", "Antes de dormir"]), [360, 480, 1170, 1290])
    }
    func testPlanPegado() {
        var l = Food.Log(); l.plan = Food.MealPlan(kind: .text)
        func day(_ on: [Int], _ m: [String]) -> Food.TextPlan.Day { .init(on: on, label: "", meals: m.map { .init(name: $0, items: []) }) }
        l.plan?.text = .init(start: "2027-01-01", days: [day([0], ["Desayuno", "cena"]), day([5], ["desayuno", "Cena", "Batido"])])
        XCTAssertEqual(Food.Reminders().list(l).map(\.name), ["Desayuno", "Cena", "Batido"])
        l.plan?.text = .init(start: "2027-01-01", days: [])        // sin comidas: las de siempre
        XCTAssertEqual(Food.Reminders().list(l).count, 4)
    }
    func testApagadosNoAvisan() {
        var r = Food.Reminders()
        XCTAssertTrue(r.notices(log()).isEmpty)
        r.on = true
        XCTAssertEqual(r.notices(log(), now: at(9)).count, 28)
        r.set(r.list(log())[0], on: false)
        XCTAssertFalse(r.notices(log(), now: at(9)).contains { $0.meal == "Desayuno" })
    }
    // Lo ya anotado no avisa hoy, pero sí los otros días y la semana que viene.
    func testYaAnotada() {
        var r = Food.Reminders(); r.on = true
        let l = r.notices(log("almuerzo"), now: at(11))
        let once = l.filter { !$0.repeats }
        XCTAssertEqual(once.map(\.meal), ["Almuerzo"]); XCTAssertEqual(once.first?.weekday, 7)
        XCTAssertEqual(once.first?.when, DateComponents(year: 2027, month: 1, day: 9, hour: 12, minute: 30))
        XCTAssertEqual(l.filter { $0.meal == "Almuerzo" }.count, 7)
        XCTAssertEqual(once.first?.title, "Anotá tu almuerzo")
        // Si la hora ya pasó, el de siempre ya es para la otra semana. Lo de ayer no cuenta.
        XCTAssertTrue(r.notices(log("Almuerzo"), now: at(13)).allSatisfy(\.repeats))
        XCTAssertTrue(r.notices(log("Almuerzo", day: "2027-01-01"), now: at(11)).allSatisfy(\.repeats))
    }
    func testAvisosViejos() {
        var r = Food.Reminders(); r.on = true
        let s = r.stale(log("Desayuno"), now: at(13)).filter { $0.weekday == 7 }.map(\.slot)
        XCTAssertEqual(s, [0, 4, 5])                               // almuerzo, merienda y cena de hoy quedan
        XCTAssertEqual(r.stale(log(), now: at(13)).count, 6 * 6 + 2)
    }
    func testGuardar() throws {
        var r = Food.Reminders(); r.on = true; r.times = ["cena": 1200]; r.off = ["merienda"]
        XCTAssertEqual(try JSONDecoder().decode(Food.Reminders.self, from: JSONEncoder().encode(r)), r)
        XCTAssertEqual(try JSONDecoder().decode(Food.Reminders.self, from: Data("{}".utf8)), Food.Reminders())
    }
}
