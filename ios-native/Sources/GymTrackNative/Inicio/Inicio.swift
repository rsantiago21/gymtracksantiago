import GymTrackCore
import SwiftUI

enum InicioStage: SectionStage {
    static func widgets() -> [StageSlot: StageWidget] { [:] }
    static func lens() -> StageLens { StageLens() }
}
struct InicioPanel: View { var body: some View { EmptyNote("En construcción") } }
