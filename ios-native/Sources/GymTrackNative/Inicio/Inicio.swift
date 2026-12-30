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

    // usar Food cuando esté: cambiar esto por FoodStageData().spot() (Comida/FoodStore.swift) y borrar TodayFood.
    private static func food() -> StageWidget {
        let f = TodayFood.now
        return .custom("Comida hoy: \(Num.grouped(f.protein)) gramos de proteína y \(Num.grouped(f.kcal)) kcal. Tocá para ver el día y anotar",
                       action: { Router.shared.sheet = .comida }) { TodayFoodSpot(food: f) }
    }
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

// ---------- Comida de hoy (provisional: usar Food cuando esté) ----------
private struct TodayFood {
    var protein = 0.0, kcal = 0.0, proteinGoal: Double?, kcalGoal: Double?
    @MainActor private static var last: (at: Date, value: TodayFood)?
    // Lee el archivo de Comida (misma forma que en la web). Se relee cada pocos segundos.
    @MainActor static var now: TodayFood {
        if let l = last, Date().timeIntervalSince(l.at) < 5 { return l.value }
        var f = TodayFood()
        if let log = Disk.read(JSON.self, "comida-\(Store.shared.userId ?? "local").json") {
            let day = Dates.iso()
            for e in log["entries"].array ?? [] where e["date"].string == day {
                f.protein += e["protein_g"].number ?? 0; f.kcal += e["kcal"].number ?? 0
            }
            f.proteinGoal = log["goals"]["protein_g"].number; f.kcalGoal = log["goals"]["kcal"].number
        }
        last = (Date(), f)
        return f
    }
}
private struct TodayFoodSpot: View {
    @Environment(\.pal) private var pal
    let food: TodayFood
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Comida hoy").font(.system(size: 14, weight: .semibold)).foregroundStyle(pal.muted).lineLimit(1).minimumScaleFactor(0.7)
            NumberUnit(number: Num.grouped(food.protein), unit: "g", size: 30)
            bar(food.protein, food.proteinGoal)
            Text(kcal).font(.system(size: 13)).foregroundStyle(pal.muted).lineLimit(2)
            bar(food.kcal, food.kcalGoal)
        }
    }
    private var kcal: String {
        let k = Num.grouped(food.kcal)
        guard let g = food.kcalGoal else { return k + " kcal" }
        return "\(k) de \(Num.grouped(g)) kcal"
    }
    @ViewBuilder private func bar(_ v: Double, _ goal: Double?) -> some View {
        if let goal, goal > 0 { Bar(value: v / goal, height: 4).frame(width: 72) }
    }
}

// ---------- Panel ----------
struct InicioPanel: View {
    // Fotos de prueba: inicio-tarjetas-panel, inicio-analisis-panel, inicio-elegir.
    @State private var picking = Demo.screen == "inicio-elegir"
    var body: some View {
        VStack(spacing: 14) {
            if !Demo.screen.contains("tarjetas"), !Demo.screen.contains("analisis") { InicioBodyCard() }
            if !Demo.screen.contains("analisis") {
                InicioTodayCard()
                InicioWeekCard()
                InicioQuickCard()
            }
            InicioAnalysisCard()
            InicioRangeCard()
            InicioRecentCard()
        }
        .sheet(isPresented: $picking) { MusclePickerSheet(zone: nil) { _ in } }
        .task { await WeekRecapSheet.showOnSunday() }
    }
}
