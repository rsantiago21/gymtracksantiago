// Las cuentas del cuerpo contra las del JS de la web (Datos/cuerpo-web.json).
@testable import GymTrackCore
import XCTest

final class CuerpoTests: XCTestCase {
    struct Case { let kind: String, db: Database, settings: Settings, heat: Heat, index: ExerciseIndex, want: JSON }
    static let file: JSON = {
        let url = Bundle.module.url(forResource: "cuerpo-web", withExtension: "json", subdirectory: "Datos")!
        return try! JSONDecoder().decode(JSON.self, from: Data(contentsOf: url))
    }()
    static let now = Dates.parse(file["now"].string!)!
    var now: Date { Self.now }

    static let cases: [Case] = file["cases"].array!.map { c in
        let i = c["input"]
        var db = Database()
        db.exercises = i["exercises"].array!.map { Exercise(id: $0["id"].int!, userId: $0["user_id"].string, name: $0["name"].string!, muscleGroup: $0["muscle_group"].string!, radarGroup: $0["radar_group"].string, type: $0["type"].string!) }
        db.anatomy = i["exerciseAnatomy"].array!.map { AnatomyRow(exerciseId: $0["exercise_id"].int!, muscleText: $0["muscle_text"].string!, zoneId: $0["zone_id"].string!, role: "primary", percent: $0["estimate_percent"].number!) }
        db.workouts = i["workouts"].array!.map { w in
            Workout(id: w["id"].string!, name: w["name"].string!, date: Dates.parse(w["date"].string!)!, ex: w["ex"].array!.map { b in
                WorkoutBlock(exerciseId: b["exercise_id"].int!, name: b["name"].string!, muscleGroup: b["muscle_group"].string!, type: b["type"].string!,
                             sets: b["sets"].array!.map { SetRecord(w: $0["w"].number!, reps: $0["reps"].int!, durationSec: $0["duration_sec"].int, kind: SetKind(rawValue: $0["kind"].string!)!) })
            })
        }
        db.bodyweight = i["bodyweight"].array!.map { BodyweightLog(id: $0["id"].string!, weight: $0["weight"].number!, bodyFat: $0["body_fat_pct"].number, date: $0["date"].string!) }
        db.measurements = i["body_measurements"].array!.map { m in
            Measurement(id: m["id"].string!, date: m["date"].string!, values: Dictionary(uniqueKeysWithValues: Measurement.fields.compactMap { f in m[f].number.map { (f, $0) } }))
        }
        db.profile = UserProfile(sex: i["userProfile"]["sex"].string, heightCm: i["userProfile"]["height_cm"].number)
        db.goals = UserGoals(targetWeightKg: i["userGoals"]["target_weight_kg"].number, targetBodyFatPct: i["userGoals"]["target_body_fat_pct"].number)
        let s = Settings(raw: ["units": .string(c["units"].string!)])
        return Case(kind: c["kind"].string!, db: db, settings: s, heat: Heat(db, settings: s), index: ExerciseIndex(db.exercises, archived: []), want: c["want"])
    }
    private func same(_ a: [String: Double], _ b: JSON, _ tol: Double = 1e-6, _ msg: String, line: UInt = #line) {
        let b = (b.object ?? [:]).compactMapValues(\.number)
        XCTAssertEqual(Set(a.keys), Set(b.keys), msg, line: line)
        for (k, v) in b { XCTAssertEqual(a[k] ?? -99, v, accuracy: tol, "\(msg) \(k)", line: line) }
    }

    func testSeriesPorZona() {
        for c in Self.cases { same(c.heat.sets(c.db.workouts, days: 7, now: now), c.want["totals"], 1e-6, c.kind) }
    }
    func testRecuperacion() {
        for c in Self.cases {
            let got = Recovery.compute(c.db.workouts, heat: c.heat, now: now), want = c.want["recovery"].object!
            XCTAssertEqual(Set(got.keys), Set(want.keys))
            for (z, r) in got {
                XCTAssertEqual(r.left, want[z]!["left"].number!, accuracy: 1e-4, "\(c.kind) \(z)")
                XCTAssertEqual(r.pct, want[z]!["pct"].number!, accuracy: 1e-6)
                XCTAssertEqual(r.hours, want[z]!["hours"].number!, accuracy: 1e-6)
                XCTAssertEqual(r.text, want[z]!["text"].string)
                XCTAssertEqual(r.last.timeIntervalSince(Dates.parse(want[z]!["last"].string!)!), 0, accuracy: 0.01)
            }
        }
    }
    func testFuerza() {
        for p in Self.file["curve"].array! { XCTAssertEqual(StrengthScore.score(level: p[0].number!), p[1].number!, accuracy: 1e-9) }
        let std = Self.file["standards"].object!
        XCTAssertEqual(Set(std.keys), Set(StrengthScore.standards.keys))
        for (k, v) in std {
            let s = StrengthScore.standards[k]!
            XCTAssertEqual(s.r, v["r"].number!, k); XCTAssertEqual(s.lower, v["lower"].bool ?? false, k)
            XCTAssertEqual(s.bw, v["bw"].number ?? 0, k); XCTAssertEqual(s.assist, v["assist"].bool ?? false, k)
        }
        for c in Self.cases {
            let s = StrengthScore.compute(c.db, settings: c.settings, heat: c.heat, now: now), w = c.want["strength"]
            XCTAssertEqual(s.overall, w["overall"].int); XCTAssertEqual(s.overallLabel, w["overallLabel"].string)
            XCTAssertEqual(s.relative, w["relative"].bool)
            let groups = w["groups"].object!
            XCTAssertEqual(Set(s.groups.keys), Set(groups.keys))
            for (g, x) in s.groups {
                XCTAssertEqual(x.score, groups[g]!["score"].int, "\(c.kind) \(g)"); XCTAssertEqual(x.label, groups[g]!["label"].string)
                XCTAssertEqual(x.bestName, groups[g]!["best"]["name"].string, "\(c.kind) \(g)")
                XCTAssertEqual(x.bestE1rm, groups[g]!["best"]["e1rm"].number!, accuracy: 1e-6)
            }
            same(s.heat, c.want["strengthHeat"], 1e-9, c.kind)
        }
    }
    func testFichaDelMusculo() {
        for c in Self.cases {
            let index = ZoneIndex(c.db.workouts, heat: c.heat, now: now), want = c.want["index"].object!
            XCTAssertEqual(Set(index.zones.keys), Set(want.keys))
            for (z, i) in index.zones {
                let w = want[z]!
                XCTAssertEqual(i.last.map(Dates.isoString), w["last"].string)
                XCTAssertEqual(Set(i.ex.keys.map(String.init)), Set(w["ex"].object!.keys))
                for (id, e) in i.ex {
                    let x = w["ex"][String(id)]
                    XCTAssertEqual(e.week, x["week"].int); XCTAssertEqual(e.share, x["share"].number!, accuracy: 1e-9)
                    XCTAssertEqual(Dates.isoString(e.last), x["last"].string)
                }
            }
        }
        let c = Self.cases[0]
        let card = MuscleCard("chest_upper", totals: c.heat.sets(c.db.workouts, days: 7, now: now), strength: .compute(c.db, settings: c.settings, heat: c.heat, now: now),
                              recovery: Recovery.compute(c.db.workouts, heat: c.heat, now: now), index: ZoneIndex(c.db.workouts, heat: c.heat, now: now))
        XCTAssertEqual(card.label, "Pecho"); XCTAssertEqual(card.parts.count, 3)
        XCTAssertEqual(card.parts.reduce(0) { $0 + $1.sets }, card.weekSets, accuracy: 1e-9)
    }
    func testSemanaYRacha() {
        for c in Self.cases {
            let s = WeekSummary(c.db.workouts, now: now), w = c.want["week"]
            for (got, want) in [(s.current, w["current"]), (s.previous, w["previous"])] {
                XCTAssertEqual(got.count, want["count"].int); XCTAssertEqual(got.sets, want["sets"].int)
                XCTAssertEqual(got.volume, want["volume"].number!, accuracy: 1e-6)
            }
            XCTAssertEqual(s.records.map(\.name), w["records"].array!.map { $0["name"].string! })
            for (r, x) in zip(s.records, w["records"].array!) { XCTAssertEqual(r.gain, x["gain"].number!, accuracy: 1e-9); XCTAssertEqual(r.reps, x["reps"].int) }
            XCTAssertEqual(WeekSummary.streak(c.db.workouts, now: now), c.want["streak"].int)
            let recap = WeekRecap(c.db.workouts, heat: c.heat, now: now)
            XCTAssertEqual(recap.workouts, c.want["recap"]["workouts"].int)
            XCTAssertEqual(recap.skipped, c.want["recap"]["skipped"].array!.compactMap(\.string))
        }
        XCTAssertEqual(WeekSummary.streak([], now: now), 0)
        XCTAssertNil(WeekRecap.status(0)); XCTAssertEqual(WeekRecap.status(9.9), .under)
        XCTAssertEqual(WeekRecap.status(10), .ok); XCTAssertEqual(WeekRecap.status(20), .ok); XCTAssertEqual(WeekRecap.status(20.1), .over)
    }
    func testRadarYNumeros() {
        for c in Self.cases {
            for days in [7, 30, 90] {
                let s = RangeStats(c.db, settings: c.settings, index: c.index, days: days, now: now), w = c.want["ranges"][String(days)]
                for (got, want) in [(s.current, w["cur"]), (s.previous, w["prev"])] {
                    XCTAssertEqual(got.count, want["count"].int); XCTAssertEqual(got.sets, want["sets"].int, "\(c.kind) \(days)")
                    XCTAssertEqual(got.volume, want["volume"].number!, accuracy: 1e-6); XCTAssertEqual(got.records, want["prs"].int, "\(c.kind) \(days)")
                }
                same(s.groups.mapValues(Double.init), w["sets"], 1e-9, "\(c.kind) \(days)")
                same(s.previousGroups.mapValues(Double.init), w["prevSets"], 1e-9, "\(c.kind) \(days) antes")
                XCTAssertTrue(s.radar.allSatisfy { (0...1).contains($0) })
            }
        }
        let s = RangeStats(Self.cases[0].db, settings: Self.cases[0].settings, index: Self.cases[0].index, days: 30, now: now)
        XCTAssertEqual(s.goals["chest"]!, 12.0 * 30 / 7, accuracy: 1e-9)
    }
    func testProgresoDeZona() {
        for c in Self.cases {
            for (z, w) in c.want["zones"].object! {
                let p = MuscleProgress([z], c.db, index: c.index, now: now)
                let want = Dictionary(uniqueKeysWithValues: w["ex"].array!.map { ($0[0].int!, $0) })
                XCTAssertEqual(Set(p.exercises.map(\.id)), Set(want.keys), "\(c.kind) \(z)")
                for e in p.exercises { XCTAssertEqual(e.sessions, want[e.id]?[1].int); XCTAssertEqual(e.volume, want[e.id]?[2].number ?? -1, accuracy: 1e-6) }
                XCTAssertEqual(p.sets, w["stats"]["sets"].int); XCTAssertEqual(p.volume, w["stats"]["volume"].number!, accuracy: 1e-6)
                XCTAssertEqual(p.best1RM, w["stats"]["best1RM"].number!, accuracy: 1e-6)
                XCTAssertEqual(p.points.count, w["points"].array!.count)
                let units = Units(c.settings.units)
                for (a, b) in zip(p.points, w["points"].array!) { XCTAssertEqual(units.display(a.value), b[1].number!, accuracy: 0.11) }
            }
            for e in MuscleProgress(["lats"], c.db, index: c.index, now: now).exercises {
                XCTAssertEqual(MuscleProgress.sessions(e.exercise, c.db, index: c.index).count, e.sessions)
            }
        }
    }
    func testMetas() {
        for c in Self.cases {
            let g = BodyGoals(c.db, units: Units(c.settings.units)), w = c.want["goals"]
            for (got, want) in [(g.weight, w["weight"]), (g.fat, w["fat"])] {
                XCTAssertEqual(got.goal, want["goal"].number); XCTAssertEqual(got.now, want["now"].number)
                XCTAssertEqual(got.left, want["left"].number); XCTAssertEqual(got.done, want["done"].bool ?? false)
                XCTAssertEqual(got.unit, want["unit"].string); XCTAssertEqual(got.text, want["text"].string ?? ""); XCTAssertEqual(got.say, want["say"].string ?? "")
            }
            let f = BodyGoals.bodyFat(c.db)
            XCTAssertEqual(f?.main.value, c.want["fat"]["main"]["value"].number); XCTAssertEqual(f?.main.method, c.want["fat"]["main"]["method"].string)
            XCTAssertEqual(f?.other?.value, c.want["fat"]["other"]["value"].number)
        }
    }
    // Una copia propia de un ejercicio del catálogo no cuenta doble.
    func testCopiaPropiaNoCuentaDoble() {
        var db = Database()
        db.exercises = [Exercise(id: 1, name: "Sentadilla", muscleGroup: "Piernas"), Exercise(id: 2, userId: "u", name: "Sentadilla", muscleGroup: "Piernas")]
        let sets = [SetRecord(w: 100, reps: 5)]
        db.workouts = [Workout(id: "a", name: "A", date: now, ex: [WorkoutBlock(exerciseId: 1, name: "Sentadilla", sets: sets)]),
                       Workout(id: "b", name: "B", date: now.addingTimeInterval(-86400), ex: [WorkoutBlock(exerciseId: 2, name: "Sentadilla", sets: sets)])]
        let p = MuscleProgress(["quads"], db, index: ExerciseIndex(db.exercises, archived: []), now: now)
        XCTAssertEqual(p.exercises.map(\.id), [2]); XCTAssertEqual(p.exercises.first?.sessions, 2); XCTAssertEqual(p.sets, 2)
    }
    func testElegirPorMusculo() {
        let c = Self.cases[0]
        let front = MuscleExercises("front_delts", c.db, index: c.index)
        XCTAssertTrue(front.direct.contains { $0.name == "Press militar" })
        XCTAssertTrue(front.also.contains { $0.name == "Elevaciones laterales" })
        XCTAssertFalse(front.also.contains { $0.name == "Press militar" })     // no se repite
        XCTAssertEqual(MuscleExercises("chest_upper", c.db, index: c.index).direct.count, 3)
        // Un archivado no sale para elegir.
        XCTAssertFalse(MuscleExercises("lats", c.db, index: ExerciseIndex(c.db.exercises, archived: [6])).all.contains { $0.id == 6 })
    }
}
