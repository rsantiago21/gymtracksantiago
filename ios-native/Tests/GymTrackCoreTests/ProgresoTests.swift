// Compara las cuentas de Progreso con las de la web (Datos/progreso-generar.mjs).
import XCTest
@testable import GymTrackCore

final class ProgresoTests: XCTestCase {
    static let web: JSON = {
        let url = Bundle.module.url(forResource: "progreso", withExtension: "json", subdirectory: "Datos")!
        return try! JSONDecoder().decode(JSON.self, from: Data(contentsOf: url))
    }()
    private var web: JSON { Self.web }
    private func same(_ a: Double?, _ b: JSON, _ m: String, tol: Double = 1e-9, line: UInt = #line) {
        if let a, let b = b.number { XCTAssertEqual(a, b, accuracy: tol, m, line: line) } else { XCTAssertTrue(a == nil && b.isNull, "\(m): \(String(describing: a)) / \(b)", line: line) }
    }

    func testMetrics() {
        let now = Dates.parse(web["now"].string!)!
        for (i, c) in web["metrics"].array!.enumerated() {
            let x = c["in"], kg = x["kg"].number, h = x["h"].number, sex = x["sex"].string, act = x["act"].string
            let bmi = BodyMetrics.bmi(kg: kg, heightCm: h), tmi = BodyMetrics.tmi(kg: kg, heightCm: h)
            let age = BodyMetrics.age(x["birth"].string, now: now), bmr = BodyMetrics.bmr(kg: kg, heightCm: h, age: age, sex: sex)
            same(bmi, c["bmi"], "imc \(i)"); same(tmi, c["tmi"], "tmi \(i)"); same(age.map(Double.init), c["age"], "edad \(i)")
            same(bmr, c["bmr"], "tmb \(i)"); same(BodyMetrics.tdee(bmr: bmr, activity: act), c["tdee"], "tdee \(i)")
            same(BodyMetrics.idealWeight(heightCm: h, sex: sex), c["ideal"], "ideal \(i)")
            same(BodyMetrics.navyFat(sex: sex, heightCm: h, neck: x["neck"].number, waist: x["waist"].number, hips: x["hips"].number), c["navy"], "navy \(i)")
            XCTAssertEqual(BodyMetrics.bmiCategory(bmi), c["cat"].string)
            XCTAssertEqual(BodyMetrics.bmiCategory(bmi, activity: act), c["catAct"].string)
            XCTAssertEqual(BodyMetrics.tmiCategory(tmi), c["tmiCat"].string)
            XCTAssertEqual(BodyMetrics.waistRiskLabel(BodyMetrics.waistRisk(x["waist"].number, sex: sex)), c["risk"].string)
        }
    }

    func testSummary() {
        for (i, c) in web["summaries"].array!.enumerated() {
            let x = c["in"], p = x["userProfile"], g = x["userGoals"], units = Units(x["units"].string!)
            let logs = x["bodyweight"].array!.map { BodyweightLog(id: $0["id"].string!, weight: $0["weight"].number!, bodyFat: $0["body_fat_pct"].number, date: $0["date"].string!) }
            let ms = x["body_measurements"].array!.map { m in
                Measurement(id: m["id"].string!, date: m["date"].string!, values: ["neck", "waist", "hips"].reduce(into: [:]) { $0[$1] = m[$1].number })
            }
            let s = BodySummary(weights: logs, measurements: ms, profile: UserProfile(sex: p["sex"].string, heightCm: p["height_cm"].number),
                                goals: UserGoals(targetWeightKg: g["target_weight_kg"].number, targetBodyFatPct: g["target_body_fat_pct"].number), units: units)
            let html = c["html"].array!.compactMap(\.string)
            for (mine, k) in [(s.weightGoal, "weight"), (s.fatGoal, "fat")] {
                let w = c["goals"][k]
                same(mine.goal, w["goal"], "meta \(k) \(i)"); same(mine.now, w["now"], "hoy \(k) \(i)"); same(mine.left, w["left"], "falta \(k) \(i)", tol: 0.051)
                if mine.goal != nil {
                    XCTAssertEqual(mine.done, w["done"].bool, "\(k) \(i)")
                    if !mine.done { XCTAssertEqual(mine.arrow, w["text"].string, "\(k) \(i)") }
                }
            }
            let t = BodySummary.trend(logs)
            same(t?.perWeek, c["trend"]["perWeek"], "tendencia \(i)", tol: 1e-7)
            XCTAssertEqual(t?.days, c["trend"]["days"].int)
            same(PhotoLog.weight(near: c["nearDate"].string!, logs), c["near"], "peso cerca \(i)")
            guard !logs.isEmpty else { XCTAssertNil(s.weight); continue }
            XCTAssertTrue(html.contains(s.change), "\(i): \(s.change) / \(html)")
            XCTAssertTrue(html.contains(s.pace), "\(i): \(s.pace) / \(html)")
            XCTAssertTrue(html.contains(s.paceHint), "\(i): \(s.paceHint) / \(html)")
            XCTAssertTrue(html.contains(BodySummary.one(s.weight!)), "\(i)")
            if !s.fatNote.isEmpty { XCTAssertTrue(html.contains("\(s.fatGoal.goal == nil && s.fatGoal.now == nil ? "sin medir todavía" : "hoy \(s.fatGoal.nowText)") · \(s.fatNote)"), "\(i): \(s.fatNote) / \(html)") }
        }
    }

    private func training() -> (Database, JSON, Date) {
        let t = web["training"]
        var db = Database()
        db.exercises = t["in"]["exercises"].array!.map { Exercise(id: $0["id"].int!, name: $0["name"].string!, muscleGroup: $0["muscle_group"].string!, type: $0["type"].string!) }
        db.anatomy = t["in"]["anatomy"].array!.map { AnatomyRow(exerciseId: $0["exercise_id"].int!, muscleText: "", zoneId: $0["zone_id"].string!, role: "", percent: 50) }
        db.workouts = t["in"]["workouts"].array!.map { w in
            Workout(id: w["id"].string!, name: "Entreno", date: Dates.parse(w["date"].string!)!, ex: w["ex"].array!.map { b in
                WorkoutBlock(exerciseId: b["exercise_id"].int, name: b["name"].string!, sets: b["sets"].array!.map {
                    SetRecord(w: $0["w"].number!, reps: $0["reps"].int!, durationSec: $0["duration_sec"].int, kind: SetKind(rawValue: $0["kind"].string!)!)
                })
            })
        }
        return (db, t, Dates.parse(web["now"].string!)!)
    }

    func testRecords() {
        let (db, t, _) = training(), mine = RecordBook(db.workouts).entries, web = t["records"].array!
        XCTAssertEqual(mine.map(\.key), web.map { $0["key"].string! })
        for (a, b) in zip(mine, web) {
            XCTAssertEqual(a.name, b["name"].string); XCTAssertEqual(a.sets, b["sets"].int)
            XCTAssertEqual(a.lastDate.timeIntervalSince1970, Dates.parse(b["last"].string!)!.timeIntervalSince1970, accuracy: 0.01)
            for (m, k) in [(Optional(a.heaviest), "heaviest"), (Optional(a.mostReps), "mostReps"), (a.best1rm, "best")] {
                same(m?.w, b[k]["w"], "\(a.key) \(k)"); XCTAssertEqual(m?.reps, b[k]["reps"].int)
                if let m { XCTAssertEqual(m.date.timeIntervalSince1970, Dates.parse(b[k]["date"].string!)!.timeIntervalSince1970, accuracy: 0.01) }
            }
        }
        XCTAssertEqual(RecordBook(db.workouts).search("SENTAD").map(\.key), ["sentadilla"])
    }

    func testStageAndZones() {
        let (db, t, now) = training()
        XCTAssertEqual(ProgressStats.setsPerWeek(db.workouts, now: now), t["setsWeek"].array!.compactMap(\.int))
        XCTAssertEqual(ProgressStats.workouts(db.workouts, days: 30, now: now), t["month"].int)
        XCTAssertEqual(ProgressStats.weekNames(2, now: now), ["Semana del 21/12", "Esta semana"])
        for z in t["zones"].array! {
            let p = ZoneProgress(zones: [z["zone"].string!], db: db, now: now)
            XCTAssertEqual(p.rows.map(\.id), z["rows"].array!.map { $0[0].int! })
            for (a, b) in zip(p.rows, z["rows"].array!) { XCTAssertEqual(a.sessions, b[1].int); same(a.volume, b[2], "volumen") }
            XCTAssertEqual(p.sets30, z["stats"]["sets"].int)
            same(p.volume30, z["stats"]["volume"], "volumen 30"); same(p.best1RM30, z["stats"]["best1RM"], "1RM 30")
            XCTAssertEqual(p.volumeByDay.count, z["series"].array!.count)
            for (a, b) in zip(p.volumeByDay, z["series"].array!) { same(a.value, b["y"], "serie", tol: 0.051) }
        }
        let plank = ExerciseProgress(db.exercises[4], db.workouts)
        XCTAssertEqual(plank.metric, .time)
        XCTAssertGreaterThan(plank.points(Units("kg")).map(\.value).max() ?? 0, 29)
    }

    func testGeneralHeat() {
        let h = ProgressStats.generalHeat(["chest_mid": 0.6, "chest_upper": 0.2, "lats": 1, "traps": 0.3, "quads": 0.5])
        XCTAssertEqual(h["chest"], 0.6); XCTAssertEqual(h["lower_back"], 1); XCTAssertEqual(h["hamstrings"], 0.5); XCTAssertNil(h["neck"])
    }

    // Guardar un formulario no pisa lo que cambió en otro lado mientras tanto.
    func testMergeMeasures() {
        let out = BodyMeasures.merge(["waist": 84, "neck": 39, "hips": 98], from: ["waist": 85, "hips": 98], to: ["waist": 85, "chest": 100])
        XCTAssertEqual(out, ["waist": 84, "neck": 39, "chest": 100])
    }

    func testPhotos() {
        XCTAssertEqual(PhotoLog.parse("2026-12-30-frente.jpg")?.pose, "frente")
        for bad in ["2026-12-30-otra.jpg", "x.jpg", "2026-12-30-frente.png", ".DS_Store", "2026-12-30.jpg"] { XCTAssertNil(PhotoLog.parse(bad), bad) }
        let ms = [Measurement(id: "1", date: "2026-11-30", values: ["biceps_r": 35, "chest": 101, "waist": 86]),
                  Measurement(id: "2", date: "2026-12-10", values: ["neck": 39]), Measurement(id: "3", date: "2026-12-30", values: ["biceps_r": 35.5, "waist": 84.2, "neck": 39])]
        let e = PhotoLog.entries(files: ["2026-12-30-lado.jpg", "2026-12-30-frente.jpg", "2026-10-01-espalda.jpg", "nada"], measurements: ms)
        XCTAssertEqual(e.map(\.date), ["2026-12-30", "2026-11-30", "2026-10-01"])
        XCTAssertEqual(e[0].cover, "frente"); XCTAssertEqual(e[2].cover, "espalda"); XCTAssertFalse(e[2].hasMeasures)
        XCTAssertEqual(PhotoLog.subtitle(e[0], today: "2026-12-31").text, "Último registro hace 1 día")
        XCTAssertTrue(PhotoLog.subtitle(e[1], today: "2026-12-31").due)
        let w = [BodyweightLog(id: "a", weight: 82, date: "2026-11-28"), BodyweightLog(id: "b", weight: 80.5, date: "2026-12-29")]
        let rows = PhotoLog.compare(e[1], e[0], weights: w, units: Units("kg"))
        XCTAssertEqual(rows.map(\.change), ["+0,5 cm", "—", "-1,8 cm", "-1,5 kg"])
        XCTAssertEqual(rows.map(\.good), [true, nil, true, nil])
        XCTAssertEqual(PhotoLog.days("2026-11-30", "2026-12-30"), 30)
    }

    func testTrainingGoals() {
        let w = web["profile"]
        XCTAssertEqual(TrainingGoals.options.map(\.id), w["GOAL_OPTIONS"].array!.map { $0["key"].string! })
        XCTAssertEqual(TrainingGoals.options.map(\.label), w["GOAL_OPTIONS"].array!.map { $0["label"].string! })
        XCTAssertEqual(TrainingGoals.maxSets, w["GOAL_MAX_SETS"].int)
        XCTAssertEqual(TrainingGoals.suggested, w["DEFAULT_GOALS_BY_OBJ"].object!.mapValues { $0.object!.compactMapValues(\.number) })
        for g in TrainingGoals.groups { XCTAssertEqual(g.label, w["MUSCLE_LABELS"][g.id].string) }
    }

    func testRanges() {
        let now = Dates.day("2026-12-30")!
        let p = [0, 10, 40, 400].reversed().map { TrendPoint(date: Dates.addDays(now, -$0), value: Double($0)) }
        XCTAssertEqual(ProgressStats.recent(p, days: 30, now: now).count, 2)
        XCTAssertEqual(ProgressStats.recent(p, days: 0, now: now).count, 4)
        XCTAssertEqual(ProgressStats.keyIndexes(p), [0, 3])
        XCTAssertEqual(BodySummary.dayNumber("1970-01-01"), 0); XCTAssertEqual(BodySummary.dayNumber("2026-12-30"), 20817)
    }
}
