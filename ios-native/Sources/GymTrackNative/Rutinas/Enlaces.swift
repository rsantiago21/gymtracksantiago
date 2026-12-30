// Lo que Rutinas e Historial le piden al entreno.
import GymTrackCore

@MainActor
enum WorkoutLinks {
    // TODO(líder): al traer nativa-entreno, agregar WorkoutSession.shared.preview(r)
    static func preview(_ r: Routine) {
        Router.shared.go(.entrenar, panel: false)
    }
    // TODO(líder): al traer nativa-entreno, agregar WorkoutSession.shared.repeatWorkout(w) al final
    static func repeatWorkout(_ w: Workout) {
        Router.shared.sheet = nil
        Router.shared.go(.entrenar, panel: false)
    }
}
