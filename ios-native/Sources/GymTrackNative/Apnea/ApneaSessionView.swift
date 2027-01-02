// La sesión en marcha y su resultado.
import GymTrackCore
import SwiftUI
import UIKit

struct ApneaSessionView: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var runner = ApneaRunner.shared
    let run: ApneaRun
    @State private var asking = false

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }                         // letra muy grande
        }
        .background(pal.bg.ignoresSafeArea())
        .alert(run.table == nil ? "¿Terminar la prueba?" : "¿Terminar la sesión?", isPresented: $asking) {
            Button("Terminar", role: .destructive) { runner.stop() }
            Button("Seguir", role: .cancel) {}
        } message: {
            Text(run.table == nil ? "No se guarda ningún récord." : "Se guarda lo que llevás.")
        }
    }

    private var content: some View {
        VStack(spacing: 14) {
            VStack(spacing: 4) {
                Text(run.title).font(.headline)
                Text(roundText).font(.subheadline.weight(.semibold)).foregroundStyle(pal.muted)
            }
            .padding(.top, 12)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .topTrailing) { VoiceButton(place: .apnea) }
            if run.table != nil { ApneaRoundDots(run: run) }
            Spacer(minLength: 4)
            // El reloj se dibuja con la hora real; pausado queda quieto.
            TimelineView(.animation(minimumInterval: 1.0 / 20, paused: run.isPaused)) { t in
                ApneaRing(run: run, elapsed: max(0, run.elapsed(t.date)))
            }
            .frame(maxWidth: 330)
            .padding(.horizontal, 24)
            Spacer(minLength: 4)
            actions
            tip
        }
        .padding(.horizontal, 16).padding(.bottom, 12)
        .frame(maxWidth: .infinity)
    }

    private var roundText: String {
        run.phase.map { run.roundText($0.kind, round: $0.round) } ?? ""
    }

    private var actions: some View {
        VStack(spacing: 10) {
            main.frame(minHeight: 64)
            HStack(spacing: 10) {
                if run.table != nil {
                    Button { runner.togglePause() } label: {
                        Label(run.isPaused ? "Reanudar" : "Pausa", systemImage: run.isPaused ? "play.fill" : "pause.fill")
                    }
                    .buttonStyle(.secondary)
                }
                Button("Terminar") { asking = true }.buttonStyle(.danger)
            }
        }
    }
    // En la respiración el lugar queda vacío, para que nada se mueva al cambiar de fase.
    @ViewBuilder private var main: some View {
        switch run.phase?.kind {
        case .open:
            VStack(spacing: 10) {
                Button { runner.breathed() } label: { Text("Respiré").font(.title3.weight(.heavy)).frame(minHeight: 64) }.buttonStyle(.primary)
                Button("Contracción") { runner.markContraction() }.buttonStyle(.secondary).opacity(run.contraction == nil ? 1 : 0).disabled(run.contraction != nil)
            }
        case .hold:
            Button { runner.breathed() } label: { Text(run.table == nil ? "Respirar ya" : "Tuve que respirar").font(.headline).frame(minHeight: 64) }
                .buttonStyle(.secondary).disabled(run.isPaused).opacity(run.isPaused ? 0.4 : 1)
        case .prep:
            Button { runner.breathed() } label: { Text(run.table == nil ? "Saltar y aguantar ya" : "Empezar la tabla ya").frame(minHeight: 56) }.buttonStyle(.secondary)
        default: Color.clear.frame(height: 64)
        }
    }

    @ViewBuilder private var tip: some View {
        if runner.noticesOff {
            Button {
                if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
            } label: {
                Text("Los avisos del iPhone están apagados: si iOS cierra la app, no va a sonar. Tocá para activarlos en Ajustes.")
                    .font(.caption).foregroundStyle(pal.orange).multilineTextAlignment(.center).frame(minHeight: 44)
            }
            .buttonStyle(.plain)
        } else {
            Text("Podés bloquear la pantalla: ahí ves el tiempo y los avisos siguen sonando.")
                .font(.caption).foregroundStyle(pal.muted).multilineTextAlignment(.center).frame(minHeight: 44)
        }
    }
}

// Una rayita por ronda: hecha, incompleta (naranja), la de ahora y las que faltan.
private struct ApneaRoundDots: View {
    @Environment(\.pal) private var pal
    let run: ApneaRun
    var body: some View {
        HStack(spacing: 5) {
            ForEach(Array(run.results.enumerated()), id: \.offset) { i, r in
                Capsule().fill(color(i, r)).frame(height: 6)
            }
        }
        .padding(.horizontal, 24).accessibilityHidden(true)
    }
    private func color(_ i: Int, _ r: ApneaResult) -> Color {
        let now = run.phase.map { $0.kind == .prep ? -1 : $0.round } ?? run.rounds.count
        if i < now { return r.full ? pal.accent : pal.orange }
        return i == now ? pal.text.opacity(0.65) : pal.text.opacity(0.15)
    }
}

private struct ApneaRing: View {
    @Environment(\.pal) private var pal
    @ScaledMetric(relativeTo: .largeTitle) private var clock: CGFloat = 74
    let run: ApneaRun
    let elapsed: Double

    var body: some View {
        let hold = run.phase?.isHold ?? false
        let color = run.isPaused ? pal.muted : hold ? pal.accent : pal.blue
        ZStack {
            Circle().stroke(pal.panel2, lineWidth: 16)
            Circle().trim(from: 0, to: fraction)
                .stroke(color, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 4) {
                Text(name).font(.title2.weight(.heavy)).foregroundStyle(color)
                Text(time).font(.system(size: clock, weight: .heavy, design: .rounded).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.5)
                Text(next).font(.footnote).foregroundStyle(pal.muted).multilineTextAlignment(.center)
            }
            .padding(34)
        }
        .aspectRatio(1, contentMode: .fit)
        .padding(8)
        .accessibilityElement(children: .combine)
    }

    private var phase: ApneaPhase { run.phase ?? ApneaPhase(.breathe, 0) }
    // Se vacía mientras baja el tiempo; en el récord da una vuelta por minuto.
    private var fraction: Double {
        if phase.kind == .open { return elapsed.truncatingRemainder(dividingBy: 60) / 60 }
        return 1 - min(1, elapsed / Double(max(1, phase.sec)))
    }
    private var name: String {
        if run.isPaused { return "En pausa" }
        return phase.kind == .prep ? ApneaTexts.breathGuide(elapsed) : phase.isHold ? "Aguanta" : "Respira"
    }
    private var time: String {
        phase.kind == .open ? Apnea.time(elapsed.rounded(.down)) : Apnea.time(max(0, Double(phase.sec) - elapsed).rounded(.up))
    }
    private var next: String {
        switch phase.kind {
        case .prep:
            guard let n = run.nextPhase else { return "" }
            if run.table != nil { return "Luego: la tabla" }
            return n.kind == .open ? "Luego: aguantar al máximo" : "Luego: apnea suave \(Apnea.time(n.sec))"
        case .open: return run.contraction.map { "1.ª contracción: \(Apnea.time($0))" } ?? "Tocá Respiré cuando respirés"
        default:
            guard let n = run.nextPhase else { return "Última apnea" }
            return "Luego: \(n.kind == .hold ? "aguantar" : "respirar") \(Apnea.time(n.sec))"
        }
    }
}

// ---------- Resultado ----------
struct ApneaOutcomeView: View {
    @Environment(\.pal) private var pal
    @ScaledMetric(relativeTo: .largeTitle) private var big: CGFloat = 64
    let outcome: ApneaOutcome
    let done: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                switch outcome {
                case .record(let r, let previous): record(r, previous)
                case .table(let s): table(s)
                case .tooShort: head("Prueba muy corta", "—", ["Menos de 5 segundos no se guarda."])
                }
            }
            .padding(.horizontal, 16).padding(.top, 36).padding(.bottom, 24)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { foot }
        .background(pal.bg.ignoresSafeArea())
    }

    private func head(_ title: String, _ value: String, _ notes: [String]) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.headline).foregroundStyle(pal.muted)
            Text(value).font(.system(size: big, weight: .heavy, design: .rounded).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.5)
            ForEach(notes, id: \.self) { Text($0).font(.subheadline).foregroundStyle(pal.muted).multilineTextAlignment(.center) }
        }
        .frame(maxWidth: .infinity)
    }
    private func record(_ r: ApneaRecord, _ previous: ApneaRecord?) -> some View {
        let isBest = previous.map { r.sec > $0.sec } ?? true
        var notes: [String] = []
        if let c = r.contraction { notes.append("Primera contracción: \(Apnea.time(c))") }
        if !isBest, let previous { notes.append("Mejor de siempre: \(Apnea.time(previous.sec))") }
        notes.append("Descansá unos minutos antes de entrenar.")
        return VStack(spacing: 18) {
            if isBest { Image(systemName: "trophy.fill").font(.system(size: 40)).foregroundStyle(pal.accent) }
            head(isBest ? "¡Nuevo récord!" : "Tu apnea", Apnea.time(r.sec), notes)
        }
    }
    @ViewBuilder private func table(_ s: ApneaSession) -> some View {
        let rounds = s.rounds
        head(s.completed ? "¡Tabla completa!" : s.stopped ? "Sesión terminada" : "Tabla terminada", "\(s.fullRounds)/\(rounds.count)",
             ["rondas completas · apnea más larga \(Apnea.time(s.longest))"])
        Card {
            row("Ronda", "Meta", "Aguantaste").font(.caption).foregroundStyle(pal.muted)
            ForEach(Array(rounds.enumerated()), id: \.offset) { i, r in
                row("\(i + 1)", Apnea.time(r.hold), r.held > 0 ? Apnea.time(r.held) : "—", color: r.held > 0 && !r.full ? pal.orange : nil)
                    .font(.body.monospacedDigit()).frame(minHeight: 30)
            }
        }
    }
    private func row(_ a: String, _ b: String, _ c: String, color: Color? = nil) -> some View {
        HStack {
            Text(a).frame(maxWidth: .infinity, alignment: .leading)
            Text(b).frame(maxWidth: .infinity, alignment: .trailing)
            Text(c).fontWeight(.bold).foregroundStyle(color ?? pal.text).frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
    private var foot: some View {
        HStack(spacing: 10) {
            if case .record(let r, _) = outcome {
                Button { ApneaStore.shared.update { $0.remove([r.id]) }; done() } label: { Text("No guardar").frame(minHeight: 50) }.buttonStyle(.secondary)
            }
            Button("Listo", action: done).buttonStyle(.primary)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(pal.bg.ignoresSafeArea())
    }
}
