// La silueta. Dibuja las piezas y avisa qué músculo se tocó.
//   BodyView(back: false, paint: .heat(["chest": 1, "lats": 0.4]), selected: [], onTap: { zona in ... })
import GymTrackCore
import SwiftUI
import UIKit

enum BodyPaint: Equatable {
    case none
    case heat([String: Double])         // zona → 0...1, más series más fuerte
    case recovery([String: Double])     // zona → 0 (cansado) ... 1 (listo)
    case picked([String])               // zonas elegidas, con el color de acento
    case week([String: Double])         // zona → series de la semana: poco, bien o mucho
}

// Trazos ya leídos, una sola vez.
private struct BodyShape {
    let piece: SilhouettePiece; let path: Path
    let center: CGPoint, order: Double       // para armarla al abrir: 0 el tronco … 1 lo más lejano
}
@MainActor private enum BodyShapes {
    static let male = make(SilhouetteData.male), female = make(SilhouetteData.female)
    static func make(_ pieces: [SilhouettePiece]) -> [String: [BodyShape]] {
        Dictionary(grouping: pieces, by: \.view).mapValues { list in
            let middle = CGPoint(x: 200, y: 330)
            let all = list.map { p -> (SilhouettePiece, Path, CGPoint) in let d = path(p.d), b = d.boundingRect; return (p, d, CGPoint(x: b.midX, y: b.midY)) }
            func far(_ c: CGPoint) -> Double { hypot(c.x - middle.x, c.y - middle.y) }
            let most = max(1, all.map { far($0.2) }.max() ?? 1)
            return all.map { BodyShape(piece: $0.0, path: $0.1, center: $0.2, order: far($0.2) / most) }
        }
    }
    static func path(_ d: String) -> Path {
        var p = Path(), nums: [Double] = [], cmd = "M"
        func flush() {
            var i = 0
            while i + 1 < nums.count {
                let pt = CGPoint(x: nums[i] + 12, y: nums[i + 1])
                if cmd == "M" && i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                i += 2
            }
            nums = []
        }
        for t in d.split(separator: " ") {
            if let n = Double(t) { nums.append(n) } else {
                flush()
                if t == "Z" { p.closeSubpath() } else { cmd = String(t) }
            }
        }
        flush()
        return p
    }
}

struct BodyView: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = Store.shared
    var back = false
    var paint: BodyPaint = .none
    var selected: Set<String> = []          // zonas resaltadas; las demás se apagan un poco
    var animate = true                      // encender los músculos de a uno al cambiar
    var duration = 0.9
    var build = 1.0                         // 0 sin piezas → 1 armada (al abrir la app)
    var onTap: ((String) -> Void)?
    @State private var light = 1.0          // 0 apagado → 1 encendido

    static let ratio = 400.0 / 750.0
    private var shapes: [BodyShape] {
        ((store.db.profile.sex ?? "") == "f" || ((store.db.profile.sex ?? "").isEmpty && store.settings["silhouette"].string == "female")
            ? BodyShapes.female : BodyShapes.male)[back ? "back" : "front"] ?? []
    }

    var body: some View {
        let shapes = shapes, values = values
        // Los músculos se encienden de más a menos trabajado.
        let order = Dictionary(uniqueKeysWithValues: Set(values.values.map { ($0 * 1000).rounded() }).sorted(by: isRecovery ? (<) : (>)).enumerated().map { ($1, $0) })
        LightCanvas(progress: light, build: build, shapes: shapes.map { s in
            let v = values[s.piece.id]
            return .init(path: s.path, idle: idle(s.piece), lit: v.map(color), order: v.flatMap { order[($0 * 1000).rounded()] } ?? 0,
                         selected: isSelected(s.piece), dim: !selected.isEmpty && !s.piece.zone.isEmpty && !isSelected(s.piece), hair: s.piece.style == "hair",
                         center: s.center, far: s.order)
        }, edge: pal.bg, ring: pal.heat, steps: max(1, order.count))
        .aspectRatio(Self.ratio, contentMode: .fit)
        .overlay {
            if let onTap {
                GeometryReader { g in
                    Color.clear.contentShape(Rectangle()).onTapGesture(coordinateSpace: .local) { p in
                        if let z = zone(at: p, size: g.size) { Haptics.tap(); onTap(z) }
                    }
                }
            }
        }
        .onAppear { if animate { run() } }
        .onChange(of: paint) { _, _ in if animate { run() } }
        .onChange(of: back) { _, _ in if animate { run() } }
        .accessibilityElement()
        .accessibilityLabel(back ? "Silueta de espalda" : "Silueta de frente")
    }

    private func run() {
        if UIAccessibility.isReduceMotionEnabled { light = 1; return }
        light = 0
        withAnimation(.easeOut(duration: duration)) { light = 1 }
    }
    private var isRecovery: Bool { if case .recovery = paint { return true }; return false }

    // Valor de cada pieza. Si varias zonas comparten una, manda la más trabajada
    // (o la menos recuperada).
    private var values: [String: Double] {
        var out: [String: Double] = [:]
        switch paint {
        case .none: break
        case .heat(let h):
            for (z, v) in h where v > 0 { for p in Zones.pieces[z] ?? [] { out[p] = max(out[p] ?? 0, min(1, v)) } }
        case .recovery(let r):
            for (z, v) in r { for p in Zones.pieces[z] ?? [] { out[p] = min(out[p] ?? 1, max(0, min(1, v))) } }
        case .picked(let list):
            for z in list { for p in Zones.pieces[z] ?? [] { out[p] = 1 } }
        case .week(let sets):
            for (z, v) in sets where v > 0 { for p in Zones.pieces[z] ?? [] { out[p] = max(out[p] ?? 0, v) } }
        }
        return out
    }
    private func color(_ v: Double) -> Color {
        switch paint {
        case .recovery: return Palette.recovery(v)
        case .picked: return pal.accent
        case .week: return WeekRecap.status(v).map(\.color) ?? pal.muted
        default: return pal.heatColor(v)
        }
    }
    private func idle(_ p: SilhouettePiece) -> Color {
        if p.style == "hair" { return Color(pal.silBase.mix(pal.isLight ? RGB(hex: "#f2f4f7") : RGB(hex: "#000000"), 0.72)) }
        return Color(p.zone.isEmpty ? pal.silBase : pal.silIdle)
    }
    private func isSelected(_ p: SilhouettePiece) -> Bool {
        guard !selected.isEmpty, !p.zone.isEmpty else { return false }
        return selected.contains { $0 == p.zone || (Zones.pieces[$0] ?? []).contains(p.id) }
    }
    private func zone(at p: CGPoint, size: CGSize) -> String? {
        let k = 400 / size.width
        let q = CGPoint(x: p.x * k, y: p.y * k)
        let muscles = shapes.filter { !$0.piece.zone.isEmpty }
        if let hit = muscles.last(where: { $0.path.contains(q) }) { return hit.piece.zone }
        // Un toque un poco afuera igual cuenta: el dedo tapa músculos chicos.
        for r in stride(from: 5.0, through: 14.0, by: 4.5) {
            for a in stride(from: 0.0, to: 2 * Double.pi, by: .pi / 4) {
                let t = CGPoint(x: q.x + cos(a) * r, y: q.y + sin(a) * r)
                if let hit = muscles.last(where: { $0.path.contains(t) }) { return hit.piece.zone }
            }
        }
        return nil
    }
}

// El dibujo, aparte para poder animarlo.
private struct LightCanvas: View, Animatable {
    struct Item { let path: Path, idle: Color, lit: Color?, order: Int, selected: Bool, dim: Bool, hair: Bool, center: CGPoint, far: Double }
    var progress: Double
    var build: Double
    let shapes: [Item]
    let edge: Color, ring: Color
    let steps: Int
    var animatableData: AnimatablePair<Double, Double> { get { .init(progress, build) } set { progress = newValue.first; build = newValue.second } }

    var body: some View {
        Canvas { ctx, size in
            ctx.scaleBy(x: size.width / 400, y: size.width / 400)
            for s in shapes {
                var c = ctx
                // Como en la web: cada pieza llega de un poco más afuera, chica y transparente.
                let piece = IntroMotion.piece(build, far: s.far)
                guard piece > 0 else { continue }
                if piece < 1 {
                    let away = CGFloat((1 - piece) * 0.22), size = CGFloat(0.55 + 0.45 * piece)
                    let dx: CGFloat = (s.center.x - 200) * away, dy: CGFloat = (s.center.y - 330) * away
                    c.translateBy(x: s.center.x + dx, y: s.center.y + dy)
                    c.scaleBy(x: size, y: size)
                    c.translateBy(x: -s.center.x, y: -s.center.y)
                }
                let base = (s.dim ? 0.45 : 1) * piece
                c.opacity = base
                c.fill(s.path, with: .color(s.idle))
                if let lit = s.lit {
                    // Cada nivel empieza un poquito después que el anterior.
                    let start = 0.6 * Double(s.order) / Double(steps)
                    c.opacity *= max(0, min(1, (progress - start) / 0.4))
                    c.fill(s.path, with: .color(lit))
                    c.opacity = base
                }
                if s.selected { c.stroke(s.path, with: .color(ring), style: .init(lineWidth: 3, lineJoin: .round)) }
                else if !s.hair { c.stroke(s.path, with: .color(edge), style: .init(lineWidth: 1.5, lineJoin: .round)) }
            }
        }
    }
}

// Frente y espalda lado a lado (resúmenes).
struct BodyPair: View {
    var paint: BodyPaint
    var selected: Set<String> = []
    var duration = 0.9
    var onTap: ((String) -> Void)?
    var body: some View {
        HStack(spacing: 4) {
            BodyView(back: false, paint: paint, selected: selected, duration: duration, onTap: onTap)
            BodyView(back: true, paint: paint, selected: selected, duration: duration, onTap: onTap)
        }
    }
}

extension WeekRecap.Status {
    var color: Color { Color(hex: self == .under ? "#4c8dff" : self == .ok ? "#2fbf71" : "#ff5147") }
}
