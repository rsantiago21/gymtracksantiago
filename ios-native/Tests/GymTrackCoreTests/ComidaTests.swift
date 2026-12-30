// Comida: las mismas entradas que se corrieron en el JS de la web
// (Datos/comida-web.json) tienen que dar lo mismo acá.
import XCTest
@testable import GymTrackCore

final class ComidaTests: XCTestCase {
    private var web: JSON!
    override func setUpWithError() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "comida-web", withExtension: "json", subdirectory: "Datos"))
        web = try JSONDecoder().decode(JSON.self, from: Data(contentsOf: url))
    }
    private func ms(_ e: JSON) -> JSON {                     // la hora de la prueba es local, no UTC
        var e = e
        if let v = e["created_at"].number { e["created_at"] = .number(v - Double(TimeZone.current.secondsFromGMT(for: Date(timeIntervalSince1970: v / 1000))) * 1000) }
        return e
    }
    private var entries: [Food.Entry] { (web["day"]["entries"].array ?? []).compactMap { ms($0).decode(Food.Entry.self) } }

    func testFoodsMacrosAndUnits() {
        let list = web["foods"].array!
        XCTAssertEqual(Food.foods.count, list.count)
        for (f, w) in zip(Food.foods, list) {
            XCTAssertEqual(f.id, w["id"].string); XCTAssertEqual(f.n, w["n"].string)
            for m in w["macros"].array! {
                let r = f.macros(m[0].number!)
                XCTAssertEqual([r.protein, r.carbs, r.fat, r.kcal], [m[1].number!, m[2].number!, m[3].number!, m[4].number!], "\(f.id) \(m[0].number!)")
            }
            XCTAssertEqual(f.unit?.one, w["unit"]["one"].string, f.id); XCTAssertEqual(f.unit?.many, w["unit"]["many"].string)
            XCTAssertEqual(f.unit?.g, w["unit"]["g"].number); XCTAssertEqual(f.unit?.short, w["unit"]["short"].string)
        }
    }
    func testSearchAndUsda() {
        for s in web["search"].array! { XCTAssertEqual(Food.search(s["q"].string!).map(\.id), s["ids"].array!.compactMap(\.string), s["q"].string!) }
        for s in web["english"].array! { XCTAssertEqual(Food.englishQuery(s["q"].string!), s["en"].string) }
        let foods = Food.parseUsda(web["usda"]["json"]), want = web["usda"]["foods"].array!
        XCTAssertEqual(foods.count, want.count)
        for (f, w) in zip(foods, want) {
            XCTAssertEqual(f.id, w["id"].string); XCTAssertEqual(f.n, w["n"].string); XCTAssertEqual(f.src, w["src"].string)
            XCTAssertEqual([f.p, f.c, f.f, f.kcal], [w["p"].number!, w["c"].number!, w["f"].number!, w["kcal"].number!])
        }
        let url = Food.usdaURL("chicken breast", key: "")!.absoluteString
        XCTAssertTrue(url.contains("api_key=DEMO_KEY") && url.contains("query=chicken%20breast") && url.contains("dataType=SR%20Legacy"), url)
    }
    func testDay() {
        let d = web["day"]
        XCTAssertEqual(entries.count, 8)
        var log = Food.Log(); log.entries = entries
        log.goals = .init(protein: 150, kcal: 2000, auto: false)
        let s = Food.daySummary(log, day: "2026-12-30")
        XCTAssertEqual(s.meals.map(\.name), d["meals"].array!.compactMap { $0["name"].string })
        XCTAssertEqual(s.meals.map(\.at), d["meals"].array!.compactMap { $0["at"].number })
        for (m, w) in zip(s.meals, d["meals"].array!) {
            XCTAssertEqual(m.items.map(\.id), w["ids"].array!.compactMap(\.string))
            XCTAssertEqual(m.protein, w["protein"].number!, accuracy: 1e-9); XCTAssertEqual(m.kcal, w["kcal"].number!)
        }
        XCTAssertEqual(entries.map(\.what.amountText), d["amounts"].array!.compactMap(\.string))
        XCTAssertEqual(Food.recent(log).map(\.id), d["recent"].array!.compactMap(\.string))
        for g in d["guess"].array! {
            XCTAssertEqual(Food.guessMeal(Dates.startOfDay(Date()).addingTimeInterval(g[0].number! * 3600)), g[1].string)
        }
        XCTAssertEqual(s.protein, web["summary"]["protein"].number!, accuracy: 1e-9); XCTAssertEqual(s.kcal, web["summary"]["kcal"].number)
        XCTAssertEqual(s.carbs, web["summary"]["carbs"].number!, accuracy: 1e-9); XCTAssertEqual(s.fat, web["summary"]["fat"].number!, accuracy: 1e-9)
        XCTAssertEqual(s.goals.protein, 150); XCTAssertEqual(s.kcalLeft, 985)
        for (a, w) in zip(Food.lastDays(log, 7, today: "2026-12-30"), web["days"].array!) {
            XCTAssertEqual(a.day, w["day"].string); XCTAssertEqual(a.protein, w["protein_g"].number!, accuracy: 1e-9)
            XCTAssertEqual(a.kcal, w["kcal"].number); XCTAssertEqual(a.count, w["count"].int)
        }
        XCTAssertEqual(Food.dateLabel("2026-12-30", today: "2026-12-30"), "Hoy")
        XCTAssertEqual(Food.dateLabel("2026-12-29", today: "2026-12-30"), "Ayer")
    }
    func testTargets() {
        for (n, c) in web["targets"].array!.enumerated() {
            let i = c["in"]
            var db = Database(), log = Food.Log()
            db.profile = UserProfile(sex: i["profile"]["sex"].string, birthdate: i["profile"]["birthdate"].string, heightCm: i["profile"]["height_cm"].number,
                                     activityLevel: i["profile"]["activity_level"].string, goal: i["profile"]["goal"].string)
            db.bodyweight = i["bw"].array!.map { BodyweightLog(id: $0["date"].string!, weight: $0["weight"].number!, date: $0["date"].string!) }
            db.goals.targetWeightKg = i["goals"]["target_weight_kg"].number
            log.targets = .init(goal: i["set"]["goal"].string, activity: i["set"]["activity"].string)
            log.scans = i["scans"].array!.compactMap { $0.decode(Food.Scan.self) }
            let t = Food.computeTargets(log, db: db, today: "2026-12-30")
            XCTAssertEqual(t.ok, c["ok"].bool, "caso \(n)"); XCTAssertEqual(t.missing, c["missing"].array!.compactMap(\.string))
            XCTAssertEqual(t.goal.rawValue, c["goal"].string); XCTAssertEqual(t.byScan, c["method"].string == "katch")
            if t.ok {
                XCTAssertEqual([t.ree, t.tdee, t.kcal, t.protein, t.weeklyKg], ["ree", "tdee", "kcal", "protein", "weekly"].map { c[$0].number! }, "caso \(n)")
                XCTAssertEqual(t.floored, c["floored"].bool); XCTAssertEqual(t.weeks, c["weeks"].int, "caso \(n)")
                XCTAssertEqual(Food.steps(t, units: Units("kg")).count, 5)
            }
            let goals: [Food.Goals] = [.init(), .init(protein: 150, kcal: 2000), .init(protein: 150, kcal: 2000, auto: true), .init(auto: false)]
            for (g, w) in zip(goals, c["eff"].array!) {
                let e = Food.effectiveGoals(g, t)
                XCTAssertEqual(e.protein, w["protein_g"].number); XCTAssertEqual(e.kcal, w["kcal"].number); XCTAssertEqual(e.auto, w["auto"].bool)
            }
        }
    }
    func testScanForm() {
        func make(_ w: Double?, _ bf: Double?, _ l: Double?, lb: Bool = false) -> Result<Food.Scan, Food.Problem> {
            Food.makeScan(date: "2026-12-30", weight: w, bodyFat: bf, lean: l, muscle: nil, visceral: nil, water: nil, note: " ", units: Units(lb ? "lb" : "kg"))
        }
        if case .success = make(nil, nil, nil) { XCTFail() }
        if case .success = make(80, 75, nil) { XCTFail() }
        if case .success = make(70, nil, 71) { XCTFail() }
        guard case .success(let s) = make(175, 17.2, nil, lb: true) else { return XCTFail() }
        XCTAssertEqual(s.weight, 79.4); XCTAssertEqual(s.leanMass, 65.7); XCTAssertNil(s.note)
    }

    // El archivo guardado tiene la forma de la web y aguanta datos dañados.
    func testSavedShape() throws {
        var log = Food.Log(); log.entries = entries
        let j = JSON.from(log)
        XCTAssertEqual(j["entries"][1]["qty"].number, 2); XCTAssertNil(j["entries"][3].object?["qty"])
        XCTAssertNotNil(j["entries"][7].object?["qty"])                      // por gramos, elegido
        XCTAssertEqual(j["entries"][1]["food"]["u"][1].number, 50)
        XCTAssertEqual(j.decode(Food.Log.self)?.entries, log.entries)
        var bad = j; bad["entries"] = .array([.string("x"), j["entries"][0]]); bad["goals"] = "nada"
        XCTAssertEqual(bad.decode(Food.Log.self)?.entries.map(\.id), ["a"])
    }

    func testDraftAddAndSave() {
        var log = Food.Log(); log.entries = entries
        var d = Food.Draft(log, day: "2026-12-30", meal: nil, now: Dates.day("2026-12-30")!)
        XCTAssertEqual(d.meal, "Almuerzo"); XCTAssertFalse(d.locked); XCTAssertFalse(d.dirty)
        XCTAssertEqual(d.shown.map(\.entryId), ["d", "f"])
        XCTAssertEqual(d.mealNames, ["Desayuno", "Almuerzo", "Merienda", "Cena", "De madrugada", "Pre-entreno"])
        d.pick(meal: "Cena")
        // Huevo: la última vez se anotó por cantidad el 30 → empieza por cantidad y vacío.
        let egg = d.add(Food.byId["huevo"]!, log: log)
        XCTAssertEqual(d.rows.last?.byQty, true); XCTAssertEqual(d.rows.last?.amount, ""); XCTAssertTrue(d.dirty)
        XCTAssertEqual(d.problem()?.row, egg)
        d.update(egg) { $0.amount = "3"; $0.recalc() }
        XCTAssertEqual(d.rows.last?.what.grams, 150); XCTAssertEqual(d.rows.last?.what.kcal, 215); XCTAssertNil(d.problem())
        d.update(egg) { $0.setMode(byQty: false) }
        XCTAssertEqual(d.rows.last?.amount, "150"); XCTAssertNil(d.rows.last?.what.qty)
        d.update(egg) { $0.setMode(byQty: true) }
        XCTAssertEqual(d.rows.last?.amount, "3")
        d.update(egg) { $0.amount = "150"; $0.recalc() }
        XCTAssertEqual(d.problem()?.text, "¿150 huevos? Si es el peso, tocá “g”.")
        d.update(egg) { $0.amount = "2,5"; $0.recalc() }
        let steak = d.add(Food.byId["res-magra-cocida"]!, log: log)          // la carne se pesa
        XCTAssertEqual(d.rows.last?.byQty, false)
        d.update(steak) { $0.amount = "170"; $0.recalc() }
        let shake = d.addManual("Batido")
        d.update(shake) { $0.proteinText = "24"; $0.kcalText = "120,4"; $0.recalc() }
        _ = d.addManual("")                                                  // en blanco: no se guarda
        XCTAssertNil(d.problem())

        // Mientras tanto se anotó otra cosa: no se pierde.
        log.entries.append(Food.Entry(id: "z", date: "2026-12-30", meal: "Cena", createdAt: 1, what: .init(name: "Té")))
        d.commit(to: &log)
        XCTAssertEqual(log.entries.count, 12)
        let new = log.entries.suffix(3)
        XCTAssertEqual(new.map(\.meal), ["Cena", "Cena", "Cena"])
        XCTAssertEqual(new.map(\.what.amountText), ["2,5 huevos", "170 g", ""])
        XCTAssertEqual(new.map(\.what.kcal), [179, 298, 120])
        XCTAssertTrue(log.entries.contains { $0.id == "z" })
        XCTAssertEqual(d.saveTemplate("  Cena   fuerte ", in: &log), "Cena fuerte")
        XCTAssertEqual(log.saved.first?.items.count, 4)       // con lo que ya tenía la cena
    }
    func testManualHugeNumber() {
        var d = Food.Draft(Food.Log(), day: "2026-12-30")
        let id = d.addManual("Batido")
        d.update(id) { $0.proteinText = String(repeating: "9", count: 25); $0.kcalText = String(repeating: "9", count: 25); $0.recalc() }
        XCTAssertEqual(d.kcal, 99_999); XCTAssertEqual(d.protein, 9_999)
        XCTAssertEqual(Food.big(d.kcal), "99\u{00a0}999")
    }
    func testDraftEditMoveDelete() {
        var log = Food.Log(); log.entries = entries
        var d = Food.Draft(log, day: "2026-12-30", meal: "almuerzo")
        XCTAssertTrue(d.locked)
        d.update("d") { $0.amount = "320"; $0.recalc() }                     // sin valores por 100 g: en proporción
        XCTAssertEqual(d.shown.first?.what.kcal, 416); XCTAssertEqual(d.shown.first?.what.carbs, 89.6)
        d.move("f", to: "Cena")
        XCTAssertEqual(d.shown.count, 1)
        d.commit(to: &log)
        XCTAssertEqual(log.entries.count, 8)
        XCTAssertEqual(log.entries.first { $0.id == "f" }?.meal, "Cena"); XCTAssertEqual(log.entries.first { $0.id == "d" }?.what.grams, 320)
        XCTAssertEqual(log.entries.first { $0.id == "a" }, entries[0])        // lo no tocado queda igual

        var e = Food.Draft(log, day: "2026-12-30", meal: "Almuerzo")
        e.update("d") { $0.gone = true }
        XCTAssertTrue(e.wiped && e.dirty)
        e.commit(to: &log)
        XCTAssertNil(log.entries.first { $0.id == "d" })
        var o = Food.Draft(log, day: "2026-12-30")
        o.isOther = true; o.otherName = "  pre  gym"
        XCTAssertEqual(o.current, "Pre gym")
        o.add([.init(name: "Té", kcal: 5)])
        o.commit(to: &log)
        XCTAssertEqual(log.entries.last?.meal, "Pre gym")
    }

    func testHealthPlan() {
        var log = Food.Log(); log.entries = entries
        let all = Set(Food.Nutrient.allCases)
        XCTAssertTrue(Food.healthPlan(log, .init(), allowed: all).save.isEmpty)     // sin permiso todavía
        var led = Food.HealthLedger(since: "2026-12-30")
        func apply(_ p: (delete: [Food.HealthPoint], save: [Food.HealthPoint])) {
            p.delete.forEach { led.sent[$0.key] = nil }; p.save.forEach { led.sent[$0.key] = $0 }
        }
        // Solo desde hoy: lo del 28 y el 29 no se manda.
        var p = Food.healthPlan(log, led, allowed: all)
        XCTAssertFalse(p.save.contains { ["g", "h"].contains($0.entry) }); XCTAssertTrue(p.delete.isEmpty)
        XCTAssertEqual(p.save.filter { $0.entry == "b" }.count, 4); XCTAssertEqual(p.save.filter { $0.entry == "a" }.count, 2)
        apply(p)
        p = Food.healthPlan(log, led, allowed: all)
        XCTAssertTrue(p.save.isEmpty && p.delete.isEmpty)
        // Editar cambia solo lo que cambió; borrar quita lo suyo.
        log.entries[1].what.protein = 20
        log.entries.removeAll { $0.id == "a" }
        p = Food.healthPlan(log, led, allowed: all)
        XCTAssertEqual(p.save.map(\.key), ["b|protein"]); XCTAssertEqual(p.delete.map(\.key), ["a|kcal", "a|protein", "b|protein"])
        // Sin permiso para proteína no se intenta tocarla.
        XCTAssertEqual(Food.healthPlan(log, led, allowed: [.kcal]).delete.map(\.key), ["a|kcal"])
        apply(p)
        // Cena de ayer anotada hoy: va, con la hora de la cena de ayer.
        let now = Dates.day("2026-12-30")!
        log.entries.append(Food.Entry(id: "y", date: "2026-12-29", meal: "Cena", createdAt: now.timeIntervalSince1970 * 1000, what: .init(name: "Pizza", kcal: 600)))
        p = Food.healthPlan(log, led, allowed: all)
        XCTAssertEqual(p.save.map(\.key), ["y|kcal"])
        XCTAssertEqual(p.save.first?.when, Dates.startOfDay(Dates.day("2026-12-29")!).addingTimeInterval(19.5 * 3600))
    }
    func testDemoAndNumbers() {
        let log = Food.demo()
        let days = Food.lastDays(log, 7)
        XCTAssertGreaterThan(days.filter { $0.count > 0 }.count, 4)
        XCTAssertGreaterThan(days[3].protein, 80); XCTAssertLessThan(days[3].kcal, 3500)
        XCTAssertTrue(Food.computeTargets(log, db: DemoData.database()).ok)
        XCTAssertEqual(Food.big(2400), "2\u{00a0}400"); XCTAssertEqual(Food.big(1234.5), "1\u{00a0}234,5"); XCTAssertEqual(Food.big(0.25, max: 2), "0,25")
        XCTAssertEqual(Food.big(99.96), "100")
    }
}
