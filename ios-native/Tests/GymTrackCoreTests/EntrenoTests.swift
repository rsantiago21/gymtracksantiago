// El entreno contra los resultados de la web (Datos/entreno-web.json, hecho
// corriendo sus archivos en node con la hora en UTC).
import XCTest
@testable import GymTrackCore

final class EntrenoTests: XCTestCase {
    static let web: JSON = {
        let u = Bundle.module.url(forResource: "Datos/entreno-web", withExtension: "json")!
        return try! JSONDecoder().decode(JSON.self, from: Data(contentsOf: u))
    }()
    let kg = Units("kg"), lb = Units("lb")

    static func set(_ j: JSON) -> SetRecord {
        SetRecord(w: j["w"].number ?? 0, reps: j["reps"].int ?? 0, durationSec: j["duration_sec"].int, kind: SetKind(rawValue: j["kind"].string ?? "") ?? .normal)
    }
    static let workouts: [Workout] = web["workouts"].array!.enumerated().map { i, w in
        Workout(id: "\(i)", name: "W", date: Dates.parse(w["date"].string!)!, ex: w["ex"].array!.map {
            WorkoutBlock(exerciseId: nil, name: $0["name"].string!, type: $0["type"].string!, sets: $0["sets"].array!.map(set))
        })
    }

    func testRecords() {
        let ws = Self.workouts
        for c in Self.web["classify"].array! {
            let r = Records.classify(w: c["w"].number!, reps: c["reps"].int!, previous: Records.workSets(ws, name: c["name"].string!))
            XCTAssertEqual(r?.kind.rawValue, c["r"]["type"].string)
            XCTAssertEqual(r?.prevW, c["r"]["prevW"].number)
            XCTAssertEqual(r?.prevReps, c["r"]["prevReps"].int)
        }
        let all = Dictionary(uniqueKeysWithValues: Records.all(ws).map { ($0.key, $0) })
        for j in Self.web["records"].array! {
            let r = all[Records.key(j["name"].string!)]!
            XCTAssertEqual(r.name, j["name"].string); XCTAssertEqual(r.sets, j["sets"].int)
            XCTAssertEqual([r.heaviest.w, Double(r.heaviest.reps)], j["heaviest"].array!.map { $0.number! })
            XCTAssertEqual([r.mostReps.w, Double(r.mostReps.reps)], j["most"].array!.map { $0.number! })
            XCTAssertEqual(r.best1rm?.e1rm ?? 0, j["best"].number ?? 0, accuracy: 1e-9)
            XCTAssertEqual(r.lastRecord.timeIntervalSince1970, Dates.parse(j["last"].string!)!.timeIntervalSince1970, accuracy: 0.01)
        }
        XCTAssertEqual(all.count, Self.web["records"].array!.count)
    }

    func testProgression() {
        let ws = Self.workouts
        for j in Self.web["previous"].array! {
            let name = j["name"].string!, p = Progression.previous(name, ws)!
            XCTAssertEqual(p.date.timeIntervalSince1970, Dates.parse(j["date"].string!)!.timeIntervalSince1970, accuracy: 0.01)
            XCTAssertEqual(p.sets.count, j["n"].int)
            let m = Progression.match(p.sets, kinds: [.warmup, .normal, .drop, .normal, .warmup, .failure])
            for (a, b) in zip(m, j["match"].array!) {
                XCTAssertEqual(a?.w, b[0].number); XCTAssertEqual(a?.reps, b[1].int); XCTAssertEqual(a?.kind.rawValue, b[2].string)
            }
            XCTAssertEqual([kg, lb].map { Progression.step(name, ws, units: $0) }, j["step"].array!.map { $0.number! })
        }
        for j in Self.web["bumps"].array! {
            let name = j["name"].string!, b = ws[j["i"].int!].ex.first { $0.name == name }!
            let r = Progression.bump(b.sets, name: name, workouts: ws, units: Units(j["unit"].string!), type: j["type"].string!)
            let w = j["r"]
            XCTAssertEqual(r == nil, w.isNull)
            guard let r else { continue }
            XCTAssertEqual([r.fromKg, r.toKg, r.from, r.to, r.step, Double(r.reps), Double(r.sets)], ["fromKg", "toKg", "from", "to", "step", "reps", "sets"].map { w[$0].number! })
        }
        let week = Progression.week(ws, now: Dates.parse(Self.web["now"].string!)!), w = Self.web["week"]
        for (a, b) in [(week.current, w["current"]), (week.previous, w["previous"])] {
            XCTAssertEqual(a.count, b["count"].int); XCTAssertEqual(a.sets, b["sets"].int); XCTAssertEqual(a.volume, b["volume"].number!, accuracy: 1e-6)
        }
        XCTAssertEqual(week.records.map(\.name), w["records"].array!.map { $0["name"].string! })
    }

    func testRoutineTargets() {
        let r = Self.web["routines"], now = Dates.parse(Self.web["now"].string!)!
        var db = Database()
        db.exercises = r["exercises"].array!.map { Exercise(id: $0["id"].int!, userId: $0["user_id"].string, name: $0["name"].string!, type: $0["type"].string!) }
        for j in r["rows"].array! {
            var raw = r["settings"]; raw["units"] = j["u"]
            let ex = db.exercise(j["ex"].int)!
            let p = RoutineReader.planned(ex, in: Routine(id: j["id"].int!, name: ""), db: db, settings: Settings(raw: raw), now: now)
            let id = "\(j["u"].string!) rutina \(j["id"].int!) ejercicio \(ex.id)"
            XCTAssertEqual(p?.label ?? "", j["label"].string, id)
            XCTAssertEqual(p?.sets, j["n"].int, id)
            XCTAssertEqual(p?.planInfo, j["info"].string, id)
            if let t = j["targets"].array {
                XCTAssertEqual(p?.targets?.map(\.w), t.map { $0[0].number }, id); XCTAssertEqual(p?.targets?.map(\.reps), t.map { $0[1].int }, id)
            }
            if !j["goal"].isNull {
                let t = j["goal"]["target"], g = p?.targets?.first
                XCTAssertEqual([g?.reps, g?.repsMax, g?.sec, g?.secMax], [t["reps"].int, t["repsMax"].int, t["sec"].int, t["secMax"].int], id)
            }
        }
    }

    // Las series con que abre un ejercicio, como goalSets de la web.
    func testMakeBlock() {
        let ex = Exercise(id: 1, name: "X")
        for j in Self.web["goalSets"].array! {
            let t = j["goal"]["target"]
            let p = PlannedExercise(targets: [DraftTarget(reps: t["reps"].int, repsMax: t["repsMax"].int)], sets: j["goal"]["sets"].int, planInfo: nil, label: "")
            let b = DraftBlock.make(ex, last: j["last"].array?.map(Self.set), planned: p)
            let rows = j["rows"].array!
            XCTAssertEqual(b.sets.count, rows.count)
            for (s, w) in zip(b.sets, rows) {
                XCTAssertEqual(s.w ?? 0, w["w"].number ?? 0); XCTAssertEqual(s.reps ?? 0, w["reps"].int ?? 0)
                XCTAssertEqual(s.kind.rawValue, w["kind"].string ?? "normal")
            }
        }
        for v in Self.web["goalValue"].array! { XCTAssertEqual(DraftTarget.value(v[0].int!, v[1].int, v[2].int), v[3].int) }
        // Sin rutina: copia la última vez; sin historial, una serie vacía.
        let last = [SetRecord(w: 20, reps: 10, kind: .warmup), SetRecord(w: 60, reps: 8)]
        XCTAssertEqual(DraftBlock.make(ex, last: last).sets.map(\.w), [20, 60])
        XCTAssertEqual(DraftBlock.make(ex, last: last).labels, ["C", "1"])
        XCTAssertEqual(DraftBlock.make(ex, last: last, prefill: false).sets.count, 1)
        XCTAssertEqual(DraftBlock.make(ex, last: nil).sets.count, 1)
    }

    func testCalculator() {
        func n(_ s: String) -> Double { Num.parse(s)! }
        var c = PlateCalculator()
        for j in Self.web["calc"].array! {
            let op = j["op"][0].string!, v = j["op"][1].string!
            switch op {
            case "type": c.setTarget(Num.parse(v))
            case "step": c.step(Int(v)!)
            case "add": c.add(n(v))
            case "del": c.remove(at: Int(v)!)
            case "mode": c.setMode(bar: v == "bar")
            case "unit": c.setUnit(v)
            case "bar": c.setBar(n(v))
            default: c.clear()
            }
            let input = j["input"].string!, status = j["status"].string!
            if !input.isEmpty { XCTAssertEqual(c.target.map { PlateCalculator.text($0) }, PlateCalculator.text(n(input)), "\(op) \(v)") }
            let list = c.groups.map { ($0.count > 1 ? "\($0.count) × " : "") + PlateCalculator.text($0.plate) }.joined(separator: "|")
            if !list.isEmpty { XCTAssertTrue(status.contains("|\(list)|"), "\(op) \(v): \(list) ≠ \(status)") }
            if status.contains("Exacto") { XCTAssertTrue(c.note!.hasPrefix("Exacto") && status.contains("|" + PlateCalculator.text(c.total) + " " + c.unit), status) }
            else { XCTAssertFalse(c.note?.hasPrefix("Exacto") ?? false, "\(op) \(v): \(status)") }
        }
        XCTAssertEqual(PlateCalculator.toLb(100), 220.46); XCTAssertEqual(PlateCalculator.toKg(225), 102.06)
    }

    // Santiago puso 3060 kg y el dibujo se salía de la pantalla: máximo 500 kg o 1100 lb.
    func testCalculatorLimit() {
        var c = PlateCalculator(target: 3060)
        XCTAssertEqual(c.target, 500); XCTAssertEqual(c.loaded, Array(repeating: 20, count: 12)); XCTAssertEqual(c.limitText, "El máximo es 500 kg")
        c.setTarget(500); XCTAssertNil(c.limitText)
        c.step(1); XCTAssertEqual(c.target, 500); XCTAssertEqual(c.limitText, "El máximo es 500 kg")
        c.step(-1); XCTAssertEqual(c.target, 497.5); XCTAssertNil(c.limitText)
        c.setTarget(500); c.add(1.25); XCTAssertEqual(c.total, 500); XCTAssertEqual(c.loaded.count, 12); XCTAssertEqual(c.limitText, "El máximo es 500 kg")
        c.setUnit("lb"); XCTAssertEqual(c.target, 1100); XCTAssertNil(c.limitText)
        c.setTarget(1101); XCTAssertEqual(c.target, 1100); XCTAssertEqual(c.limitText, "El máximo es 1100 lb")
        c.setUnit("kg"); XCTAssertEqual(c.target, 500)
        // Muchos discos chicos: se llena la barra.
        c.clear(); XCTAssertNil(c.limitText)
        for _ in 0..<40 { c.add(1.25) }
        XCTAssertEqual(c.loaded.count, 15); XCTAssertEqual(c.total, 57.5); XCTAssertEqual(c.limitText, "Ya no caben más discos en la barra")
        c.remove(at: 0); XCTAssertNil(c.limitText)
        // Cargada a mano en la máquina y pasada a la barra: se vuelve a armar, sin pasarse.
        c.setMode(bar: false); c.clear()
        for _ in 0..<40 { c.add(20) }
        XCTAssertEqual(c.total, 500); XCTAssertEqual(c.loaded.count, 25)
        c.setMode(bar: true); XCTAssertEqual(c.total, 500); XCTAssertEqual(c.loaded.count, 12)
        c.setMode(bar: false); c.clear()
        for _ in 0..<40 { c.add(1.25) }
        XCTAssertEqual(c.loaded.count, 30); XCTAssertEqual(c.limitText, "Ya no caben más discos")
        c.setMode(bar: true); XCTAssertEqual(c.total, 95); XCTAssertEqual(c.loaded, [20, 15, 2.5])
        // Barra más pesada con los discos a mano.
        c.setBar(10); c.clear(); for _ in 0..<12 { c.add(20) }; XCTAssertEqual(c.total, 490); c.setBar(20); XCTAssertEqual(c.total, 500)
        // Ningún peso permitido necesita más discos de los que entran.
        for u in ["kg", "lb"] { for bar in [true, false] { for b in PlateCalculator.bars(u) {
            var k = PlateCalculator(unit: u, isBar: bar); k.setBar(b)
            for w in stride(from: 0.0, through: PlateCalculator.limit(u), by: 0.25) {
                k.setTarget(w)
                XCTAssertNil(k.limitText); XCTAssertLessThanOrEqual(k.loaded.count, PlateCalculator.room(bar: bar), "\(w) \(u) \(b)")
            }
        } } }
    }

    // ---------- Entreno en curso ----------
    private func draft() -> WorkoutDraft {
        var d = WorkoutDraft(name: "Hoy", startedAt: Date(timeIntervalSince1970: 1000))
        d.blocks = [DraftBlock(exercise: Exercise(id: 1, name: "Press"), sets: [DraftSet(w: 20, reps: 10, kind: .warmup), DraftSet(w: 60, reps: 8), DraftSet()]),
                    DraftBlock(exercise: Exercise(id: 2, name: "Dominadas", type: "reps")), DraftBlock(exercise: Exercise(id: 3, name: "Bici", type: "cardio"))]
        return d
    }
    func testToggleAndCurrent() {
        var d = draft()
        XCTAssertEqual(d.current, .init(block: 0, set: 0)); XCTAssertEqual(d.nextBlock, 1)
        let s = d.blocks[0].sets.map(\.id)
        XCTAssertEqual(d.toggle(s[1], prev: nil), .done)
        XCTAssertEqual(d.current, .init(block: 0, set: 2))
        XCTAssertEqual(d.toggle(s[2], prev: nil), .missing)                               // vacía y sin nada anterior
        XCTAssertEqual(d.toggle(s[2], prev: SetRecord(w: 60, reps: 7)), .done)             // completa con la vez anterior
        XCTAssertEqual(d.blocks[0].sets[2].reps, 7)
        XCTAssertEqual(d.current, .init(block: 0, set: 0))                                // vuelve a lo que falta del mismo ejercicio
        d.toggle(s[0], prev: nil)
        XCTAssertEqual(d.current, .init(block: 1, set: 0))
        XCTAssertEqual(d.toggle(s[1], prev: nil), .undone)
        XCTAssertEqual(d.current, .init(block: 0, set: 1))
        // Peso sin reps: no alcanza en peso × reps, sí con historial.
        d.update(s[1]) { $0.reps = nil }
        XCTAssertFalse(d.canFinish(s[1], prev: nil)); XCTAssertTrue(d.canFinish(s[1], prev: SetRecord(w: 60, reps: 8)))
        // Solo reps: el peso es opcional.
        let r = d.blocks[1].sets[0].id
        d.update(r) { $0.reps = 9 }
        XCTAssertTrue(d.canFinish(r, prev: nil))
        // La meta de la rutina manda sobre la vez anterior; dentro del rango, vale la anterior.
        var t = DraftSet(w: 50, target: DraftTarget(reps: 8, repsMax: 10))
        XCTAssertEqual(WorkoutDraft.filled(t, type: "weight", prev: SetRecord(w: 40, reps: 9))?.reps, 9)
        XCTAssertEqual(WorkoutDraft.filled(t, type: "weight", prev: SetRecord(w: 40, reps: 12))?.reps, 8)
        t.w = nil
        XCTAssertEqual(WorkoutDraft.filled(t, type: "weight", prev: SetRecord(w: 40, reps: 9))?.w, 40)
    }
    func testFinishedAndSummary() {
        var d = draft()
        XCTAssertTrue(d.finished().isEmpty)
        for s in d.blocks[0].sets.prefix(2) { d.toggle(s.id, prev: nil) }
        d.blocks[0].notes = " bien "
        let bike = d.blocks[2].sets[0].id
        d.update(bike) { $0.sec = 1200; $0.km = 5.5 }
        d.toggle(bike, prev: nil)
        let out = d.finished()
        XCTAssertEqual(out.map(\.name), ["Press", "Bici"]); XCTAssertEqual(out[0].notes, "bien")
        XCTAssertEqual(out[0].sets, [SetRecord(w: 20, reps: 10, kind: .warmup), SetRecord(w: 60, reps: 8)])
        XCTAssertEqual(out[1].sets, [SetRecord(durationSec: 1200, distanceKm: 5.5)])
        XCTAssertEqual(d.summary, .init(exercises: 3, sets: 2, cardioMinutes: 20, volume: 480))
        // Nada se pierde al guardarlo y leerlo del teléfono.
        XCTAssertEqual(try JSONDecoder().decode(WorkoutDraft.self, from: JSONEncoder().encode(d)), d)
    }
    func testClock() {
        var d = draft()
        let t = { Date(timeIntervalSince1970: 1000 + $0) }
        XCTAssertEqual(d.elapsed(t(60)), 60)
        d.pause(t(60)); d.pause(t(90))
        XCTAssertEqual(d.elapsed(t(200)), 60)
        d.resume(t(160)); d.resume(t(170))
        XCTAssertEqual(d.elapsed(t(200)), 100)
        XCTAssertEqual(SetText.clock(3725), "1:02:05"); XCTAssertEqual(SetText.clock(65.9), "1:05")
    }
    func testEditing() {
        var d = draft()
        let ids = d.blocks.map(\.id), now = d.blocks[0].sets[0].id
        d.move(ids[0], by: 1)
        XCTAssertEqual(d.blocks.map(\.id), [ids[1], ids[0], ids[2]])
        XCTAssertEqual(d.current.map { d.blocks[$0.block].sets[$0.set].id }, now)          // sigue en la misma serie
        d.move(ids[2], by: 1)
        d.select(block: ids[2]); XCTAssertEqual(d.current?.block, 2)
        d.addSet(to: ids[1]); XCTAssertEqual(d.current, .init(block: 0, set: 1))
        d.removeSet(d.blocks[0].sets[1].id); d.removeSet(d.blocks[0].sets[0].id)
        XCTAssertEqual(d.blocks[0].sets.count, 1)                                         // siempre queda una
        d.replace(ids[0], with: Exercise(id: 9, name: "Otro")); XCTAssertEqual(d.blocks[1].sets.count, 2)     // sin el calentamiento, que era para el otro peso
        d.replace(ids[0], with: Exercise(id: 3, name: "Plancha", type: "time")); XCTAssertEqual(d.blocks[1].sets, d.blocks[1].sets.map { var s = DraftSet(); s.id = $0.id; return s }); XCTAssertEqual(d.blocks[1].sets.count, 2)
        d.removeBlock(ids[0]); XCTAssertEqual(d.blocks.count, 2)
    }
    func testBump() {
        let ws = [Workout(id: "1", name: "", date: Date(timeIntervalSince1970: 0), ex: [WorkoutBlock(exerciseId: 1, name: "Press", sets: Array(repeating: SetRecord(w: 60, reps: 8), count: 3))])]
        var d = draft()
        let id = d.blocks[0].id
        let h = BlockHints.make(d.blocks[0], workouts: ws, units: kg)
        XCTAssertNil(h.prev(0)); XCTAssertEqual(h.prev(1)?.w, 60)
        XCTAssertEqual(h.bump?.to, 62.5); XCTAssertEqual(d.bumpApplied(id, h.bump), false)
        d.toggle(d.blocks[0].sets[1].id, prev: nil)
        d.apply(h.bump!, to: id, on: true)
        XCTAssertEqual(d.blocks[0].sets.map(\.w), [20, 60, 62.5]); XCTAssertEqual(d.bumpApplied(id, h.bump), true)
        d.apply(h.bump!, to: id, on: false); XCTAssertEqual(d.blocks[0].sets[2].w, 60)
        // Con meta 8-10 y la vez pasada en 8, todavía no toca subir.
        d.blocks[0].sets[0].target = DraftTarget(reps: 8, repsMax: 10)
        XCTAssertNil(BlockHints.make(d.blocks[0], workouts: ws, units: kg).bump)
        // Récord contra lo guardado y lo de hoy, una sola vez.
        let last = d.blocks[0].sets[2].id
        d.update(last) { $0.w = 65; $0.reps = 5 }
        d.toggle(last, prev: nil)
        XCTAssertEqual(d.record(last, workouts: ws)?.hit.kind, .weight)
        XCTAssertNil(d.record(d.blocks[0].sets[1].id, workouts: ws))
        XCTAssertNil(d.record(last, workouts: []))
        // En el resumen solo quedan los que siguen en pie.
        XCTAssertEqual(d.records(workouts: ws).map(\.mark), [Records.Mark(w: 65, reps: 5)])
        XCTAssertEqual(d.records(workouts: ws).first?.hit, Records.Hit(kind: .weight, prevW: 60, prevReps: 8))
        d.update(last) { $0.w = 50 }; XCTAssertTrue(d.records(workouts: ws).isEmpty)
        d.update(last) { $0.w = 65; $0.done = false }; XCTAssertTrue(d.records(workouts: ws).isEmpty)
        XCTAssertTrue(d.records(workouts: []).isEmpty)
    }
    func testTexts() {
        XCTAssertEqual(SetText.typed("62,5,", integer: false), "62,5"); XCTAssertEqual(SetText.typed("1.2.5", integer: false), "1.25")
        XCTAssertEqual(SetText.typed("8,5", integer: true), "85"); XCTAssertEqual(SetText.typed("62,", integer: false), "62,")
        XCTAssertEqual(DraftTarget(w: 61.25, reps: 8).text(kg), "61,25 kg × 8")
        XCTAssertEqual(DraftTarget(reps: 8, repsMax: 10).text(kg), "8-10 reps"); XCTAssertEqual(DraftTarget().text(kg), "")
        XCTAssertEqual(SetText.short(SetRecord(w: 60, reps: 8), type: "weight", lb), "132,3 lb × 8")
        XCTAssertEqual(SetText.short(SetRecord(durationSec: 1200, distanceKm: 3), type: "cardio", kg), "20 min · 3 km")
        XCTAssertEqual(SetText.next(DraftSet(target: DraftTarget(reps: 8)), type: "weight", prev: SetRecord(w: 60, reps: 7), kg), "60 kg × 8")
        var s = Settings(); XCTAssertEqual(s.restSeconds(3), 90)
        s["restDefault"] = 120; s["restByExercise"] = ["3": 60]
        XCTAssertEqual(s.restSeconds(3), 60); XCTAssertEqual(s.restSeconds(4), 120); XCTAssertTrue(s.voiceCues); XCTAssertFalse(s.lockAlarm)
    }
}
