import XCTest
@testable import GymTrackCore

// Compara con lo que da la web (Datos/rutinas.mjs).
final class RutinasTests: XCTestCase {
    private func web() throws -> JSON {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Datos/rutinas-web", withExtension: "json"))
        return try JSONDecoder().decode(JSON.self, from: Data(contentsOf: url))
    }
    private func exercises(_ j: JSON) -> [Exercise] {
        (j["exercises"].array ?? []).map { Exercise(id: $0["id"].int!, userId: $0["user_id"].string, name: $0["name"].string!, type: $0["type"].string!) }
    }
    private func workouts(_ j: JSON) -> [Workout] {
        (j["workouts"].array ?? []).enumerated().map { i, w in
            Workout(id: "\(i)", name: "", date: Date(), ex: (w["ex"].array ?? []).map { b in
                WorkoutBlock(exerciseId: nil, name: b["name"].string!, sets: (b["sets"].array ?? []).map {
                    SetRecord(w: $0["w"].number!, reps: $0["reps"].int!, kind: SetKind(rawValue: $0["kind"].string!)!)
                })
            })
        }
    }

    func testPlan() throws {
        let j = try web(), index = ExerciseIndex(exercises(j), archived: [])
        for row in j["plan"].array ?? [] {
            let settings = Settings(raw: ["units": row["units"], "routinePlans": j["plans"]])
            let units = Units(settings.units), id = row["id"].int!
            let when = Dates.startOfDay(Dates.day(row["day"].string!)!).addingTimeInterval(row["hour"].number! * 3600)
            let plan = try XCTUnwrap(RoutinePlan.saved(for: id, settings: settings))
            let at = "\(id) \(row["day"]) \(units.label)"
            XCTAssertEqual(RoutinePlan.active(for: Routine(id: id, name: ""), settings: settings) != nil, row["active"].bool, at)
            let c = plan.current(when)
            XCTAssertEqual(c.index, row["index"].int, at)
            XCTAssertEqual(c.round, row["round"].int, at)
            XCTAssertEqual(c.notStarted, row["notStarted"].bool, at)
            XCTAssertEqual(plan.label(when), row["label"].string, at)
            for (name, t) in row["targets"].object ?? [:] {
                let mine = plan.targets(for: index.find(name)!, units: units, on: when)
                XCTAssertEqual(mine == nil, t.isNull, at + name)
                guard let mine else { continue }
                XCTAssertEqual(mine.info, t["info"].string, at + name)
                XCTAssertEqual(mine.sets.count, t["targets"].array?.count, at + name)
                for (a, b) in zip(mine.sets, t["targets"].array ?? []) {
                    XCTAssertEqual(a.w ?? -1, b["w"].number ?? -1, accuracy: 0.001, at + name)
                    XCTAssertEqual(a.reps, b["reps"].int, at + name)
                    XCTAssertEqual(a.pct, b["pct"].number, at + name)
                }
            }
        }
    }

    // ---------- Ciclos listos ----------
    func testReadyCycles() throws {
        let j = try web()["cycles"]
        XCTAssertEqual(ReadyCycle.all.map(\.id), j["list"].array!.map { $0["id"].string! })
        for (c, w) in zip(ReadyCycle.all, j["list"].array!) {
            XCTAssertEqual([c.name, c.level, c.source, c.text], ["name", "level", "source", "text"].map { w[$0].string! })
            XCTAssertEqual(c.care, w["care"].string ?? ""); XCTAssertEqual(c.weekdays, w["weekdays"].string)
            XCTAssertEqual(c.once, w["once"].bool ?? false); XCTAssertEqual(c.days, w["days"].int)
            XCTAssertEqual(RoutinePlan(phases: c.phases).json["phases"], w["phases"], c.id)
        }
        for o in j["others"].array! { XCTAssertEqual(ReadyCycle.others(for: o["n"].int!), o["list"].array?.map { $0.int! }) }
    }

    // Cada día de enero a abril con los seis casos de rutinas.mjs.
    func testCyclesDayByDay() throws {
        let j = try web(), all = exercises(j), index = ExerciseIndex(all, archived: []), squat = index.find("Sentadilla")!, bike = index.find("Bicicleta")!
        for row in j["cycles"]["rows"].array! {
            let id = row["id"].int!, when = Dates.day(row["day"].string!)!, at = "\(id) \(row["day"].string!) \(row["units"].string!)"
            let days = row["days"].string!, plan = j["cycles"]["plans"][row["plan"].int!]
            let settings = Settings(raw: ["units": row["units"], "routinePlans": [String(id): plan], "routineSets": [String(id): j["cycles"]["sets"]]])
            let r = Routine(id: id, name: "R", scheduledDay: days.isEmpty ? nil : days, exerciseIds: [1, 3, 4, 5, 6, 7])
            let p = try XCTUnwrap(RoutinePlan.active(for: r, settings: settings)), units = Units(settings.units)
            XCTAssertEqual(p.json, RoutinePlan(json: p.json)?.json, at)
            XCTAssertEqual(p.label(when, units: units), row["label"].string, at)
            XCTAssertEqual(p.current(when).done, row["done"].bool, at)
            XCTAssertEqual(p.othersDelta(when), row["other"].int, at)
            XCTAssertEqual(p.minutes(for: bike.name, on: when), row["min"].number, at)
            let t = p.targets(for: squat, units: units, on: when)
            XCTAssertEqual(t?.sets.map(\.reps), row["sets"].array?.map { $0[0].int }, at)
            for (a, b) in zip(t?.sets ?? [], row["sets"].array ?? []) { XCTAssertEqual(a.w ?? -1, b[1].number ?? -1, accuracy: 0.001, at) }

            let q = CycleQuestion.pending(for: r, settings: settings, index: index, on: when), w = row["ask"]
            XCTAssertEqual(q == nil, w.isNull, at)
            if let q {
                XCTAssertEqual(q.kind == .end ? "end" : "max", w["kind"].string, at)
                XCTAssertEqual(q.round, w["round"].int, at); XCTAssertEqual(q.mark, w["mark"].string, at)
                XCTAssertEqual(q.next.map(\.id), w["next"].array!.map { $0.string! }, at)
                XCTAssertEqual(q.items.map(\.key), w["items"].array!.map { $0[0].string! }, at)
                for (a, b) in zip(q.items, w["items"].array!) {
                    XCTAssertEqual(a.from ?? -1, b[1].number ?? -1, accuracy: 0.001, at); XCTAssertEqual(a.to ?? -1, b[2].number ?? -1, accuracy: 0.001, at)
                }
            }
        }
    }

    func testCycleAnswers() throws {
        let j = try web(), index = ExerciseIndex(exercises(j), archived: [])
        let r = Routine(id: 100, name: "R", scheduledDay: "tuesday,thursday", exerciseIds: [1, 5, 6])
        var raw: JSON = ["routinePlans": ["100": j["cycles"]["plans"][0]]]
        func ask(_ day: String, _ r: Routine) -> CycleQuestion? { CycleQuestion.pending(for: r, settings: Settings(raw: raw), index: index, on: Dates.day(day)!) }
        XCTAssertNil(ask("2027-02-21", r))
        let end = try XCTUnwrap(ask("2027-02-23", r))
        XCTAssertEqual(end.next.map(\.id), ["sube"]); XCTAssertEqual(end.items.first?.to, 105)
        // Repetir: no vuelve a preguntar en esa vuelta y no cambia el peso.
        var other = raw
        end.answer(for: r, in: &other, on: Dates.day("2027-02-23")!)
        XCTAssertEqual(other["routinePlans"]["100"]["raised"], 2); XCTAssertEqual(other["routinePlans"]["100"]["refs"]["sentadilla"], 100)
        XCTAssertEqual(other["routinePlans"]["100"]["min"], raw["routinePlans"]["100"]["min"])
        // Un ciclo que no estaba ofrecido no empieza.
        end.answer(for: r, next: ReadyCycle.find("smolov"), in: &other, on: Dates.day("2027-02-23")!)
        XCTAssertEqual(other["routinePlans"]["100"]["name"], "5×5 para volver")

        end.answer(for: r, raise: true, next: ReadyCycle.find("sube"), in: &raw, on: Dates.day("2027-02-23")!)
        var p = raw["routinePlans"]["100"]
        XCTAssertEqual([p["startDate"], p["name"], p["refs"]["sentadilla"]], ["2027-02-22", "5×5 que sube", 105])
        XCTAssertEqual(p["next"], [["smolovjr", "smolov"]]); XCTAssertEqual(p["others"], [0, 0, 0, 1, 1, -1])

        let choice = try XCTUnwrap(ask("2027-04-06", r)), hard = try XCTUnwrap(ReadyCycle.find("smolovjr"))
        XCTAssertEqual(choice.next.map(\.id), ["smolovjr", "smolov"])
        let days = try XCTUnwrap(CycleQuestion.days(for: hard, r))
        XCTAssertEqual(CycleQuestion.daysText(days), "lunes, miércoles, viernes, sábado")
        choice.answer(for: r, next: hard, in: &raw, on: Dates.day("2027-04-06")!)
        p = raw["routinePlans"]["100"]
        XCTAssertEqual([p["startDate"], p["once"], p["next"]], ["2027-04-05", true, ["volver"]])

        let moved = Routine(id: 100, name: "R", scheduledDay: days, exerciseIds: [1, 5, 6]), max = try XCTUnwrap(ask("2027-04-07", moved))
        XCTAssertEqual(max.kind, .newMax)
        max.answer(for: moved, refs: ["sentadilla": 110, "otro": 1], in: &raw, on: Dates.day("2027-04-07")!)
        XCTAssertEqual(raw["routinePlans"]["100"]["refs"], ["sentadilla": 110]); XCTAssertNil(ask("2027-04-07", moved))
        let over = try XCTUnwrap(ask("2027-05-04", moved))
        XCTAssertTrue(over.done && over.items.isEmpty); XCTAssertEqual(over.next.map(\.id), ["volver"])
    }

    // El editor no pierde nada de lo que trae un plan, y al entrenar cada ejercicio abre lo suyo.
    func testCyclesInEditorAndWorkout() throws {
        let j = try web(), all = exercises(j), index = ExerciseIndex(all, archived: []), kg = Units("kg")
        for (i, days) in ["tuesday,thursday", "", "monday,wednesday,friday", "monday,wednesday,friday,saturday", "monday,wednesday,friday,saturday", "monday"].enumerated() {
            let plan = j["cycles"]["plans"][i], r = Routine(id: 7, name: "R", scheduledDay: days, exerciseIds: [1, 5, 6])
            let d = RoutineDraft(r, settings: Settings(raw: ["routinePlans": ["7": plan]]), index: index, catalog: all)
            var out: JSON = [:]
            d.write(to: &out, routineId: 7, workouts: [], units: kg)
            XCTAssertEqual(out["routinePlans"]["7"], plan, "\(i)")
        }
        var d = RoutineDraft()
        d.name = "Pierna"; d.add([index.find("Remo")!, index.find("Sentadilla")!, index.find("Bicicleta")!, index.find("Dominadas")!])
        let settings = Settings(raw: [:]), squat = index.find("Sentadilla")!, row = index.find("Remo")!
        d.planOn = true; d.use(ReadyCycle.find("smolov")!, settings: settings)
        XCTAssertEqual(d.exercises.filter(d.follows).map(\.name), ["Sentadilla"]); XCTAssertEqual(d.scheduledDay, "monday,wednesday,friday,saturday")
        XCTAssertEqual(d.others?.last, -1); XCTAssertEqual(d.phases.count, 13); XCTAssertNil(d.problem)
        d.setFollows(row, true); XCTAssertEqual(d.only, ["sentadilla", "remo"])
        d.setFollows(index.find("Dominadas")!, true); XCTAssertNil(d.only)
        d.setFollows(row, false); XCTAssertEqual(d.only, ["sentadilla", "dominadas"])

        var raw: JSON = ["routinePlans": ["7": j["cycles"]["plans"][3]], "routineSets": ["7": j["cycles"]["sets"]]]
        RoutineDraft.rename("Sentadilla", "Sentadilla libre", in: &raw)
        XCTAssertEqual(raw["routinePlans"]["7"]["only"], ["sentadilla libre"])
        raw["routinePlans"]["7"] = j["cycles"]["plans"][0]
        var db = Database(); db.exercises = all
        let r = Routine(id: 7, name: "R", scheduledDay: "monday,wednesday,friday,saturday", exerciseIds: [1, 5, 6]), monday = Dates.day("2027-01-11")!
        func planned(_ e: Exercise, _ when: Date) -> PlannedExercise? { RoutineReader.planned(e, in: r, db: db, settings: Settings(raw: raw), now: when) }
        XCTAssertEqual(planned(squat, monday)?.label, "5 × 5")
        XCTAssertEqual(planned(index.find("Bicicleta")!, monday)?.planInfo, "Hoy tocan 25 min")
        XCTAssertEqual(DraftBlock.make(index.find("Bicicleta")!, last: nil, planned: planned(index.find("Bicicleta")!, monday)).sets.count, 1)
        XCTAssertEqual(planned(index.find("Press de banca")!, monday)?.sets, 3)
        XCTAssertEqual(planned(index.find("Press de banca")!, Dates.addDays(monday, 21))?.sets, 4)     // semana 4: una más
        raw["routinePlans"]["7"] = j["cycles"]["plans"][4]
        let friday = planned(squat, Dates.addDays(monday, 5))                                          // Smolov, sábado de entrada
        XCTAssertEqual(friday?.isRest, true); XCTAssertEqual(friday?.label, "hoy no toca")
    }

    // Nombres del catálogo general que salían con el dibujo de otro ejercicio.
    func testGuideNames() {
        for (name, key) in [("Jalón al Pecho en Polea Alta", "pulldown"), ("Pullover en Polea Alta (Brazos Rígidos)", "pulldown_straight"),
                            ("Sentadilla Trasera con Barra (Back Squat)", "squat"), ("Sentadilla Búlgara con Mancuernas", "squat_bulgarian"),
                            ("Estiramiento de Pecho en Pared", nil), ("Estiramiento de Flexor de Cadera (Zancada)", nil)] as [(String, String?)] {
            XCTAssertEqual(ExerciseGuide.match(name)?.key, key, name)
        }
    }

    func testMaxAndLists() throws {
        let j = try web(), index = ExerciseIndex(exercises(j), archived: []), wk = workouts(j)
        for m in j["max"].array ?? [] {
            XCTAssertEqual(RoutinePlan.estimateMax(for: index.find(m["name"].string!)!, workouts: wk) ?? -1, m["max"].number ?? -1, accuracy: 0.0001)
        }
        for l in j["lists"].array ?? [] { XCTAssertEqual(RoutinePlan.list(l["v"].string!), l["list"].array!.compactMap(\.number), "\(l["v"])") }
        for r in j["ranges"].array ?? [] {
            let v = r["v"].string!
            XCTAssertEqual(RoutineSets.typeRange(v), r["typed"].string, v)
            XCTAssertEqual(RoutineSets.rangeText(v), r["text"].string, v)
            XCTAssertEqual(RoutineSets.repsList(v), r["list"].array?.compactMap(\.int), v)
            XCTAssertEqual(RoutineSets.cleanSets(v), r["sets"].int, v)
        }
    }

    func testGoals() throws {
        let j = try web(), all = exercises(j), index = ExerciseIndex(all, archived: [])
        let settings = Settings(raw: ["routineSets": j["routineSets"], "routinePlans": j["plans"]])
        for g in j["sets"].array ?? [] {
            let r = Routine(id: g["id"].int!, name: ""), ex = index.find(g["name"].string!)!, at = "\(r.id) \(ex.name)"
            let mine = RoutineSets.goal(for: ex, in: r, settings: settings, exercises: all), t = g["goal"]["target"]
            XCTAssertEqual(mine == nil, g["goal"].isNull, at)
            XCTAssertEqual(mine?.sets, g["goal"]["sets"].int, at)
            XCTAssertEqual(mine?.reps, t["reps"].int, at); XCTAssertEqual(mine?.repsMax, t["repsMax"].int, at)
            XCTAssertEqual(mine?.seconds, t["sec"].int, at); XCTAssertEqual(mine?.secondsMax, t["secMax"].int, at)
            XCTAssertEqual(mine?.w, t["w"].number, at); XCTAssertEqual(mine?.tip ?? "", g["goal"]["tip"].string ?? "", at)
            XCTAssertEqual(mine?.list, g["goal"]["list"].array?.compactMap(\.int), at)
            XCTAssertEqual(mine?.text ?? "", g["text"].string, at)
            if let l = g["label"].string { XCTAssertEqual(RoutineSets.label(for: ex, in: r, settings: settings, exercises: all), l, at) }
        }
    }

    func testDraftRoundTrip() throws {
        let j = try web(), all = exercises(j), index = ExerciseIndex(all, archived: []), kg = Units("kg")
        let settings = Settings(raw: ["routineSets": j["routineSets"], "routinePlans": j["plans"]])
        // Abrir y guardar sin tocar nada deja lo mismo (con ids de la copia propia).
        let r = Routine(id: 10, name: "A", scheduledDay: "monday,friday", exerciseIds: [1, 4, 3, 6, 2])
        var d = RoutineDraft(r, settings: settings, index: index, catalog: all)
        XCTAssertEqual(d.exercises.map(\.id), [2, 4, 3, 6])     // la copia propia y sin repetir
        XCTAssertEqual(d.scheduledDay, "monday,friday")
        XCTAssertEqual(d.goal(all[1]).reps, "8-10")
        var out = settings.raw
        d.write(to: &out, routineId: 10, workouts: [], units: kg)
        XCTAssertEqual(out["routineSets"]["10"]["ex"]["2"], ["sets": 4, "reps": "8-10", "n": "press de banca"])
        XCTAssertEqual(out["routineSets"]["10"]["ex"]["4"], ["sets": 3, "sec": "30-45", "n": "plancha"])
        XCTAssertEqual(out["routineSets"]["11"], settings["routineSets"]["11"])
        XCTAssertTrue(out["routinePlans"]["10"].isNull)         // sin plan no se inventa uno

        // Quitar y volver a poner no pierde lo escrito; mover como onMove.
        d.exercises.remove(at: 0); d.add([all[1], all[1]])
        XCTAssertEqual(d.goal(all[1]).sets, "4")
        d.move(from: 3, to: 0); XCTAssertEqual(d.exercises.map(\.id), [2, 4, 3, 6])
        d.move(from: 0, to: 2); XCTAssertEqual(d.exercises.map(\.id), [4, 2, 3, 6])
        for e in d.exercises { d.setGoal(e, .init()) }
        d.write(to: &out, routineId: 10, workouts: [], units: kg)
        XCTAssertTrue(out["routineSets"]["10"].isNull)
        XCTAssertFalse(out["routineSets"]["11"].isNull)
    }

    func testDraftPlan() throws {
        let j = try web(), all = exercises(j), index = ExerciseIndex(all, archived: []), wk = workouts(j), kg = Units("kg")
        var out: JSON = [:]
        var d = RoutineDraft()
        XCTAssertNotNil(d.problem)
        d.name = " Nueva "; XCTAssertNotNil(d.problem)
        d.add([all[1], all[5], all[2]]); XCTAssertNil(d.problem)
        d.write(to: &out, routineId: 50, workouts: wk, units: kg)
        XCTAssertEqual(out, [:])                                // nada puesto, nada guardado
        d.planOn = true
        d.phases = [.init(sets: "", reps: "10/8", pct: "70"), .init(sets: "3", reps: " ", pct: "80")]
        d.refs["sentadilla"] = 120
        d.write(to: &out, routineId: 50, workouts: wk, units: kg)
        let p = try XCTUnwrap(RoutinePlan.active(for: Routine(id: 50, name: ""), settings: Settings(raw: out)))
        XCTAssertEqual(p.phases, [.init(sets: 1, reps: "10/8", pct: "70")])
        XCTAssertEqual(p.refs, ["press de banca": 102.5, "sentadilla": 120])    // sugerida del historial
        d.phases = []; XCTAssertNotNil(d.problem)

        RoutineDraft.rename("Sentadilla", "Sentadilla libre", in: &out)
        XCTAssertEqual(out["routinePlans"]["50"]["refs"], ["press de banca": 102.5, "sentadilla libre": 120])

        // Apagar el plan lo conserva.
        var e = RoutineDraft(Routine(id: 1, name: "B", exerciseIds: [2]), settings: Settings(raw: ["routinePlans": j["plans"]]), index: index, catalog: all)
        XCTAssertTrue(e.planOn); e.planOn = false
        out = ["routinePlans": j["plans"], "routineSets": j["routineSets"]]
        e.write(to: &out, routineId: 1, workouts: wk, units: kg)
        XCTAssertEqual(out["routinePlans"]["1"]["enabled"], false)
        XCTAssertEqual(out["routinePlans"]["1"]["phases"].array?.count, 4)
        RoutineDraft.forget(1, in: &out); RoutineDraft.forget(77, in: &out)
        XCTAssertTrue(out["routinePlans"]["1"].isNull && out["routineSets"]["1"].isNull)
        XCTAssertFalse(out["routinePlans"]["2"].isNull)
        var empty: JSON = ["units": "kg"]; RoutineDraft.forget(1, in: &empty); XCTAssertEqual(empty, ["units": "kg"])
    }

    func testExerciseDraft() {
        let db = DemoData.database()
        var d = ExerciseDraft(db.exercises[0], db: db)
        XCTAssertTrue(d.isCopy); XCTAssertEqual(d.total, 100); XCTAssertEqual(d.muscles.count, 3)
        XCTAssertEqual(d.anatomy(1), db.anatomy.filter { $0.exerciseId == 1 })
        d.toggle("chest"); XCTAssertEqual(d.muscles.map(\.zone), ["triceps_lateral", "front_delts"])
        d.toggle("abs"); XCTAssertEqual(d.muscles.last?.percent, 60)
        d.muscles[0].percent = 33; d.balance(); XCTAssertEqual(d.total, 100)
        var n = ExerciseDraft(); n.add("lats"); n.add("traps")
        XCTAssertEqual(n.anatomy(9).map(\.zoneId), ["lats"])      // lo que quedó en 0 % no se guarda
        XCTAssertTrue(db.exerciseIds(working: "chest").contains(1))
        XCTAssertTrue(db.exerciseIds(working: "biceps_long").contains(8))   // cabeza corta
        XCTAssertGreaterThan(db.historyCount(db.exercises[0]), 0)
    }

    func testHistoryAndPlanned() {
        let db = DemoData.database(), kg = Units("kg"), s = Settings(raw: DemoData.settings())
        XCTAssertEqual(HistoryText.labels([.init(kind: .warmup), .init(), .init(kind: .drop), .init()]), ["C", "1", "D", "3"])
        XCTAssertEqual(HistoryText.set(.init(w: 62.5, reps: 8), type: "weight", units: kg), "62,5 kg × 8")
        XCTAssertEqual(HistoryText.set(.init(reps: 8), type: "reps", units: kg), "8 reps")
        XCTAssertEqual(HistoryText.set(.init(durationSec: 1230, distanceKm: 5.25), type: "cardio", units: kg), "21 min · 5,25 km")
        XCTAssertEqual(HistoryText.byMonth(db.workouts).flatMap(\.workouts).map(\.id), db.workouts.map(\.id))
        XCTAssertEqual(HistoryText.search(db.workouts, "EMPUJE press", name: { $0.name }).count, db.workouts.filter { $0.name == "Empuje" }.count)
        XCTAssertFalse(HistoryText.byExercise(db.workouts).isEmpty)
        let planned = db.plannedBlocks(db.routines, settings: s, index: ExerciseIndex(db.exercises, archived: []))
        XCTAssertEqual(planned.count, db.routines.reduce(0) { $0 + $1.exerciseIds.count })
        XCTAssertTrue(planned.allSatisfy { !$0.sets.isEmpty })
        XCTAssertEqual(Routine(id: 1, name: "", scheduledDay: "wednesday, saturday").daysText, "Mié · Sáb")
    }
}
