// Los entrenos de gimnasio van a Salud al terminarlos, como las rutas. Si se
// elimina el entreno en la app, también se quita de Salud.
import Foundation
import GymTrackCore
import HealthKit

@MainActor
final class GymHealth: ObservableObject {
    static let shared = GymHealth()
    // El interruptor de Ajustes. Solo de este teléfono.
    @Published var enabled = Local.bool("saludEntrenos", true) { didSet { if enabled != oldValue { Local.d.set(enabled, forKey: "saludEntrenos"); note = nil } } }
    @Published private(set) var note: String?

    // La hora de fin es la llave del entreno: la misma antes y después de subirlo.
    private static func syncId(_ end: Date) -> String { "gymtrack.entreno.\(Int((end.timeIntervalSince1970 * 1000).rounded()))" }

    // seconds: sin las pausas, igual que la duración que se guarda.
    func save(name: String, blocks: [WorkoutBlock], end: Date, seconds: Double) {
        guard enabled, HealthKitAccess.available, seconds >= 60 else { return }
        Task {
            do {
                try? await Task.sleep(nanoseconds: 1_200_000_000)              // que se vea primero el resumen
                try await HealthKitAccess.request(write: [.workoutType()])
                guard HealthKitAccess.canWrite(.workoutType()) else { note = HealthKitAccess.deniedText; return }
                let c = HKWorkoutConfiguration()
                c.activityType = blocks.allSatisfy { $0.type == "cardio" } ? .mixedCardio : .traditionalStrengthTraining
                c.locationType = .indoor
                let b = HKWorkoutBuilder(healthStore: HealthKitAccess.store, configuration: c, device: .local())
                try await b.beginCollection(at: end.addingTimeInterval(-seconds))
                var meta = HealthKitAccess.metadata(syncId: Self.syncId(end))
                meta[HKMetadataKeyWasUserEntered] = false
                meta[HKMetadataKeyIndoorWorkout] = true
                meta[HKMetadataKeyWorkoutBrandName] = name
                try await b.addMetadata(meta)
                try await b.endCollection(at: end)
                _ = try await b.finishWorkout()
                note = nil
            } catch { note = "El último entreno se guardó, pero no se pudo anotar en Salud." }
        }
    }
    func delete(_ w: Workout) {
        guard HealthKitAccess.available, HealthKitAccess.canWrite(.workoutType()) else { return }
        Task { try? await HealthKitAccess.delete(.workoutType(), syncIds: [Self.syncId(w.date)]) }
    }
}
