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
            XCTAssertEqual(mine?.text ?? "", g["text"].string, at)
            if let l = g["label"].string { XCTAssertEqual(RoutineSets.label(for: ex, in: r, settings: settings, exercises: all), l, at) }
        }
    }
}
