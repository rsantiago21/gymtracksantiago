// La silueta fija y lo que va alrededor. Cada sección dice qué mostrar:
//
//   enum InicioStage: SectionStage {
//       static func widgets() -> [StageSlot: StageWidget] { [.tl: .stat("Racha", "4", "semanas"), ...] }
//       static func lens() -> StageLens { StageLens(text: "Series · 7 días", paint: .heat(...)) { zona in ... } }
//   }
//
// Se vuelven a pedir cuando cambian los datos, la sección o al llamar a
// StageState.shared.refresh().
import GymTrackCore
import SwiftUI

// Los seis lugares: arriba, medio y abajo, a cada lado del cuerpo.
enum StageSlot: String, CaseIterable, Hashable {
    case tl, ml, bl, tr, mr, br
    var left: Bool { self == .tl || self == .ml || self == .bl }
}

struct StageWidget {
    enum Kind {
        case stat(label: String, value: String, sub: String)
        case ring(label: String, current: Int, goal: Int)
        case bars(label: String, values: [Double], names: [String], sub: String)
        case button(symbol: String, label: String, primary: Bool)
        case custom(AnyView)
    }
    var kind: Kind
    var plus = false                         // un "+" chico al lado del nombre
    var action: (@MainActor () -> Void)?     // sin acción, un dato muestra su detalle al tocarlo
    var accessibility = ""

    static func stat(_ label: String, _ value: String, _ sub: String = "", plus: Bool = false, action: (@MainActor () -> Void)? = nil) -> Self {
        .init(kind: .stat(label: label, value: value, sub: sub), plus: plus, action: action)
    }
    static func ring(_ label: String, _ current: Int, of goal: Int, action: (@MainActor () -> Void)? = nil) -> Self {
        .init(kind: .ring(label: label, current: current, goal: goal), action: action)
    }
    static func bars(_ label: String, _ values: [Double], names: [String] = [], sub: String = "", action: (@MainActor () -> Void)? = nil) -> Self {
        .init(kind: .bars(label: label, values: values, names: names, sub: sub), action: action)
    }
    // Botón sin caja ni círculo: ícono de color y texto.
    static func button(_ symbol: String, _ label: String, primary: Bool = false, action: @escaping @MainActor () -> Void) -> Self {
        .init(kind: .button(symbol: symbol, label: label, primary: primary), action: action)
    }
    static func custom(_ accessibility: String = "", action: (@MainActor () -> Void)? = nil, @ViewBuilder _ view: () -> some View) -> Self {
        .init(kind: .custom(AnyView(view())), action: action, accessibility: accessibility)
    }
}

struct StageLens {
    var text = ""
    var paint: BodyPaint = .none
    var selected: Set<String> = []
    var onTap: (@MainActor (String) -> Void)?
}

@MainActor protocol SectionStage {
    static func widgets() -> [StageSlot: StageWidget]
    static func lens() -> StageLens
}

@MainActor
final class StageState: ObservableObject {
    static let shared = StageState()
    @Published var back = false              // se ve la espalda
    @Published fileprivate(set) var tip = ""
    @Published private var tick = 0
    func refresh() { tick += 1 }
    // Mensaje corto encima de la silueta ("Pecho: 12 series").
    func say(_ text: String) {
        tip = text
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if self?.tip == text { self?.tip = "" }
        }
    }
    // Girar para que se vea esa zona.
    func show(zone: String) { back = Zones.view(zone) == "back" }
}

struct StageView: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var state = StageState.shared
    let widgets: [StageSlot: StageWidget]
    let lens: StageLens
    let panelUp: Bool
    let lower: () -> Void
    var footInset: CGFloat = 0               // lugar para los botones redondos, a los lados
    @ObservedObject private var intro = Intro.shared
    @State private var turn = 0.0            // giro en grados
    @State private var shownBack = StageState.shared.back
    @State private var pop: StageSlot?

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { g in
                ZStack(alignment: .topLeading) {
                    Color.black.opacity(0.0001)
                        .onTapGesture { if pop != nil { pop = nil } else if panelUp { lower() } }
                    BodyView(back: shownBack, paint: lens.paint, selected: lens.selected, build: intro.build, onTap: { z in
                        if pop != nil { pop = nil; return }
                        lens.onTap?(z)
                    })
                    .shadow(color: pal.accent.opacity(intro.playing ? 0.75 : 0), radius: intro.playing ? 22 : 0)      // brilla mientras se arma
                    .animation(.easeOut(duration: 0.5), value: intro.playing)
                    .rotation3DEffect(.degrees(turn), axis: (0, 1, 0), perspective: 0.4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { v in
                        if abs(v.translation.width) > 50, abs(v.translation.width) > abs(v.translation.height) * 1.5 { state.back.toggle() }
                    })
                    ForEach(StageSlot.allCases, id: \.self) { slot in
                        if let w = widgets[slot] {
                            let hidden = panelUp && slot != .tl && slot != .tr
                            WidgetView(widget: w, left: slot.left) {
                                if let a = w.action { pop = nil; a() } else { withAnimation(.easeOut(duration: 0.15)) { pop = pop == slot ? nil : slot } }
                            }
                            .frame(width: min(124, g.size.width * 0.31), alignment: slot.left ? .leading : .trailing)
                            .offset(x: slot.left ? 12 : g.size.width - min(124, g.size.width * 0.31) - 12, y: top(slot, g.size.height))
                            .opacity(hidden ? 0 : intro.ui).allowsHitTesting(!hidden)
                        }
                    }
                    if let slot = pop, let w = widgets[slot] {
                        WidgetDetail(widget: w)
                            .frame(maxWidth: 230)
                            .frame(maxWidth: .infinity, alignment: slot.left ? .leading : .trailing)
                            .padding(.horizontal, 12)
                            .offset(y: slot == .tl || slot == .tr ? 124 : max(0, top(slot, g.size.height) - 150))
                            .onTapGesture { pop = nil }
                            .transition(.opacity)
                    }
                    if !state.tip.isEmpty {
                        Text(state.tip).font(.footnote.weight(.semibold)).multilineTextAlignment(.center)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(pal.panel, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(pal.accent, lineWidth: 1))
                            .frame(maxWidth: 170).frame(maxWidth: .infinity)
                            .transition(.opacity).allowsHitTesting(false)
                    }
                }
                .animation(.easeOut(duration: 0.2), value: state.tip)
                .animation(.easeOut(duration: 0.2), value: panelUp)
            }
            HStack(spacing: 10) {
                if !lens.text.isEmpty { Text(lens.text).font(.footnote).foregroundStyle(pal.muted).lineLimit(1).minimumScaleFactor(0.7) }
                HStack(spacing: 2) { side("Frente", false); side("Espalda", true) }
                    .padding(2).overlay(Capsule().stroke(pal.line, lineWidth: 1))
            }
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .frame(height: 38).padding(.horizontal, 12 + footInset).opacity(intro.ui)
        }
        .onChange(of: state.back) { _, b in flip(b) }
        .onChange(of: panelUp) { _, up in if up { pop = nil } }
    }

    private func top(_ s: StageSlot, _ h: CGFloat) -> CGFloat {
        switch s { case .tl, .tr: return h * 0.01; case .ml, .mr: return h * 0.305; case .bl, .br: return h * 0.60 }
    }
    private func side(_ label: String, _ b: Bool) -> some View {
        Button { state.back = b } label: {
            Text(label).font(.caption.weight(.semibold)).padding(.horizontal, 12).frame(height: 30)
                .foregroundStyle(state.back == b ? pal.text : pal.muted)
                .background(state.back == b ? pal.accent.opacity(0.16) : .clear, in: Capsule())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(state.back == b ? .isSelected : [])
    }
    private func flip(_ b: Bool) {
        if UIAccessibility.isReduceMotionEnabled { shownBack = b; return }
        withAnimation(.easeIn(duration: 0.16)) { turn = 90 } completion: {
            shownBack = b; turn = -90
            withAnimation(.easeOut(duration: 0.18)) { turn = 0 }
        }
    }
}

private struct WidgetView: View {
    @Environment(\.pal) private var pal
    let widget: StageWidget
    let left: Bool
    let tap: () -> Void
    private var side: HorizontalAlignment { left ? .leading : .trailing }

    var body: some View {
        Button(action: tap) {
            content
                .frame(maxWidth: .infinity, minHeight: 88, alignment: left ? .leading : .trailing)
                .multilineTextAlignment(left ? .leading : .trailing)
                .contentShape(Rectangle())
        }
        .buttonStyle(Press())
        .shadow(color: pal.bg.opacity(0.85), radius: 3)
        .accessibilityLabel(widget.accessibility.isEmpty ? label : widget.accessibility)
    }

    private struct Press: ButtonStyle {
        func makeBody(configuration c: Configuration) -> some View { c.label.scaleEffect(c.isPressed ? 0.95 : 1).animation(.easeOut(duration: 0.12), value: c.isPressed) }
    }

    @ViewBuilder private var content: some View {
        switch widget.kind {
        case .stat(let label, let value, let sub):
            let long = value.count > 7
            VStack(alignment: side, spacing: 3) {
                name(label)
                Text(value).font(.system(size: long ? 19 : 30, weight: .heavy)).monospacedDigit()
                    .lineLimit(long ? 2 : 1).minimumScaleFactor(0.6)
                if !sub.isEmpty { Text(sub).font(.system(size: 13)).foregroundStyle(pal.muted).lineLimit(2) }
            }
        case .ring(let label, let current, let goal):
            VStack(alignment: side, spacing: 3) {
                ZStack {
                    Circle().stroke(pal.line, lineWidth: 7)
                    Circle().trim(from: 0, to: min(1, Double(current) / Double(max(1, goal))))
                        .stroke(pal.accent, style: .init(lineWidth: 7, lineCap: .round)).rotationEffect(.degrees(-90))
                    Text("\(current)").font(.system(size: 19, weight: .heavy)).monospacedDigit()
                }
                .frame(width: 57, height: 57).padding(3.5)
                name(label)
                Text("\(current) de \(goal)").font(.system(size: 13)).foregroundStyle(pal.muted)
            }
        case .bars(let label, let values, _, let sub):
            let top = max(values.max() ?? 0, 0.0001)
            VStack(alignment: side, spacing: 3) {
                name(label)
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(Array(values.enumerated()), id: \.offset) { _, v in
                        RoundedRectangle(cornerRadius: 3).fill(v > 0 ? pal.accent.opacity(0.8) : pal.line)
                            .frame(maxWidth: 11).frame(height: max(3, 44 * v / top))
                    }
                }
                .frame(height: 44, alignment: .bottom)
                if !sub.isEmpty { Text(sub).font(.system(size: 13)).foregroundStyle(pal.muted) }
            }
        case .button(let symbol, let label, let primary):
            VStack(alignment: side, spacing: 5) {
                Image(systemName: symbol).font(.system(size: primary ? 34 : 27, weight: .regular)).foregroundStyle(pal.accent)
                Text(label).font(.system(size: 17, weight: .heavy)).lineLimit(2).minimumScaleFactor(0.8)
            }
        case .custom(let v):
            v
        }
    }
    private func name(_ t: String) -> some View {
        HStack(spacing: 4) {
            Text(t).font(.system(size: 14, weight: .semibold)).foregroundStyle(pal.muted).lineLimit(1).minimumScaleFactor(0.7)
            if widget.plus { Image(systemName: "plus").font(.system(size: 11, weight: .bold)).foregroundStyle(pal.accent) }
        }
    }
    private var label: String {
        switch widget.kind {
        case .stat(let l, let v, let s): return "\(l): \(v) \(s)"
        case .ring(let l, let c, let g): return "\(l): \(c) de \(g)"
        case .bars(let l, let v, _, let s): return "\(l): \(v.map { Num.text($0) }.joined(separator: ", ")) \(s)"
        case .button(_, let l, _): return l
        case .custom: return ""
        }
    }
}

// Globo con el dato completo.
private struct WidgetDetail: View {
    @Environment(\.pal) private var pal
    let widget: StageWidget
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch widget.kind {
            case .stat(let l, let v, let s):
                Text(l).font(.footnote).foregroundStyle(pal.muted); Text(v).font(.title3.bold()); if !s.isEmpty { Text(s).font(.footnote).foregroundStyle(pal.muted) }
            case .ring(let l, let c, let g):
                Text(l).font(.footnote).foregroundStyle(pal.muted); Text("\(c) de \(g)").font(.title3.bold())
                Text(c >= g ? "¡Meta cumplida esta semana!" : "Te faltan \(g - c) esta semana").font(.footnote).foregroundStyle(pal.muted)
            case .bars(let l, let v, let names, let s):
                Text(l).font(.footnote).foregroundStyle(pal.muted)
                ForEach(Array(v.enumerated()), id: \.offset) { i, x in
                    HStack { Text(names[safe: i] ?? "\(i + 1)"); Spacer(); Text(Num.text(x)).bold().monospacedDigit() }.font(.footnote)
                }
                if !s.isEmpty { Text(s).font(.caption).foregroundStyle(pal.muted) }
            default: EmptyView()
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(pal.panel, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(pal.accent.opacity(0.6), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
    }
}
