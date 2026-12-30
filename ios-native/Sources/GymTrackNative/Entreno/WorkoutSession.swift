import GymTrackCore
import SwiftUI

// El entreno en curso.
@MainActor
final class WorkoutSession: ObservableObject {
    static let shared = WorkoutSession()
    @Published private(set) var isActive = false
    func restore() {}
}
struct WorkoutDock: View { var body: some View { EmptyView() } }
