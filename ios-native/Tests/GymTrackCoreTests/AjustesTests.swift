import XCTest
@testable import GymTrackCore

final class AjustesTests: XCTestCase {
    private func file(_ name: String) throws -> JSON {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Datos"))
        return try JSONDecoder().decode(JSON.self, from: Data(contentsOf: url))
    }
    // El mismo azar que usa gen.mjs en la web.
    private func mulberry(_ seed: Int) -> TestData.Random {
        var s = UInt32(seed)
        return {
            s &+= 0x6D2B79F5
            var t = s
            t = (t ^ (t >> 15)) &* (t | 1)
            t ^= t &+ (t ^ (t >> 7)) &* (t | 61)
            return Double(t ^ (t >> 14)) / 4294967296
        }
    }
    override func setUp() { NSTimeZone.default = TimeZone(identifier: "UTC")! }
    override func tearDown() { NSTimeZone.resetSystemTimeZone() }
    private let now = Dates.parse("2026-12-30T15:20:00Z")!

    func testMismosDatosDePruebaQueLaWeb() throws {
        for c in try XCTUnwrap(file("ajustes-prueba").array) {
            let name = "\(c["cat"].string!) \(c["seed"].int!)"
            let ex = c["ex"].array!.map { Exercise(id: $0["id"].int!, userId: $0["mine"].bool! ? "yo" : nil, name: $0["name"].string!, type: $0["type"].string!) }
            let b = try XCTUnwrap(TestData.build(exercises: ex, settings: Settings(raw: ["archivedExercises": c["archived"]]), now: now, random: mulberry(c["seed"].int!)))
            XCTAssertEqual(b.bodyweight.map { [.string($0.date), .number($0.weight), JSON($0.bodyFat)] as [JSON] },
                           c["bodyweight"].array!.map { [$0["date"], $0["weight"], $0["body_fat_pct"]] }, name)
            XCTAssertEqual(b.measurements.count, c["measurements"].array!.count)
            for (m, j) in zip(b.measurements, c["measurements"].array!) {
                XCTAssertEqual(m.date, j["date"].string)
                for f in Measurement.fields { XCTAssertEqual(m.values[f], j[f].number, "\(name) \(f)") }
            }
            let w = c["workouts"].array!
            XCTAssertEqual(b.workouts.count, w.count, name)
            for (x, j) in zip(b.workouts, w) {
                XCTAssertEqual(x.name, j["name"].string); XCTAssertEqual(Dates.isoString(x.date), j["date"].string)
                XCTAssertEqual(x.durationMinutes, j["min"].int); XCTAssertEqual(x.notes, TestData.mark)
                XCTAssertEqual(x.ex.map(\.exerciseId), j["ex"].array!.map { $0["id"].int })
                for (b, k) in zip(x.ex, j["ex"].array!) {
                    XCTAssertEqual(b.sets.map { [.number($0.w), JSON($0.reps), .string($0.kind.rawValue), JSON($0.durationSec)] as [JSON] }, k["sets"].array!.map { $0.array! }, name)
                }
            }
            XCTAssertEqual(b.routines.map(\.name), c["routines"].array!.map { $0["name"].string! })
            XCTAssertEqual(b.routines.map(\.day), c["routines"].array!.map { $0["day"].string! })
            XCTAssertEqual(b.routines.map { $0.exercises.map(\.id) }, c["routines"].array!.map { $0["ex"].array!.map { $0.int! } })
            XCTAssertEqual(b.apneaRecords, c["apneaRecords"].array!, name)
            XCTAssertEqual(b.apneaSessions, c["apneaSessions"].array!, name)
        }
    }

    func testSinEjerciciosConocidos() { XCTAssertNil(TestData.build(exercises: [Exercise(id: 1, name: "Zzz")], settings: Settings())) }

    // Cargar y borrar deja los ajustes como estaban, sin tocar lo propio.
    func testBorrarSoloLoDePrueba() throws {
        let mine: JSON = ["id": "ap_mio", "date": "2026-12-01T10:00:00.000Z", "sec": 90]
        let before = Settings(raw: ["apnea": ["records": [mine], "sessions": [], "deleted": ["viejo"], "prefs": ["rounds": 6]],
                                    "routinePlans": ["7": ["enabled": true]], "routineSets": ["7": ["a": 1]], "units": "lb"]).raw
        var s = before
        let b = try XCTUnwrap(TestData.build(exercises: DemoData.database(now: now).exercises, settings: Settings(raw: s), now: now))
        let ids = TestData.addApnea(b, to: &s)
        XCTAssertEqual(ids.count, b.apneaRecords.count + b.apneaSessions.count)
        XCTAssertEqual(s["apnea"]["records"].array?.count, b.apneaRecords.count + 1)
        let plan = try XCTUnwrap(TestData.cyclePlan(b, now: now))
        XCTAssertEqual(plan.index, 2); XCTAssertEqual(plan.plan["startDate"], "2026-12-10")
        XCTAssertGreaterThan(plan.plan["refs"].object?.count ?? 0, 3)
        s["routinePlans"]["31"] = plan.plan
        s["testData"] = ["createdAt": "2026-12-30T15:20:00.000Z", "routines": [31], "workouts": [900]]

        XCTAssertEqual(TestData.clear(&s, routineIds: ["31", "32"]), ids.count)
        XCTAssertEqual(s["apnea"]["deleted"].array?.count, ids.count + 1)
        s["apnea"]["deleted"] = ["viejo"]
        XCTAssertEqual(s, before)
        // Sin nada de prueba no cambia nada (no se sube la apnea por gusto).
        XCTAssertEqual(TestData.clear(&s, routineIds: ["32"]), 0); XCTAssertEqual(s, before)
    }

    func testQueHayCargado() {
        var db = Database()
        XCTAssertFalse(TestData.info(db, Settings()).exists)
        db.workouts = [Workout(id: "5", name: "A", date: now, notes: TestData.mark), Workout(id: "6", name: "B", date: now), Workout(id: "7", name: "C", date: now)]
        db.routines = [Routine(id: 1, name: "Lunes · Empuje (prueba)"), Routine(id: 2, name: "Mía"), Routine(id: 3, name: "Otra")]
        let s = Settings(raw: ["testData": ["workouts": [6], "routines": [3, 9]]])
        XCTAssertEqual(TestData.info(db, s), .init(exists: true, createdAt: nil, workouts: 2))
        XCTAssertEqual(TestData.routineIds(db), ["1"]); XCTAssertEqual(TestData.goneRoutineIds(db, s), ["9"])
    }

    func testPerfilYMetas() {
        let mine = UserProfile(sex: "f", heightCm: 165)
        let (p, f) = TestData.fill(mine)
        XCTAssertEqual(p.sex, "f"); XCTAssertEqual(p.heightCm, 165); XCTAssertEqual(f, ["birthdate", "activity_level", "goal"])
        let (g, gf) = TestData.fill(UserGoals(targetWeightKg: 60))
        XCTAssertEqual(gf, ["target_body_fat_pct"])
        let s = Settings(raw: ["testData": ["profileFields": .array(f.map(JSON.string)), "goalFields": .array(gf.map(JSON.string))]])
        XCTAssertEqual(TestData.undo(p, s), mine); XCTAssertEqual(TestData.undo(g, s), UserGoals(targetWeightKg: 60))
        var changed = p; changed.goal = "lose_fat"                     // lo cambió él: se respeta
        XCTAssertEqual(TestData.undo(changed, s).goal, "lose_fat")
    }

    func testContextoDelCoach() throws {
        let j = try file("ajustes-coach")
        XCTAssertEqual(CoachText.context(Database()), j["vacio"].string)
        var db = Database()
        db.exercises = [Exercise(id: 1, name: "Press de banca"), Exercise(id: 2, name: "Fondos"), Exercise(id: 3, name: "Plancha")]
        db.profile = UserProfile(sex: "m", birthdate: "1998-06-15", heightCm: 176.5, activityLevel: "moderate")
        db.bodyweight = [78.3, 78.65, 78.9, 79.2, 79.5, 79.8].enumerated().map { BodyweightLog(id: "", weight: $1, date: "2026-12-0\($0 + 1)") }
        db.routines = [Routine(id: 1, name: "Empuje", scheduledDay: "monday", exerciseIds: [1, 2]), Routine(id: 2, name: "Vacía")]
        db.workouts = (1...6).reversed().map { i in
            Workout(id: "\(i)", name: "Día \(i)", date: Dates.parse("2026-12-1\(i)T18:30:00.000Z")!, ex: [
                WorkoutBlock(exerciseId: 1, name: "Press de banca", sets: [SetRecord(w: 40, reps: 10, kind: .warmup), SetRecord(w: 62.5, reps: 8), SetRecord(w: 43.75, reps: 12, kind: .drop), SetRecord(w: 60, kind: .failure)]),
                WorkoutBlock(exerciseId: 3, name: "Plancha", sets: [SetRecord()])])
        }
        db.goals = UserGoals(targetWeightKg: 76)
        XCTAssertEqual(CoachText.context(db, now: now), j["lleno"].string)
    }

    // Las mismas frases que da coachToday de la web.
    func testFechaDelCoach() throws {
        func at(_ d: Int, _ h: Int, _ m: Int, month: Int = 12, year: Int = 2026) -> Date { Dates.calendar.date(from: DateComponents(year: year, month: month, day: d, hour: h, minute: m))! }
        func text(_ day: String, _ hour: String) -> String { "Hoy es \(day). La conversación de hoy empezó a las \(hour) (hora del usuario). Guiate por esta fecha, aunque antes en el chat aparezca otra." }
        XCTAssertEqual(CoachText.today([], now: at(30, 17, 48)), text("miércoles 30 de diciembre de 2026", "17:48"))
        // Uno de ayer no cuenta; el primero de hoy deja fija la hora.
        var chat = [CoachMessage(role: "user", text: "a", at: at(29, 22, 0)), CoachMessage(role: "assistant", text: "Hoy es sábado", at: at(30, 8, 0)),
                    CoachMessage(role: "user", text: "b", at: at(30, 8, 5)), CoachMessage(role: "user", text: "c", at: at(30, 12, 0))]
        XCTAssertEqual(CoachText.today(chat, now: at(30, 23, 59)), text("miércoles 30 de diciembre de 2026", "08:05"))
        // Cambia el día: fecha nueva. También con muchos mensajes de por medio.
        XCTAssertEqual(CoachText.today(chat, now: at(31, 0, 1)), text("jueves 31 de diciembre de 2026", "00:01"))
        chat += (0..<40).map { CoachMessage(role: $0 % 2 == 0 ? "user" : "assistant", text: "\($0)", at: at(30, 13, $0)) }
        XCTAssertTrue(CoachText.today(chat, now: at(30, 14, 0)).contains("08:05"))
        XCTAssertEqual(CoachText.today(chat, now: at(3, 9, 7, month: 1, year: 2027)), text("domingo 3 de enero de 2027", "09:07"))
        // Una conversación guardada antes de este cambio se sigue abriendo.
        let old = try JSONDecoder().decode([CoachMessage].self, from: Data(#"[{"id":"1","role":"user","text":"hola"}]"#.utf8))
        XCTAssertNil(old[0].at); XCTAssertEqual(CoachText.today(old, now: at(30, 17, 48)), text("miércoles 30 de diciembre de 2026", "17:48"))
    }

    // Las reglas son las mismas en la web y aquí ("reglas" es COACH_RULES de coach.js).
    func testReglasDelCoach() throws {
        XCTAssertEqual(CoachText.rules, try file("ajustes-coach")["reglas"].string)
    }

    func testRespuestaLegible() {
        XCTAssertEqual(CoachText.tidy("## Plan **A**\n* uno\n  - dos\n*énfasis* #1\n**x**"), "**Plan A**\n• uno\n  • dos\n*énfasis* #1\n**x**")
    }

    func testPedidoYErroresDelCoach() {
        let many = (0..<30).map { CoachMessage(role: $0 % 2 == 0 ? "assistant" : "user", text: "\($0)") }
        let b = CoachText.body(many, context: "c")
        XCTAssertEqual(b["messages"][0], ["role": "user", "text": "11"]); XCTAssertEqual(b["messages"].array?.count, 19)
        for m in ["Falta el secreto GEMINI_API_KEY en Supabase", "missing secret"] {
            XCTAssertTrue(CoachText.error(status: 500, message: m).contains("falta el secreto GEMINI_API_KEY"))
        }
        XCTAssertTrue(CoachText.error(status: 401, message: "x").hasPrefix("Tu sesión venció"))
        XCTAssertEqual(CoachText.error(status: 502, message: "Error del modelo\n cuota"), "El coach respondió con un error (502: Error del modelo cuota). Probá de nuevo en un rato.")
        XCTAssertEqual(CoachText.error(status: 500, message: "Error 500"), "El coach respondió con un error (500). Probá de nuevo en un rato.")
        XCTAssertTrue(CoachText.error(status: nil, message: "offline").contains("Revisá tu internet"))
    }
}
