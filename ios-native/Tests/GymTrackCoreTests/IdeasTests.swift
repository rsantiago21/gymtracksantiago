// Contador de series, calentamiento, mismos músculos, corregir un entreno y
// copia de seguridad. Los números son los mismos que da la web.
import XCTest
@testable import GymTrackCore

final class IdeasTests: XCTestCase {
    let kg = Units("kg"), lb = Units("lb")
    let bench = Exercise(id: 1, name: "Press de Banca con Barra"), plank = Exercise(id: 3, name: "Plancha", type: "time")

    func testHold() {
        let t = Date(timeIntervalSince1970: 1000), h = HoldTimer(seconds: 30, now: t)
        XCTAssertEqual(h.at(t).phase, .lead); XCTAssertEqual(h.at(t).left, 3)
        XCTAssertEqual(h.at(t.addingTimeInterval(2.5)).left, 1)
        XCTAssertEqual(h.at(t.addingTimeInterval(3)).phase, .hold); XCTAssertEqual(h.at(t.addingTimeInterval(3)).left, 30)
        XCTAssertEqual(h.at(t.addingTimeInterval(33)).phase, .done)
        XCTAssertEqual(h.held(t.addingTimeInterval(1)), 0); XCTAssertEqual(h.held(t.addingTimeInterval(15.9)), 12); XCTAssertEqual(h.held(t.addingTimeInterval(99)), 30)
        XCTAssertEqual(h.endTones.count, 3); XCTAssertEqual(h.endTonesAt, t.addingTimeInterval(30))
        XCTAssertEqual(HoldTimer.startTones.count, 4)
        XCTAssertEqual(HoldTimer(seconds: 2, now: t).endTones.count, 1); XCTAssertEqual(HoldTimer(seconds: 1, now: t).endTones, [])
        XCTAssertEqual(HoldTimer(seconds: nil).seconds, 30); XCTAssertEqual(HoldTimer(seconds: 0).seconds, 30)
    }

    func testWarmupSteps() {
        func w(_ v: Double, _ bar: Bool = true, lb: Bool = false) -> [[Double]] { Warmup.steps(v, lb: lb, bar: bar).map { [$0.w, Double($0.reps)] } }
        XCTAssertEqual(w(95), [[20, 10], [47.5, 5], [65, 3], [80, 1]])
        XCTAssertEqual(w(60), [[20, 10], [30, 5], [40, 3]])
        XCTAssertEqual(w(50), [[20, 10], [25, 5], [35, 3]])
        XCTAssertEqual(w(40), [[20, 10], [27.5, 4]])
        XCTAssertEqual(w(25), []); XCTAssertEqual(w(0), [])
        XCTAssertEqual(w(209.4, lb: true), [[45, 10], [100, 5], [145, 3], [175, 1]])
        XCTAssertEqual(w(30, false), [[15, 8]]); XCTAssertEqual(w(47.5, false), [[22.5, 8], [35, 4]]); XCTAssertEqual(w(12, false), [])
        for v in stride(from: 20.0, through: 250, by: 2.5) { for bar in [true, false] {
            let s = Warmup.steps(v, bar: bar)
            XCTAssertTrue(s.allSatisfy { $0.w < v }); XCTAssertEqual(s.map(\.w), Array(Set(s.map(\.w))).sorted())
        } }
        XCTAssertTrue(Warmup.usesBar("Sentadilla con Barra")); XCTAssertTrue(Warmup.usesBar("Peso Muerto Rumano"))
        XCTAssertFalse(Warmup.usesBar("Press de Banca con Mancuernas")); XCTAssertFalse(Warmup.usesBar("Extensiones en Polea Alta con Barra Recta"))
        XCTAssertFalse(Warmup.usesBar("Sentadilla Búlgara")); XCTAssertFalse(Warmup.usesBar("Curl con barra Z")); XCTAssertFalse(Warmup.usesBar("Sentadilla", equipment: "Máquina"))
        XCTAssertTrue(Warmup.usesBar("Remo", equipment: "Barra"))
    }

    func testWarmupInDraft() {
        var d = WorkoutDraft(name: "x")
        d.blocks = [DraftBlock(exercise: bench, sets: [DraftSet(w: 60, target: .init(reps: 8)), DraftSet(w: 60, target: .init(reps: 8))])]
        let id = d.blocks[0].id
        let s = d.warmup(for: id, prev: { _ in nil }, equipment: "", units: kg)
        d.addWarmup(s, to: id, units: kg)
        XCTAssertEqual(d.blocks[0].sets.map(\.w), [20, 30, 40, 60, 60]); XCTAssertEqual(d.blocks[0].labels, ["C", "C", "C", "1", "2"])
        XCTAssertEqual(d.current?.set, 0)
        XCTAssertEqual(d.warmup(for: id, prev: { _ in nil }, equipment: "", units: kg), [])           // ya tiene
        // La meta de la rutina sigue mandando en la sugerencia de subir.
        let old = [Workout(id: "1", name: "", date: Date(timeIntervalSince1970: 0), ex: [WorkoutBlock(exerciseId: 1, name: bench.name, sets: [SetRecord(w: 60, reps: 6)])])]
        XCTAssertNil(BlockHints.make(d.blocks[0], workouts: old, units: kg).bump)
        d.toggle(d.blocks[0].sets[0].id, prev: nil)
        d.removeWarmup(from: id)
        XCTAssertEqual(d.blocks[0].sets.map(\.w), [20, 60, 60])
        // El peso puede venir de la vez anterior.
        d.blocks = [DraftBlock(exercise: bench, sets: [DraftSet()])]
        XCTAssertEqual(d.warmup(for: d.blocks[0].id, prev: { _ in SetRecord(w: 95, reps: 5) }, equipment: "", units: kg).count, 4)
        d.blocks = [DraftBlock(exercise: plank)]
        XCTAssertEqual(d.warmup(for: d.blocks[0].id, prev: { _ in nil }, equipment: "", units: kg), [])
    }

    func testSimilar() {
        let press = Exercise(id: 2, name: "Prensa"), hack = Exercise(id: 4, name: "Hack"), curl = Exercise(id: 5, name: "Curl")
        let parts: [Int: [String: Double]] = [1: ["quads": 0.6, "glutes": 0.25, "lower_back": 0.15], 2: ["quads": 0.7, "glutes": 0.3], 4: ["quads": 0.75, "glutes": 0.25],
                                              5: ["biceps": 1], 3: ["quads": 0.6, "glutes": 0.4]]
        let all = [bench, press, plank, hack, curl]
        let r = Swap.similar(to: bench, in: all, uses: [4: 3]) { parts[$0.id] }
        XCTAssertEqual(r.map(\.id), [4, 2]); XCTAssertEqual(r[0].percent, 85)      // empatan: primero el que más se hizo; Plancha se anota distinto
        XCTAssertEqual(Swap.similar(to: bench, in: all, skip: [4]) { parts[$0.id] }.map(\.id), [2])
        XCTAssertTrue(Warmup.alreadyWarm(parts[2]!, done: [parts[1]!])); XCTAssertFalse(Warmup.alreadyWarm(parts[2]!, done: [parts[5]!, nil]))
    }

    func testReplaceAndSplit() {
        let other = Exercise(id: 9, name: "Prensa"), last = [SetRecord(w: 80, reps: 10, kind: .warmup), SetRecord(w: 150, reps: 10)]
        func draft() -> WorkoutDraft {
            var d = WorkoutDraft(name: "x")
            d.blocks = [DraftBlock(exercise: bench, sets: [DraftSet(w: 40, reps: 5, kind: .warmup), DraftSet(w: 100, target: .init(w: 100, reps: 5)), DraftSet(w: 100, reps: 4), DraftSet(target: .init(w: 90))], planInfo: "Ciclo 1"),
                        DraftBlock(exercise: plank)]
            return d
        }
        var d = draft()
        d.replace(d.blocks[0].id, with: other, last: last)
        XCTAssertEqual(d.blocks[0].exercise.id, 9); XCTAssertNil(d.blocks[0].planInfo)
        XCTAssertEqual(d.blocks[0].sets.map(\.w), [150, 150, 150]); XCTAssertEqual(d.blocks[0].sets[0].target, DraftTarget(reps: 5)); XCTAssertEqual(d.blocks[0].sets[1].reps, 4)
        XCTAssertNil(d.blocks[0].sets[2].target)

        d = draft()
        d.toggle(d.blocks[0].sets[0].id, prev: nil); d.toggle(d.blocks[0].sets[1].id, prev: nil)
        d.split(d.blocks[0].id, with: other, last: last)
        XCTAssertEqual(d.blocks.map(\.exercise.id), [1, 9, 3])
        XCTAssertEqual(d.blocks[0].sets.map(\.done), [true, true]); XCTAssertEqual(d.blocks[1].sets.map(\.w), [150, 150])
        XCTAssertEqual(d.current, .init(block: 1, set: 0))
        // Todo hecho y otro más: abre una serie.
        d = draft(); d.blocks[0].sets = [DraftSet(w: 100, reps: 5, done: true)]
        d.split(d.blocks[0].id, with: plank, last: nil)
        XCTAssertEqual(d.blocks[1].sets.count, 1)
    }

    func testFix() {
        let w = Workout(id: "7", name: "x", date: Date(), ex: [
            WorkoutBlock(exerciseId: 1, name: "A", sets: [SetRecord(w: 94.98, reps: 5, note: "rodilla"), SetRecord(w: 95, reps: 5), SetRecord(w: 95, reps: 4)]),
            WorkoutBlock(exerciseId: 3, name: "B", type: "time", sets: [SetRecord(durationSec: 40)]),
        ])
        let ids = [[10, 11, 12], [13]]
        var f = WorkoutFix(w)
        XCTAssertFalse(f.changed); XCTAssertEqual(f.plan(ids: ids), .init())
        f.update(f.blocks[0].rows[2].id) { $0.reps = 6 }
        f.remove(f.blocks[0].rows[0].id)
        f.add(to: 0); f.update(f.blocks[0].rows[2].id) { $0.w = 97.5; $0.kind = .failure }
        XCTAssertTrue(f.changed)
        XCTAssertEqual(f.result[0].sets.map(\.reps), [5, 6, 6]); XCTAssertEqual(f.result[0].sets[0].note, "rodilla"); XCTAssertEqual(f.blocks[0].labels, ["1", "2", "F"])
        let p = f.plan(ids: ids)
        XCTAssertEqual(p.changes.map(\.id), [11, 12]); XCTAssertEqual(p.changes.map(\.number), [1, 2]); XCTAssertEqual(p.deletes, [10])
        XCTAssertEqual(p.adds, [.init(exerciseId: 1, set: SetRecord(w: 97.5, reps: 6, kind: .failure), number: 3)])
        // Vaciar un ejercicio lo quita del entreno.
        f.remove(f.blocks[1].rows[0].id)
        XCTAssertEqual(f.result.count, 1); XCTAssertEqual(f.plan(ids: ids).deletes, [10, 13])
        // Anotado en segundos aunque el ejercicio sea de reps.
        XCTAssertEqual(WorkoutFix(Workout(id: "1", name: "", date: Date(), ex: [WorkoutBlock(exerciseId: 1, name: "A", type: "reps", sets: [SetRecord(durationSec: 30)])])).blocks[0].type, "time")
    }

    func testZip() throws {
        XCTAssertEqual(Zip.crc32(Array("123456789".utf8)), 0xCBF43926)
        let files = [(name: "datos.json", data: Data("{}".utf8)), (name: "fotos/ñ.jpg", data: Data((0..<70000).map { UInt8(truncatingIfNeeded: $0 * 7) }))]
        let z = Zip.pack(files), r = try Zip.Reader(z)
        XCTAssertEqual(r.names, files.map(\.name))
        for f in files { XCTAssertEqual(try r.data(f.name), f.data) }
        var broken = z; broken[500] ^= 0xFF
        XCTAssertThrowsError(try Zip.Reader(broken).data("fotos/ñ.jpg")); XCTAssertThrowsError(try Zip.Reader(Data("hola".utf8)))
    }

    // La copia que arma la web se abre acá, y al revés vuelve igual.
    func testBackup() throws {
        let data = try Data(contentsOf: Bundle.module.url(forResource: "Datos/copia-web", withExtension: "zip")!)
        let c = try Backup.Contents(data)
        XCTAssertEqual(c.photos, ["2026-12-01-frente.jpg", "2026-12-01-lado.jpg"]); XCTAssertEqual(try c.photo(c.photos[0]).prefix(2), Data([0xFF, 0xD8]))
        XCTAssertEqual(c.food.entries.map(\.what.name), ["Huevo"]); XCTAssertEqual(c.food.saved.map(\.name), ["Batido"]); XCTAssertEqual(c.food.scans.first?.bodyFat, 18)
        XCTAssertEqual(c.food.goals.protein, 150)

        var log = Food.Log()
        log.entries = [Food.Entry(id: "f1", date: "2026-12-30", meal: nil, createdAt: nil, what: .init(name: "Mío"))]
        log.goals = .init(protein: 120)
        let m = Backup.merge(c.food, into: &log)
        XCTAssertEqual(m, .init(foods: 0, others: 2)); XCTAssertEqual(log.entries.map(\.what.name), ["Mío"]); XCTAssertEqual(log.goals.protein, 120)
        XCTAssertEqual(Backup.merge(c.food, into: &log), .init())
        XCTAssertEqual(Backup.restoredText(photos: 0, failed: 0, .init()), "Ya tenías todo lo de esta copia.")

        let again = try Backup.Contents(Backup.make(food: c.food, photos: c.photos.map { ($0, try c.photo($0)) }))
        XCTAssertEqual(again.food, c.food); XCTAssertEqual(again.photos, c.photos)
        XCTAssertThrowsError(try Backup.Contents(Zip.pack([(name: "otra.txt", data: Data())])))
    }
}
