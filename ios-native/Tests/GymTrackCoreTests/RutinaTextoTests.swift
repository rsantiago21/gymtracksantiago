import XCTest
@testable import GymTrackCore

// Entrenos escritos: lo mismo que lee la web (Datos/texto.mjs).
final class RutinaTextoTests: XCTestCase {
    private static func file(_ n: String) -> JSON {
        let url = Bundle.module.url(forResource: "Datos/\(n)", withExtension: "json")!
        return try! JSONDecoder().decode(JSON.self, from: Data(contentsOf: url))
    }
    private static let web = file("texto-web"), cases = file("texto-casos")
    private static let catalog = cases["catalog"].array!.map { RoutineText.Entry(name: $0["name"].string!, type: $0["type"].string!, mine: $0["mine"].bool!, also: $0["also"].string) }
    private static let index = RoutineText.Index(catalog)

    private func same(_ r: RoutineTextResult?, _ w: JSON, _ at: String) {
        guard let r, !w.isNull else { XCTAssertEqual(r == nil, w.isNull, at); return }
        XCTAssertEqual(r.title, w["title"].string, at); XCTAssertEqual(r.note, w["note"].string, at); XCTAssertEqual(r.clear, w["clear"].bool, at)
        let items = w["items"].array!
        XCTAssertEqual(r.items.map(\.name), items.map { $0["name"].string }, at)
        for (a, b) in zip(r.items, items) {
            let on = "\(at) → \(b["text"].string!)"
            XCTAssertEqual([a.text, a.type, a.tip, a.goal.reps, a.sec], ["text", "type", "tip", "reps", "sec"].map { b[$0].string! }, on)
            XCTAssertEqual([a.sure, a.look], [b["sure"].bool!, b["look"].bool!], on)
            XCTAssertEqual(a.sets, b["sets"].int, on); XCTAssertEqual(a.w ?? 0, b["w"].number ?? 0, accuracy: 0.001, on)
        }
    }

    func testSameAsWeb() {
        for k in Self.web["keys"].array! { XCTAssertEqual(RoutineText.key(k[0].string!), k[1].string, k[0].string!) }
        for r in Self.web["read"].array! { same(RoutineText.read(r["text"].string!, Self.index), r["out"], r["text"].string!) }
        for c in Self.web["coach"].array! { same(RoutineText.readCoach(c["reply"].string!, Self.index), c["out"], c["reply"].string!) }
        XCTAssertEqual(RoutineText.coachBody(Self.cases["texts"][0].string!, Self.index), Self.web["request"])
    }

    func testMoves() {
        let list = Self.web["moves"].array!
        XCTAssertEqual(CrossfitMove.all.map(\.name), list.map { $0[0].string! })
        for (m, w) in zip(CrossfitMove.all, list) {
            XCTAssertEqual(m.anatomy.reduce(0) { $0 + $1.percent }, 100, m.name)
            XCTAssertTrue(m.anatomy.allSatisfy { Zones.all[$0.zone] != nil }, m.name)
            let g = ExerciseGuide.match(m.name)
            XCTAssertEqual([g?.key, g?.name, g?.muscles], [w[1].string, w[2].string, w[4].string]); XCTAssertEqual(g?.img, w[3].string ?? "")
            XCTAssertEqual(g?.how, w[6].array!.map { $0.string! }); XCTAssertEqual(g?.anatomy, w[5].object!.mapValues { $0.number! })
            XCTAssertEqual(ExerciseGuide.guide(key: g!.key)?.name, g?.name)
            XCTAssertLessThan(m.draft.id, 0); XCTAssertEqual(m.rows(7).count, m.anatomy.count)
        }
    }

    // El coach solo cuenta cuando hace falta, y nunca con nombres inventados.
    func testCoach() async {
        struct Down: Error {}
        let clear = await RoutineText.result("10 burpees", catalog: Self.catalog) { _ in XCTFail("no hacía falta"); return "" }
        XCTAssertTrue(clear.clear)
        let odd = "15 minutos sin parar: empujar el carrito 20 m y 10 burpees"
        let helped = await RoutineText.result(odd, catalog: Self.catalog) { _ in "NOTA|AMRAP 15 min\nEJ|Empuje de Trineo (Sled Push)|1||||20 m|empujar el carrito\nEJ|Burpees|1|10||||burpees" }
        XCTAssertEqual(helped.items.map(\.name), ["Empuje de Trineo (Sled Push)", "Burpees"]); XCTAssertEqual(helped.note, "AMRAP 15 min")
        let down = await RoutineText.result(odd, catalog: Self.catalog) { _ in throw Down() }
        XCTAssertTrue(down.failed); XCTAssertTrue(down.items.contains { $0.name == "Burpees" })
        let none = await RoutineText.result(odd, catalog: Self.catalog, ask: nil)
        XCTAssertFalse(none.failed)
    }

    // Del texto a la rutina guardada, y de ahí al entreno.
    func testFromTextToWorkout() throws {
        let text = "5 rondas por tiempo:\n10 burpees con salto\n15 wall balls 9 kg\ncorrer 400 m"
        let r = RoutineText.read(text, Self.index)
        XCTAssertTrue(r.clear)
        var d = RoutineDraft(); d.name = "CrossFit"; d.note = r.note
        for (i, x) in r.items.enumerated() {
            let e = CrossfitMove.named(x.name!)?.draft ?? Exercise(id: 500 + i, name: x.name!, type: x.type)
            d.add([e]); d.setGoal(e, x.goal)
        }
        // Los que faltaban en el catálogo se crean al guardar.
        for (i, e) in d.exercises.enumerated() where e.id < 0 { var made = e; made.id = 900 + i; d.replace(e.id, with: made) }
        XCTAssertEqual(d.exercises.map(\.id), [900, 501, 902])
        var raw: JSON = ["units": "kg"]
        d.write(to: &raw, routineId: 3, workouts: [], units: Units("kg"))
        XCTAssertEqual(raw["routineSets"]["3"]["note"], "5 rondas · Por tiempo")
        XCTAssertEqual(raw["routineSets"]["3"]["ex"]["501"]["w"], 9)

        var db = Database(); db.exercises = d.exercises
        let routine = Routine(id: 3, name: "CrossFit", exerciseIds: d.exercises.map(\.id)), settings = Settings(raw: raw)
        let plans = d.exercises.map { RoutineReader.planned($0, in: routine, db: db, settings: settings) }
        XCTAssertEqual(plans.map { $0?.label }, ["5 × 10", "5 × 15 · 9 kg", "5 × 400 m"])
        XCTAssertEqual(RoutineSets.note(routine, settings: settings), "5 rondas · Por tiempo")
        let balls = DraftBlock.make(d.exercises[1], last: [SetRecord(w: 6, reps: 20)], planned: plans[1])
        XCTAssertEqual(balls.sets.count, 5); XCTAssertTrue(balls.sets.allSatisfy { $0.w == nil && $0.target?.w == 9 && $0.target?.reps == 15 })
        let run = DraftBlock.make(d.exercises[2], last: nil, planned: plans[2])
        XCTAssertEqual(run.sets.count, 5); XCTAssertEqual(run.planInfo, "400 m")

        // Abrir y guardar sin tocar nada lo deja igual.
        var again = RoutineDraft(routine, settings: settings, index: ExerciseIndex(db.exercises, archived: []), catalog: db.exercises)
        var out = raw
        again.write(to: &out, routineId: 3, workouts: [], units: Units("kg")); XCTAssertEqual(out, raw)
        // Cambiar un ejercicio conserva sus números.
        let other = Exercise(id: 77, name: "Burpees", type: "reps"); again.swap(d.exercises[0], for: [other])
        XCTAssertEqual(again.exercises.first?.id, 77); XCTAssertEqual(again.goal(other).reps, "10")
    }

    func testList() {
        let r = RoutineText.read("21-15-9\nthrusters 43 kg\npull ups", Self.index)
        var d = RoutineDraft()
        for (i, x) in r.items.enumerated() { let e = Exercise(id: i + 1, name: x.name!, type: x.type); d.add([e]); d.setGoal(e, x.goal) }
        var raw: JSON = [:]
        d.write(to: &raw, routineId: 1, workouts: [], units: Units("kg"))
        XCTAssertEqual(raw["routineSets"]["1"]["ex"]["1"]["list"], [21, 15, 9]); XCTAssertEqual(raw["routineSets"]["1"]["ex"]["1"]["reps"], "9-21")
        let p = RoutineReader.planned(d.exercises[0], in: Routine(id: 1, name: ""), db: Database(), settings: Settings(raw: raw))
        XCTAssertEqual(p?.label, "21-15-9 · 43 kg"); XCTAssertEqual(p?.targets?.map(\.reps), [21, 15, 9])
        XCTAssertEqual(DraftBlock.make(d.exercises[0], last: nil, planned: p).sets.map { $0.target?.reps }, [21, 15, 9])
    }
}
