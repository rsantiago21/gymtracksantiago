// Lo que Progreso muestra de otras partes de la app.
import GymTrackCore
import SwiftUI

enum ProgresoEnlaces {
    @MainActor static func comida() -> some View { ComidaPanel() }
    @MainActor static func apnea() -> some View { ApneaProgressView() }
    static let semana: (@MainActor () -> Void)? = { Router.shared.sheet = .semana }
    @MainActor static func comidaWidgets() -> [StageSlot: StageWidget] { FoodStageData().widgets() }
}
