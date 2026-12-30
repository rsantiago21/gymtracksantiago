// Inicio: la silueta con las series, la fuerza o la recuperación, lo de hoy a
// los lados y los resúmenes en el panel (dashboard.js, hero.js, stage-widgets.js).
import GymTrackCore
import SwiftUI

enum InicioStage: SectionStage {
    static func widgets() -> [StageSlot: StageWidget] {
        let d = BodyData.shared, streak = d.streak
        return [
            .tl: .ring("Meta semanal", d.sessionsThisWeek, of: Store.shared.settings.weeklySessionGoal),
            .tr: .stat("Racha", "\(streak)", streak == 1 ? "semana" : "semanas"),
            .bl: food(),
            .br: goals(d.goals),
        ]
    }
    static func lens() -> StageLens {
        let d = BodyData.shared, s = InicioState.shared
        var lens = StageLens()
        switch s.mode {
        case .sets: lens.text = "Series · últimos 7 días"; lens.paint = .heat(d.weekHeat)
        case .strength: lens.text = "Fuerza · últimos \(StrengthScore.days) días"; lens.paint = .heat(d.strengthHeat)
        case .recovery: lens.text = "Recuperación · hoy"; lens.paint = .recovery(d.recovery.mapValues(\.pct))
        }
        lens.selected = Set(s.selected.map(Zones.cardZones) ?? [])
        lens.onTap = { InicioState.shared.tap($0) }
        return lens
    }

    // Metas de peso y grasa, con una flecha y lo que falta.
    static func goals(_ g: BodyGoals) -> StageWidget {
        var parts: [String] = []
        if g.weight.goal != nil { parts.append("peso: \(g.weight.goalText), \(g.weight.say)") }
        if g.fat.goal != nil { parts.append("grasa: \(g.fat.goalText), \(g.fat.say)") }
        var say = "Metas: todavía no pusiste. Tocá para poner tu peso y porcentaje de grasa"
        if !parts.isEmpty { say = "Metas. " + parts.joined(separator: ". ") + ". Tocá para cambiarlas" }
        return .custom(say, action: { Router.shared.sheet = .metas }) { InicioGoalsSpot(goals: g, trailing: true) }
    }

    private static func food() -> StageWidget { FoodStageData().spot() }
}

// Número grande con su unidad chica.
private struct NumberUnit: View {
    @Environment(\.pal) private var pal
    let number: String, unit: String, size: CGFloat
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(verbatim: number).font(.system(size: size, weight: .heavy)).monospacedDigit()
            Text(verbatim: unit).font(.system(size: size * 0.55, weight: .bold)).foregroundStyle(pal.muted)
        }
        .lineLimit(1).minimumScaleFactor(0.6)
    }
}

// "Metas" al lado de la silueta. También lo usa Progreso (InicioStage.goals).
struct InicioGoalsSpot: View {
    @Environment(\.pal) private var pal
    let goals: BodyGoals
    var trailing = true
    var body: some View {
        VStack(alignment: trailing ? .trailing : .leading, spacing: 3) {
            Text("Metas").font(.system(size: 14, weight: .semibold)).foregroundStyle(pal.muted)
            if goals.isEmpty {
                Text("Poner metas").font(.system(size: 18, weight: .heavy)).foregroundStyle(pal.accent).lineLimit(2)
                Text("peso y grasa").font(.system(size: 13)).foregroundStyle(pal.muted)
            } else {
                line(goals.weight, missing: "+ peso")
                line(goals.fat, missing: "+ grasa")
            }
        }
    }
    @ViewBuilder private func line(_ g: BodyGoals.Goal, missing: String) -> some View {
        if let goal = g.goal {
            VStack(alignment: trailing ? .trailing : .leading, spacing: 0) {
                NumberUnit(number: BodyGoals.number(goal), unit: g.unit, size: 23)
                HStack(spacing: 3) {
                    if g.done { Text("¡cumplida!").foregroundStyle(pal.green) }
                    else if let left = g.leftText {
                        Image(systemName: g.down ? "arrow.down" : "arrow.up").font(.system(size: 12, weight: .heavy)).foregroundStyle(pal.accent)
                        Text(left).monospacedDigit()
                    } else { Text(g.text).foregroundStyle(pal.muted) }
                }
                .font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
        } else {
            Text(missing).font(.system(size: 13, weight: .semibold)).foregroundStyle(pal.accent)
        }
    }
}

// ---------- Panel ----------
struct InicioPanel: View {
    var body: some View {
        VStack(spacing: 14) {
            InicioBodyCard()
            InicioTodayCard()
            InicioWeekCard()
            InicioQuickCard()
            InicioAnalysisCard()
            InicioRangeCard()
            InicioRecentCard()
        }
        .task { await WeekRecapSheet.showOnSunday() }
    }
}
