// Lo que muestran los widgets de la pantalla de inicio, día por día.
import XCTest
@testable import GymTrackCore

final class WidgetTests: XCTestCase {
    // Miércoles 30 de diciembre de 2026.
    private func at(_ iso: String, _ hour: Double = 12) -> Date { Dates.startOfDay(Dates.day(iso)!).addingTimeInterval(hour * 3600) }
    private func make(_ workouts: [(String, String)] = [], apnea: ApneaData = ApneaData(), now: String = "2026-12-30") -> WidgetSnapshot {
        var db = Database()
        db.exercises = [Exercise(id: 1, name: "Press de banca"), Exercise(id: 2, name: "Remo con barra")]
        db.routines = [Routine(id: 1, name: "Empuje", scheduledDay: "monday, wednesday", exerciseIds: [1, 99]),
                       Routine(id: 2, name: "Jalón", scheduledDay: "friday", exerciseIds: [2, 1]), Routine(id: 3, name: "Suelta")]
        db.workouts = workouts.enumerated().map { i, w in
            Workout(id: "\(i)", name: w.1, date: at(w.0, 18), durationMinutes: 50, ex: [WorkoutBlock(exerciseId: 1, name: "Press de banca", sets: [SetRecord(w: 20, reps: 10, kind: .warmup), SetRecord(w: 60, reps: 8)])])
        }
        return WidgetSnapshot(db: db, settings: Settings(raw: ["weeklySessionGoal": 3, "accent": "#ffffff"]), apnea: apnea, now: at(now))
    }

    func testTraining() {
        let d = make().day(at("2026-12-30"))
        XCTAssertEqual(d.kind, .training)
        XCTAssertEqual(d.title, "Empuje"); XCTAssertEqual(d.detail, "1 ejercicio")      // el 99 no existe
        XCTAssertEqual(d.next, "Sigue: Jalón, viernes")
        XCTAssertEqual(d.week.map(\.planned), [true, false, true, false, true, false, false])
        XCTAssertEqual(d.week.firstIndex { $0.today }, 2)
        XCTAssertEqual(d.countText, "0 de 3"); XCTAssertEqual(d.streakText, "")
    }
    func testDoneThenNextDayAlone() {
        let s = make([("2026-12-30", "Empuje"), ("2026-12-28", "Empuje"), ("2026-12-22", "Jalón"), ("2026-12-01", "Vieja")])
        let today = s.day(at("2026-12-30", 20))
        XCTAssertEqual(today.kind, .done); XCTAssertEqual(today.detail, "1 serie · 50 min")
        XCTAssertEqual(today.count, 2); XCTAssertEqual(today.streak, 2); XCTAssertEqual(today.streakText, "2 semanas seguidas")
        XCTAssertEqual(s.done.count, 3)                                                  // la vieja no va
        // Al día siguiente, sin abrir la app: descanso y qué sigue.
        let next = s.day(at("2026-12-31", 0))
        XCTAssertEqual(next.kind, .rest); XCTAssertEqual(next.detail, "Sigue: Jalón, mañana"); XCTAssertEqual(next.count, 2)
        // El lunes empieza otra semana; la racha sigue. Una semana entera sin entrenar la corta.
        let monday = s.day(at("2027-01-04", 0))
        XCTAssertEqual(monday.kind, .training); XCTAssertEqual(monday.count, 0); XCTAssertEqual(monday.streak, 2)
        XCTAssertTrue(monday.week.allSatisfy { !$0.done })
        XCTAssertEqual(s.day(at("2027-01-11", 0)).streak, 0)
    }
    func testTwoRoutinesSameDay() {
        var s = make([("2026-12-30", "Empuje")])
        s.plans["wednesday"]?.append(.init(name: "Estirar arriba", exercises: ["Estirar pecho"]))
        XCTAssertEqual(s.day(at("2026-12-30")).detail, "Falta: Estirar arriba")
        s.done.insert(.init(day: "2026-12-30", name: "Estirar arriba", sets: 6, minutes: nil), at: 0)
        XCTAssertEqual(s.day(at("2026-12-30")).detail, "7 series · 50 min")
        s.done = [.init(day: "2026-12-30", name: "Empuje + Estirar arriba", sets: 9, minutes: 70)]
        XCTAssertEqual(s.day(at("2026-12-30")).detail, "9 series · 70 min")
        s.done = [.init(day: "2026-12-30", name: "Entreno libre", sets: 3, minutes: 20)]
        XCTAssertEqual(s.day(at("2026-12-30")).detail, "3 series · 20 min")
    }
    func testApnea() {
        var a = ApneaData()
        a.plan = ApneaPlan(days: ["wednesday", "thursday"])
        XCTAssertEqual(make(apnea: a).day(at("2026-12-30")).apneaLine, "Apnea: Tabla CO2")
        let only = make(apnea: a).day(at("2026-12-31"))
        XCTAssertEqual(only.kind, .apnea); XCTAssertEqual(only.title, "Apnea"); XCTAssertEqual(only.detail, "Tabla CO2"); XCTAssertNil(only.apneaLine)
        a.add(ApneaSession(type: .co2, record: 90, rounds: [ApneaResult(breathe: 60, hold: 40, held: 40, full: true)], stopped: false, date: at("2026-12-30", 9)))
        let s = make(apnea: a)
        XCTAssertEqual(s.day(at("2026-12-30")).apneaLine, "Apnea hecha")
        XCTAssertEqual(s.day(at("2026-12-31")).detail, "Tabla O2")
    }
    func testMomentsAndFile() throws {
        let m = WidgetSnapshot.moments(from: at("2026-12-30", 15))
        XCTAssertEqual(m.count, 8); XCTAssertEqual(m[1], at("2026-12-31", 0)); XCTAssertEqual(m, m.sorted())
        let s = make([("2026-12-28", "Empuje")])
        XCTAssertEqual(try JSONDecoder().decode(WidgetSnapshot.self, from: JSONEncoder().encode(s)), s)
    }
    func testLinks() {
        for l in WidgetLink.allCases { XCTAssertEqual(WidgetLink(l.url), l) }
        XCTAssertNil(WidgetLink(URL(fileURLWithPath: "/x/hoy.gpx"))); XCTAssertNil(WidgetLink(URL(string: "gymtrack://otra")!))
    }
}
