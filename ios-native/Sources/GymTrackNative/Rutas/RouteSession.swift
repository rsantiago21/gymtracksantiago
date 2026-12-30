import GymTrackCore
import SwiftUI

// La ruta que se está grabando.
@MainActor
final class RouteSession: ObservableObject {
    static let shared = RouteSession()
    @Published private(set) var isOn = false
    func restore() {}
}
struct RouteBar: View { var body: some View { EmptyView() } }
@MainActor enum RutasEntrada { static func open(_ url: URL) {} }
