// Plan de comida, planes pegados como texto, metas con fecha y lo que propone el coach:
// tienen que dar lo mismo que la web (Datos/plan-comida.json, lo hace plan-comida.mjs).
import XCTest
@testable import GymTrackCore

final class PlanComidaTests: XCTestCase {
    private var web: JSON!
    override func setUpWithError() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "plan-comida", withExtension: "json", subdirectory: "Datos"))
        web = try JSONDecoder().decode(JSON.self, from: Data(contentsOf: url))
    }

    func testDias() throws {
        for c in web["days"].array! {
            let day = c["day"].string!, p = try XCTUnwrap(c["prefs"].decode(Food.MealPlan.self), day)
            let goal = Food.PlanGoal(kcal: c["goal"]["kcal"].number!, protein: c["goal"]["protein_g"].number!, raised: false)
            let e = c["eaten"], eaten = Food.EatenSoFar(names: e["names"].array?.compactMap(\.string) ?? [], kcal: e["kcal"].number ?? 0, protein: e["protein_g"].number ?? 0)
            let meals = Food.buildDay(day, p, goal, eaten: eaten), want = c["meals"].array!, what = "\(day) \(p.meals) \(p.avoid)"
            XCTAssertEqual(meals.map(\.name), want.compactMap { $0["name"].string })
            for (m, w) in zip(meals, want) {
                XCTAssertEqual(m.dish, w["dish"].string, what); XCTAssertEqual(m.title, w["title"].string, what)
                XCTAssertEqual(m.options, w["options"].int, what); XCTAssertEqual(m.done, w["done"].bool, what)
                XCTAssertEqual(m.items.map { $0.food?.id }, w["items"].array!.map { $0[0].string }, what)
                for (i, x) in zip(m.items, w["items"].array!) {
                    XCTAssertEqual([i.grams!, i.kcal, i.protein], [x[1].number!, x[3].number!, x[4].number!], "\(what) \(i.name)")
                    XCTAssertEqual(i.countable, x[2].string != "sin"); XCTAssertEqual(i.qty, x[2].number, what)
                }
            }
            XCTAssertEqual(Food.nextDish(day, p, meal: "Cena"), c["next"].string, what)
        }
    }
    func testPalabrasQueNoSeComen() {
        for c in web["words"].array! {
            let out = Food.avoidWords(c["w"].string!)
            XCTAssertEqual(out.map(\.text), c["out"].array!.map { $0[0].string! })
            XCTAssertEqual(out.map { $0.foods.map(\.id) }, c["out"].array!.map { $0[1].array!.compactMap(\.string) })
        }
    }
    func testTextos() {
        for c in web["texts"].array! {
            let own = (c["own"].array ?? []).map { f in
                Food.Item(id: f["id"].string!, n: f["n"].string!, p: f["p"].number!, c: f["c"].number!, f: f["f"].number!, kcal: f["kcal"].number!, u: f["u"][0].string.map { Food.Portion($0, f["u"][1].number!) })
            }
            let r = Food.MealText.read(plan: c["text"].string!, own: own), days = c["days"].array!
            XCTAssertEqual(r.days.map(\.title), days.compactMap { $0["title"].string })
            for (d, w) in zip(r.days, days) {
                XCTAssertEqual(d.on, w["on"].array?.compactMap(\.int))
                XCTAssertEqual(d.meals.map(\.name), w["meals"].array!.compactMap { $0["name"].string })
                for (m, x) in zip(d.meals, w["meals"].array!) {
                    XCTAssertEqual(m.items.map(\.text), x["items"].array!.map { $0[0].string! })
                    for (i, y) in zip(m.items, x["items"].array!) {
                        XCTAssertEqual(i.food?.id, y[1].string, i.text); XCTAssertEqual(i.sure, y[2].bool, i.text)
                        XCTAssertEqual(i.grams, y[3].number, i.text); XCTAssertEqual(i.qty, y[4].number, i.text); XCTAssertEqual(i.about, y[5].bool, i.text)
                    }
                }
            }
        }
    }
    func testCoach() {
        for c in web["coach"].array! {
            let before = c["before"].array!.map { CoachMessage(role: $0["role"].string!, text: $0["text"].string!) }
            let r = CoachGoal.read(c["reply"].string!, before), what = c["reply"].string!
            XCTAssertEqual(r.text, c["text"].string, what); XCTAssertEqual(r.goal?.goal.rawValue, c["goal"]["goal"].string, what)
            XCTAssertEqual(r.goal?.deficit, c["goal"]["deficit"].number, what); XCTAssertEqual(r.goal?.days, c["goal"]["days"].int, what)
        }
    }
    func testMetasConFecha() {
        for c in web["targets"].array! {
            var db = Database(), log = Food.Log()
            let p = c["profile"]
            db.profile = UserProfile(sex: p["sex"].string, birthdate: p["birthdate"].string, heightCm: p["height_cm"].number, activityLevel: p["activity_level"].string, goal: p["goal"].string)
            db.bodyweight = [BodyweightLog(id: "1", weight: c["kg"].number!, date: "2026-12-28")]
            log.goals = c["goals"].decode(Food.Goals.self) ?? .init()
            log.targets = c["settings"].decode(Food.TargetSettings.self) ?? .init()
            let what = "\(c["proposal"]) \(c["kg"])"
            let prop = GoalProposal(goal: .init(rawValue: c["proposal"]["goal"].string!)!, deficit: c["proposal"]["deficit"].number!, days: c["proposal"]["days"].int!)
            log.targets = Food.proposed(prop, log, db: db, today: "2026-12-31")
            XCTAssertEqual(log.targets, c["next"].decode(Food.TargetSettings.self), what)
            log.goals.auto = true
            for w in c["days"].array! {
                let t = Food.computeTargets(log, db: db, today: "2026-12-31", day: w["day"].string!), e = Food.effectiveGoals(log.goals, t)
                XCTAssertEqual(t.goal.rawValue, w["goal"].string, what)
                XCTAssertEqual([t.kcal, t.protein, t.limit], [w["kcal"].number!, w["protein"].number!, w["limit"].number!], what)
                XCTAssertEqual(t.deficit, w["deficit"].number, what); XCTAssertEqual(Food.cutText(t), w["cut"].string, what)
                XCTAssertEqual(e.kcal, w["eff"][0].number); XCTAssertEqual(e.protein, w["eff"][1].number); XCTAssertEqual(e.auto, w["eff"][2].bool)
            }
            XCTAssertEqual(CoachGoal.context(log, db: db, today: "2026-12-31"), c["context"].string, what)
        }
    }

    // Guardar, anotar una comida, deshacer y recuperar de la copia.
    func testGuardarYAnotar() throws {
        var log = Food.Log(), db = Database()
        db.profile = UserProfile(sex: "m", birthdate: "2004-05-10", heightCm: 178, activityLevel: "active", goal: "lose_fat")
        db.bodyweight = [BodyweightLog(id: "1", weight: 82, date: "2026-12-28")]
        XCTAssertNil(Food.planDay(log, db: db))
        log.plan = Food.MealPlan(meals: 3)
        let day = "2027-01-02", now = Dates.startOfDay(Dates.day(day)!).addingTimeInterval(12 * 3600)
        var d = try XCTUnwrap(Food.planDay(log, db: db, day: day, today: day))
        XCTAssertEqual(d.kcal, d.goal!.kcal, accuracy: 60); XCTAssertFalse(d.empty)
        let m = try XCTUnwrap(Food.nextPlanned(d, now: now))
        XCTAssertEqual(m.name, "Almuerzo")
        let ids = Food.logPlanned(m, in: &log, day: day, now: now)
        d = try XCTUnwrap(Food.planDay(log, db: db, day: day, today: day))
        XCTAssertEqual(d.meals.map(\.done), [false, true, false]); XCTAssertEqual(d.eaten.kcal, m.kcal); XCTAssertEqual(d.kcal, d.goal!.kcal, accuracy: 60)
        XCTAssertEqual(log.entries.map(\.what.food?.src), log.entries.map { _ in Food.builtinSource })
        XCTAssertEqual(ids, log.entries.map(\.id))

        // Un plan pegado, con algo puesto a mano.
        var r = Food.MealText.read(plan: "Sábado\nAlmuerzo: 180 g de pollo, sopa azteca\nCena: sopa azteca")
        XCTAssertEqual(r.left, 2)
        r.resolve(r.items[1]) { $0.hand = .init(protein: 12, carbs: 0, fat: 0, kcal: 250) }
        XCTAssertEqual(r.left, 0)
        log.entries = []; log.plan = Food.MealPlan(kind: .text); log.plan!.text = r.plan(start: day)
        let back = try JSONDecoder().decode(Food.Log.self, from: JSONEncoder().encode(log))
        XCTAssertEqual(back, log)
        XCTAssertEqual(Food.planDay(back, db: db, day: day, today: day)?.meals.map(\.kcal), [547, 250])
        XCTAssertEqual(Food.planDay(back, db: db, day: "2027-01-03", today: day)?.empty, true)
        var other = Food.Log()
        _ = Backup.merge(back, into: &other)
        XCTAssertEqual(other.plan, log.plan)
        // La forma de la web: un plan armado allá se abre acá.
        let j = try JSONDecoder().decode(Food.MealPlan.self, from: Data(#"{"kind":"auto","meals":5,"avoid":["res"],"words":"","easy":true,"swaps":{"2027-01-01":{"Cena":"x"},"2027-01-09":{}}}"#.utf8))
        XCTAssertEqual(j.meals, 5); XCTAssertTrue(j.easy)
        var k = j; k.tidy(today: "2027-01-02"); XCTAssertEqual(Array(k.swaps.keys), ["2027-01-09"])
        // Días sin nombre: se repiten en orden desde que empezó.
        let t = Food.MealText.read(plan: "Día 1\nCena: 1 banano\nDía 2\nCena: 1 manzana").plan(start: "2027-01-02")
        XCTAssertEqual(["2027-01-02", "2027-01-03", "2027-01-04", "2027-01-01"].map { t.day($0)?.label }, ["Día 1", "Día 2", "Día 1", "Día 2"])
    }
}
