// El cuadro del entreno, encima de la barra de secciones.
//  - En Entrenar: el ejercicio actual con todas sus series.
//  - En las demás secciones: una barrita que vuelve al entreno.
//  - Arriba, el descanso que corre.
import GymTrackCore
import SwiftUI
import UIKit

struct WorkoutDock: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var session = WorkoutSession.shared
    @ObservedObject private var router = Router.shared
    @ObservedObject private var keyboard = KeyboardWatch.shared

    var body: some View {
        VStack(spacing: 0) {
            HoldStrip()
            RestStrip()
            if let d = session.draft {
                if router.section == .entrenar { DockMain(draft: d) } else { DockAway(draft: d) }
            }
        }
        .background(pal.panel.opacity(0.97))
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(pal.line, lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 14, y: 4)
        .offset(y: lift)
    }
    // Escribiendo en el cuadro: subirlo encima del teclado.
    private var lift: CGFloat {
        guard keyboard.height > 0, router.section == .entrenar, !router.panelUp, router.sheet == nil, session.sheet == nil else { return 0 }
        let safe = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow?.safeAreaInsets.bottom }.first ?? 0
        return -max(0, keyboard.height - 62 - max(safe, 10))
    }
}

// ---------- Descanso ----------
struct RestStrip: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var rest = RestTimer.shared
    var body: some View {
        if let s = rest.state {
            TimelineView(.periodic(from: .now, by: s.pausedLeft == nil ? 0.25 : 60)) { t in
                row(s, left: rest.left(t.date))
            }
        }
    }
    private func row(_ s: RestTimer.State, left: Double) -> some View {
        let over = s.pausedLeft == nil && left <= 0, soon = !over && s.pausedLeft == nil && left <= 5
        return VStack(spacing: 0) {
            GeometryReader { g in
                Rectangle().fill(pal.accent).frame(width: g.size.width * max(0, min(1, left / max(1, s.total))))
            }
            .frame(height: 4).background(pal.line)
            HStack(spacing: 8) {
                if !over {
                    chip("−15", "Quitar 15 segundos") { rest.add(-15) }
                }
                Button { WorkoutSession.shared.open(.rest) } label: {
                    VStack(spacing: 0) {
                        Text(over ? "Siguiente serie" : s.pausedLeft != nil ? "Descanso en pausa" : "Descanso").font(.caption2.weight(.semibold))
                            .foregroundStyle(over ? pal.onAccent : pal.muted)
                        Text(over ? "¡Vamos!" : SetText.clock(left.rounded(.up))).font(.system(size: 28, weight: .heavy)).monospacedDigit()
                            .foregroundStyle(over ? pal.onAccent : soon ? pal.orange : pal.text)
                    }
                    .frame(maxWidth: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(over)
                .accessibilityHint("Cambiar el tiempo de descanso")
                if !over {
                    chip("+15", "Sumar 15 segundos") { rest.add(15) }
                    chip("Saltar", "Saltar el descanso") { rest.stop() }
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
        }
        .background(over ? pal.accent : pal.panel2)
    }
    private func chip(_ t: String, _ say: String, _ run: @escaping () -> Void) -> some View {
        Button { Haptics.tap(); run() } label: {
            Text(t).font(.subheadline.bold().monospacedDigit()).padding(.horizontal, 12).frame(minWidth: 52, minHeight: 44)
                .background(pal.panel, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(pal.line, lineWidth: 1))
        }
        .buttonStyle(.plain).accessibilityLabel(say)
    }
}

// ---------- Serie por tiempo ----------
struct HoldStrip: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var hold = HoldRunner.shared
    var body: some View {
        if let s = hold.state {
            TimelineView(.periodic(from: s.timer.startAt, by: 0.25)) { t in row(s.timer.at(t.date)) }
        }
    }
    private func row(_ n: (phase: HoldTimer.Phase, left: Int, part: Double)) -> some View {
        let lead = n.phase == .lead
        return VStack(spacing: 0) {
            GeometryReader { g in Rectangle().fill(pal.accent).frame(width: g.size.width * n.part) }.frame(height: 4).background(pal.line)
            HStack(spacing: 8) {
                Color.clear.frame(width: 72, height: 1)
                VStack(spacing: 0) {
                    Text(lead ? "Preparate" : "Dale").font(.caption2.weight(.semibold)).foregroundStyle(pal.muted)
                    Text(lead ? "\(n.left)" : SetText.clock(Double(n.left))).font(.system(size: 28, weight: .heavy)).monospacedDigit()
                        .foregroundStyle(lead || n.left <= 3 ? pal.orange : pal.text)
                }
                .frame(maxWidth: .infinity).accessibilityElement(children: .combine)
                Button { HoldRunner.shared.stop() } label: {
                    Text("Parar").font(.subheadline.bold()).frame(width: 72, height: 44)
                        .background(pal.panel, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(pal.line, lineWidth: 1))
                }
                .buttonStyle(.plain).accessibilityHint("Anota los segundos que llevás")
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
        }
        .background(pal.panel2)
    }
}

// Reloj del entreno. Corre solo, sin contar las pausas.
struct WorkoutClock: View {
    @Environment(\.pal) private var pal
    let draft: WorkoutDraft
    var size: CGFloat = 20
    var body: some View {
        TimelineView(.periodic(from: draft.clockStart, by: draft.isPaused ? 60 : 1)) { t in
            HStack(spacing: 5) {
                if draft.isPaused { Image(systemName: "pause.fill").font(.system(size: size * 0.6)) }
                Text(SetText.clock(draft.elapsed(t.date))).font(.system(size: size, weight: .heavy)).monospacedDigit()
            }
            .foregroundStyle(draft.isPaused ? pal.orange : pal.text)
        }
        .accessibilityLabel(draft.isPaused ? "Tiempo de entreno, en pausa" : "Tiempo de entreno")
    }
}

// ---------- Fuera de Entrenar ----------
private struct DockAway: View {
    @Environment(\.pal) private var pal
    let draft: WorkoutDraft
    var body: some View {
        Button { Haptics.tap(); Router.shared.go(.entrenar, panel: false) } label: {
            HStack(spacing: 10) {
                Circle().fill(draft.isPaused ? pal.orange : pal.accent).frame(width: 9, height: 9)
                VStack(alignment: .leading, spacing: 1) {
                    Text(draft.isPaused ? "Entreno en pausa" : "Entreno en curso").font(.subheadline.bold())
                    Text(detail).font(.caption).foregroundStyle(pal.muted).lineLimit(1)
                }
                Spacer(minLength: 6)
                WorkoutClock(draft: draft, size: 17)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(pal.accent)
            }
            .padding(.horizontal, 14).frame(minHeight: 56).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
    private var detail: String {
        guard let c = draft.current else { return draft.blocks.isEmpty ? "Todavía sin ejercicios" : "\(draft.doneSets) de \(draft.totalSets) series · listo para terminar" }
        let b = draft.blocks[c.block]
        return "\(Store.shared.name(b.exercise)) · Serie \(c.set + 1) de \(b.sets.count)"
    }
}

// ---------- En Entrenar ----------
private struct DockMain: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var session = WorkoutSession.shared
    let draft: WorkoutDraft

    // El ejercicio que se ve: el actual o, con todo hecho, el último.
    private var block: DraftBlock? { draft.current.map { draft.blocks[$0.block] } ?? draft.blocks.last }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            head
            if draft.isPaused {
                Button { session.togglePause() } label: { Label("Reanudar entreno", systemImage: "play.fill") }.buttonStyle(.primary)
            }
            if let b = block {
                if draft.current == nil { finished }
                warmup(b)
                DockSets(block: b, draft: draft)
                bottom(b)
            } else {
                Button { session.open(.add) } label: { Label("Agregar ejercicios", systemImage: "plus") }.buttonStyle(.primary)
            }
        }
        .padding(12)
    }

    private var head: some View {
        HStack(spacing: 10) {
            if let b = block, draft.current != nil {
                Button { session.open(.info(b.exercise)) } label: {
                    ExerciseImage(guide: Store.shared.settings.guide(for: b.exercise), animated: false)
                        .frame(width: 46, height: 46).clipShape(RoundedRectangle(cornerRadius: 11))
                }
                .buttonStyle(.plain).accessibilityLabel("Cómo se hace")
                DockTitle(block: b, draft: draft)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(draft.blocks.isEmpty ? "Entreno libre" : "Entreno completo").font(.headline)
                    Text(draft.blocks.isEmpty ? "Agregá tu primer ejercicio" : "\(draft.doneSets) series hechas").font(.caption).foregroundStyle(pal.muted)
                }
            }
            Spacer(minLength: 4)
            icon(draft.isPaused ? "play.fill" : "pause.fill", draft.isPaused ? "Reanudar entreno" : "Pausar entreno", pal.text) { session.togglePause() }
            icon("xmark", "Descartar entreno", pal.danger) { session.askDiscard = true }
        }
    }
    private func icon(_ symbol: String, _ say: String, _ color: Color, _ run: @escaping () -> Void) -> some View {
        Button { Keyboard.close(); run() } label: {
            Image(systemName: symbol).font(.system(size: 16, weight: .bold)).foregroundStyle(color)
                .frame(width: 40, height: 40).background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(say)
    }
    private var finished: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.seal.fill").foregroundStyle(pal.accent)
            Text("Todas las series están marcadas.").font(.subheadline)
            Spacer(minLength: 0)
            Button("Terminar") { session.askFinish() }.buttonStyle(PrimaryButton(wide: false))
        }
    }
    // Un toque pone las series livianas antes de las de trabajo.
    @ViewBuilder private func warmup(_ b: DraftBlock) -> some View {
        let steps = draft.current == nil ? [] : session.coldWarmup(b)
        if !steps.isEmpty {
            Button { withAnimation { session.addWarmup(b) } } label: {
                HStack(spacing: 8) {
                    Text("Calentamiento").fontWeight(.bold)
                    Text(steps.map { Num.text($0.w, max: 2) }.joined(separator: " · ") + " \(Store.shared.units.label)").monospacedDigit().foregroundStyle(pal.muted)
                    Spacer(minLength: 4)
                    Text("Agregar").fontWeight(.bold).foregroundStyle(pal.accent)
                }
                .font(.footnote).lineLimit(1).minimumScaleFactor(0.75)
                .padding(.horizontal, 12).frame(minHeight: 40)
                .background(pal.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(pal.accent.opacity(0.35), lineWidth: 1))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
    private func bottom(_ b: DraftBlock) -> some View {
        HStack(spacing: 8) {
            Button { withAnimation { session.change { $0.addSet(to: b.id) } }; Haptics.tap() } label: { Label("Serie", systemImage: "plus") }
                .buttonStyle(.secondary).accessibilityLabel("Agregar serie")
            Button { Keyboard.close(); Haptics.tap(); withAnimation(.spring(duration: 0.36, bounce: 0.12)) { Router.shared.panelUp = true } } label: {
                Label("Ver entreno", systemImage: "list.bullet")
            }
            .buttonStyle(.secondary)
        }
    }
}

private struct DockTitle: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var session = WorkoutSession.shared
    let block: DraftBlock
    let draft: WorkoutDraft
    var body: some View {
        let store = Store.shared, h = session.hints(block), i = draft.current?.set ?? 0
        let set = block.sets[safe: i] ?? DraftSet()
        let goal = block.type == "cardio" ? "" : set.target?.text(store.units) ?? ""
        return VStack(alignment: .leading, spacing: 1) {
            Text(store.name(block.exercise)).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
            Text("Serie \(i + 1) de \(block.sets.count)" + (set.kind == .normal ? "" : " · \(set.kind.label)")).font(.caption).foregroundStyle(pal.muted)
            if !goal.isEmpty {
                Text("Toca: \(goal)").font(.caption.weight(.semibold)).foregroundStyle(pal.accent).lineLimit(1)
            } else if let b = h.bump, session.draft?.bumpApplied(block.id, b) == false, set.kind != .warmup, set.kind != .drop {
                Button { session.change { $0.apply(b, to: block.id, on: true) }; Haptics.tap() } label: {
                    Label("Probá \(Num.text(b.to, max: 2)) \(store.units.label) · tocá para usar", systemImage: "arrow.up").font(.caption.weight(.semibold))
                        .foregroundStyle(pal.accent).lineLimit(1).minimumScaleFactor(0.8).frame(minHeight: 26).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if let p = h.prev(i) {
                Text("Anterior: \(SetText.short(p, type: block.type, store.units))" + (h.date.map { " · \(Dates.ago($0))" } ?? ""))
                    .font(.caption2).foregroundStyle(pal.muted).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
    }
}

// Las series del ejercicio. Si son muchas, la lista se corre a la actual.
private struct DockSets: View {
    @ObservedObject private var session = WorkoutSession.shared
    let block: DraftBlock
    let draft: WorkoutDraft
    private var currentId: UUID? { draft.current.flatMap { draft.blocks[$0.block].id == block.id ? block.sets[$0.set].id : nil } }

    var body: some View {
        let labels = block.labels, hints = session.hints(block), now = currentId
        let most: CGFloat = UIScreen.main.bounds.height < 740 ? 2.6 : 3.6
        let rows = VStack(spacing: 2) {
            ForEach(Array(block.sets.enumerated()), id: \.element.id) { i, s in
                SetRow(block: block, index: i, label: labels[i], hints: hints, isCurrent: s.id == now).id(s.id)
            }
        }
        if CGFloat(block.sets.count) <= most + 0.4 {
            rows
        } else {
            ScrollViewReader { p in
                ScrollView { rows }
                    .frame(height: most * 50)
                    .onAppear { if let now { p.scrollTo(now, anchor: .center) } }
                    .onChange(of: now) { _, n in if let n { withAnimation { p.scrollTo(n, anchor: .center) } } }
            }
        }
    }
}
