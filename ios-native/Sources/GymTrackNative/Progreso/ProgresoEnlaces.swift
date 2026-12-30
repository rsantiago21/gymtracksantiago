// Lo que Progreso muestra de otras partes de la app. Cada cosa está en un solo
// lugar para poder conectarla sin tocar el resto.
import GymTrackCore
import SwiftUI

enum ProgresoEnlaces {
    // TODO (lead): cambiar por ComidaPanel().
    @MainActor @ViewBuilder static func comida() -> some View {
        Card {
            SectionTitle("Comida")
            Button("Abrir Comida") { Router.shared.sheet = .comida }.buttonStyle(.primary)
        }
    }
    // TODO (lead): cambiar por ApneaProgressView().
    @MainActor @ViewBuilder static func apnea() -> some View {
        Card {
            SectionTitle("Apnea")
            Button("Abrir Apnea") { Router.shared.full = .apnea }.buttonStyle(.primary)
        }
    }
    // TODO (lead): { Router.shared.sheet = .semana }. Con nil no sale el botón.
    static let semana: (@MainActor () -> Void)? = nil
    // TODO (lead): cambiar por FoodStageData().widgets(): proteína y kcal de
    // hoy (tl), lo que queda de kcal (tr) y
    // "Proteína" de 7 días en barras (br), como widgetsFor('progress') en
    // js/core/stage-widgets.js. Van con los datos de la parte de Comida.
    @MainActor static func comidaWidgets() -> [StageSlot: StageWidget] {
        [.bl: .button("plus", "Añadir comida", primary: true) { Router.shared.sheet = .comida }]
    }
}
