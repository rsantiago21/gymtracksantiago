import GymTrackCore
import SwiftUI

enum RutinasStage: SectionStage {
    static func widgets() -> [StageSlot: StageWidget] { [:] }
    static func lens() -> StageLens { StageLens() }
}
struct RutinasPanel: View { var body: some View { EmptyNote("En construcción") } }
