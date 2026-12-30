// Lo que Rutinas e Historial le piden al entreno. Las dos abren la pantalla
// de "listo para empezar": ninguna arranca el entreno sola.
import GymTrackCore

@MainActor
enum WorkoutLinks {
    static func preview(_ r: Routine) { WorkoutSession.shared.preview(r) }
    static func repeatWorkout(_ w: Workout) { WorkoutSession.shared.repeatWorkout(w) }
}
