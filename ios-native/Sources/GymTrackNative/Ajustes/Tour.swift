// Tutorial: señala dónde está cada cosa y lo lee en voz alta (se puede
// apagar). Sale una sola vez en cada teléfono y se repite desde Ajustes.
// Shell lo muestra con .overlay { TourHost() }.
import GymTrackCore
import SwiftUI

@MainActor
final class TourGate: ObservableObject {
    static let shared = TourGate()
    // Mismos nombres que usa la web en el teléfono.
    private static let doneKey = "gymtrack_tourDone", voiceKey = "gymtrack_tourVoice"
    @Published private(set) var showing = false
    @Published var voice = Local.bool(TourGate.voiceKey, true) { didSet { Local.d.set(voice, forKey: Self.voiceKey) } }

    static var shouldShow: Bool {
        if Demo.on { return Demo.screen.hasPrefix("tour") }
        return !Local.bool(doneKey, false)
    }
    private var free: Bool {
        let r = Router.shared
        return r.sheet == nil && r.full == nil && !WorkoutSession.shared.isActive && !RouteSession.shared.isOn
    }
    // Al entrar, si no hay nada abierto ni en curso. Si no, queda para la próxima vez.
    func startIfNeeded() async {
        guard Self.shouldShow, !showing else { return }
        try? await Task.sleep(nanoseconds: 1_400_000_000)
        guard !Task.isCancelled, Self.shouldShow, !showing, free else { return }
        showing = true
    }
    // Silenciada en Ajustes, el tutorial empieza sin voz; encenderla acá la enciende en la app.
    var speaks: Bool { voice && Voice.on }
    func toggleVoice() {
        let v = !speaks
        voice = v
        if v { Voice.set(true) } else { CueAudio.shared.stopSpeaking() }
    }
    func replay() {
        let r = Router.shared
        guard !WorkoutSession.shared.isActive else { r.sheet = nil; r.say("Terminá el entreno para ver el tutorial"); return }
        r.sheet = nil
        Task {
            try? await Task.sleep(nanoseconds: 500_000_000)      // que baje la ventana
            showing = true
        }
    }
    func finish() {
        Local.d.set(true, forKey: Self.doneKey)
        CueAudio.shared.stopSpeaking()
        showing = false
        Router.shared.go(.inicio, panel: false)
    }
}

struct TourHost: View {
    @ObservedObject private var gate = TourGate.shared
    var body: some View {
        ZStack { if gate.showing { TourView().transition(.opacity) } }
            .animation(.easeOut(duration: 0.25), value: gate.showing)
            .task { await gate.startIfNeeded() }
    }
}

private struct TourStep {
    enum Target { case none, body, slot(StageSlot?), panel, tab(Int) }
    var title: String, text: String
    var section: AppSection?
    var up = false
    var target: @MainActor () -> Target = { .none }

    // El lugar de un botón alrededor de la silueta, por su texto.
    @MainActor static func button(_ widgets: [StageSlot: StageWidget], _ words: String...) -> Target {
        for word in words {
            for slot in StageSlot.allCases {
                if case .button(_, let label, _)? = widgets[slot]?.kind, label.localizedCaseInsensitiveContains(word) { return .slot(slot) }
            }
        }
        return .none
    }
    @MainActor static let all: [TourStep] = [
        TourStep(title: "Bienvenido a GymTrack", text: "Te muestro en un minuto dónde está cada cosa. Podés saltarlo cuando quieras."),
        TourStep(title: "Tu cuerpo", text: "Los músculos se pintan según cuánto los entrenaste esta semana. Tocá un músculo para ver sus series y tus ejercicios. Deslizá hacia un lado para ver la espalda.",
                 section: .inicio, target: { .body }),
        TourStep(title: "Datos rápidos", text: "Alrededor de la silueta ves datos y botones de cada sección. Tocá un dato para verlo completo.",
                 section: .inicio, target: { .slot(StageSlot.allCases.first { InicioStage.widgets()[$0] != nil }) }),
        TourStep(title: "Empezar un entreno", text: "Acá ves tu rutina, y arranca recién cuando tocás Empezar. También podés hacer un entreno libre e ir agregando ejercicios.",
                 section: .entrenar, target: { TourStep.button(EntrenarStage.widgets(), "Empezar", "Entreno") }),
        TourStep(title: "Rutas", text: "Grabá tus caminatas con el mapa, también sin señal. Te acompaña con la pantalla bloqueada.",
                 section: .entrenar, target: { TourStep.button(EntrenarStage.widgets(), "Ruta") }),
        TourStep(title: "Crear rutinas", text: "En Rutinas creás las tuyas: les ponés nombre, los días y los ejercicios.",
                 section: .rutinas, target: { TourStep.button(RutinasStage.widgets(), "Nueva", "Crear") }),
        TourStep(title: "Tu progreso", text: "Deslizá el panel hacia arriba y ves tu peso, la fuerza de cada ejercicio, la comida y la apnea.",
                 section: .progreso, up: true, target: { .panel }),
        TourStep(title: "Más y Ajustes", text: "En Más están tu perfil, el historial y los ajustes. El coach y la calculadora son los dos botones redondos de arriba de la barra. Ahí cambiás el tema, el color y las unidades, y podés volver a ver este tutorial.",
                 section: .inicio, target: { .tab(4) }),
        TourStep(title: "¡Listo!", text: "Ya sabés dónde está todo. ¡A entrenar!", section: .inicio),
    ]
}

struct TourView: View {
    @Environment(\.pal) private var pal
    @Environment(\.accessibilityReduceMotion) private var still
    @ObservedObject private var gate = TourGate.shared
    @State private var index = 0
    @State private var cardHeight: CGFloat = 210
    private var step: TourStep { TourStep.all[index] }

    var body: some View {
        GeometryReader { g in
            let screen = Screen(g)
            let hole = screen.rect(step.target())
            ZStack(alignment: .top) {
                Color.clear.contentShape(Rectangle()).onTapGesture {}      // los toques no llegan a la app
                Hole(rect: hole ?? CGRect(x: screen.width / 2, y: screen.height / 2, width: 0, height: 0))
                    .fill(Color.black.opacity(0.68), style: FillStyle(eoFill: true)).allowsHitTesting(false)
                if let hole {
                    RoundedRectangle(cornerRadius: 16).stroke(pal.accent, lineWidth: 2)
                        .frame(width: hole.width, height: hole.height).position(x: hole.midX, y: hole.midY).allowsHitTesting(false)
                }
                card.dynamicTypeSize(...DynamicTypeSize.accessibility1).padding(.horizontal, 14).frame(maxWidth: 480)
                    .background(GeometryReader { c in Color.clear.preference(key: CardHeight.self, value: c.size.height) })
                    .onPreferenceChange(CardHeight.self) { h in Task { @MainActor in if h > 0 { cardHeight = h } } }
                    .frame(maxWidth: .infinity)
                    .offset(y: screen.cardTop(hole, cardHeight))
            }
            .frame(height: screen.height, alignment: .top)
            .ignoresSafeArea()
        }
        .ignoresSafeArea(.keyboard)
        .animation(still ? nil : .easeInOut(duration: 0.3), value: index)
        .accessibilityAddTraits(.isModal)
        .onAppear { go(0) }
        .task {
            // "tour-3" abre directo en ese paso (fotos de prueba).
            if Demo.on, let n = Demo.screen.split(separator: "-").last.flatMap({ Int($0) }) { go(n) }
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(index + 1) de \(TourStep.all.count)").font(.caption.weight(.semibold)).foregroundStyle(pal.muted)
                Spacer()
                Button {
                    gate.toggleVoice()
                    say()
                } label: {
                    Label(gate.speaks ? "Voz" : "Sin voz", systemImage: gate.speaks ? "speaker.wave.2" : "speaker.slash")
                        .font(.footnote.weight(.semibold)).padding(.horizontal, 12).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(gate.speaks ? pal.accent : pal.muted)
                .accessibilityLabel(gate.speaks ? "Apagar la voz" : "Encender la voz")
            }
            Text(step.title).font(.title3.bold())
            Text(step.text).font(.subheadline).foregroundStyle(pal.text.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                let last = index == TourStep.all.count - 1
                if !last {
                    Button("Saltar") { gate.finish() }.buttonStyle(.plain).font(.subheadline.weight(.semibold)).foregroundStyle(pal.muted)
                        .frame(minWidth: 56, minHeight: 44).contentShape(Rectangle())
                }
                Spacer()
                if index > 0 { Button("Atrás") { go(index - 1) }.buttonStyle(SecondaryButton(wide: false)) }
                Button(index == 0 ? "Empezar" : last ? "Terminar" : "Siguiente") { if last { gate.finish() } else { go(index + 1) } }
                    .buttonStyle(PrimaryButton(wide: false))
            }
            .padding(.top, 4)
        }
        .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 14)
        .background(pal.panel, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(pal.line, lineWidth: 1))
        .shadow(color: .black.opacity(0.4), radius: 20, y: 8)
    }

    private func go(_ n: Int) {
        index = max(0, min(TourStep.all.count - 1, n))
        let s = step
        if let section = s.section { Router.shared.go(section, panel: s.up) }
        if index > 0 { say() }
    }
    private func say() {
        guard gate.speaks, !Demo.on else { return }
        CueAudio.shared.speak("\(step.title). \(step.text)", language: "es-ES", rate: 1.05)
    }

    private struct CardHeight: PreferenceKey {
        static var defaultValue: CGFloat { 0 }
        static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
    }

    // Dónde cae cada cosa. Mismas medidas que Shell y StageView.
    private struct Screen {
        let width: CGFloat, height: CGFloat, top: CGFloat, bottom: CGFloat
        init(_ g: GeometryProxy) {
            width = g.size.width; top = g.safeAreaInsets.top; bottom = max(g.safeAreaInsets.bottom, 10)
            height = g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom
        }
        func rect(_ t: TourStep.Target) -> CGRect? {
            let y0 = top + 46, h = height - 64 - bottom - 72 - y0 - 38       // alto de la silueta
            switch t {
            case .none, .slot(nil): return nil
            case .body:
                let w = min(width - 16, h * 400 / 750)
                return CGRect(x: (width - w) / 2, y: y0, width: w, height: h)
            case .slot(let s?):
                let w = min(124, width * 0.31)
                let share: CGFloat = s == .tl || s == .tr ? 0.01 : s == .ml || s == .mr ? 0.305 : 0.60
                return CGRect(x: s.left ? 12 : width - w - 12, y: y0 + h * share, width: w, height: 92).insetBy(dx: -6, dy: -4)
            case .panel:
                return CGRect(x: 6, y: max(top, height * 0.30) + 4, width: width - 12, height: 200)
            case .tab(let i):
                let w = (width - 28 - 12) / 5
                return CGRect(x: 20 + w * CGFloat(i), y: height - bottom + 2 - 56, width: w, height: 56)
            }
        }
        // Debajo de lo señalado si entra; si no, arriba; si no, abajo de todo.
        func cardTop(_ hole: CGRect?, _ card: CGFloat) -> CGFloat {
            guard let hole else { return (height - card) / 2 }
            if height - bottom - 8 - (hole.maxY + 12) >= card { return hole.maxY + 12 }
            if hole.minY - 12 - (top + 8) >= card { return hole.minY - 12 - card }
            return height - bottom - 8 - card
        }
    }
}

// Todo oscuro menos un cuadro.
private struct Hole: Shape {
    var rect: CGRect
    var animatableData: CGRect.AnimatableData { get { rect.animatableData } set { rect.animatableData = newValue } }
    func path(in r: CGRect) -> Path {
        var p = Path(r)
        if rect.width > 1, rect.height > 1 { p.addRoundedRect(in: rect, cornerSize: CGSize(width: 16, height: 16)) }
        return p
    }
}
