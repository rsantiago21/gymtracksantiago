import GymTrackCore
import SwiftUI

enum ProgresoStage: SectionStage {
    static func widgets() -> [StageSlot: StageWidget] { [:] }
    static func lens() -> StageLens { StageLens() }
}
struct ProgresoPanel: View { var body: some View { EmptyNote("En construcción") } }
