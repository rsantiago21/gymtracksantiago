// Colores listos de Ajustes: medio cuerpo de la silueta con cada color sobre
// el tema puesto, y un punto con el color de los botones.
import GymTrackCore
import SwiftUI

struct AccentTiles: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = Store.shared
    private var female: Bool {
        let sex = store.db.profile.sex ?? ""
        return sex == "f" || (sex.isEmpty && store.settings["silhouette"].string == "female")
    }
    var body: some View {
        let now = store.settings.accent.lowercased()
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 14) {
            ForEach(ThemeColors.options[pal.theme] ?? []) { a in
                AccentTile(option: a, theme: pal.theme, female: female, on: a.hex == now) {
                    Haptics.tap()
                    store.setSettings { $0["accent"] = .string(a.hex) }
                }
            }
        }
    }
}

private struct AccentTile: View {
    @Environment(\.pal) private var pal
    let option: AccentOption
    let theme: String
    let female: Bool, on: Bool
    let pick: () -> Void

    var body: some View {
        let c = Palette(theme: theme, accentHex: option.hex)
        Button(action: pick) {
            VStack(spacing: 7) {
                TileBody(pieces: female ? TileShapes.female : TileShapes.male, colors: c)
                    .frame(height: 104).frame(maxWidth: .infinity)
                    .background(LinearGradient(colors: [pal.text.opacity(0.09), pal.text.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    .overlay(alignment: .topTrailing) {
                        Circle().fill(c.accent).frame(width: 16, height: 16)
                            .overlay(Circle().stroke(pal.text.opacity(0.22), lineWidth: 1)).padding(9)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(pal.text.opacity(0.16), lineWidth: 1))
                    .padding(4)
                    .overlay(RoundedRectangle(cornerRadius: 22).stroke(on ? c.accent : .clear, lineWidth: 2.5))
                Text(option.name).font(.footnote.weight(on ? .heavy : .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct TilePiece { let path: Path, heat: Double?, decor: Bool }

// Los trazos se leen una sola vez.
@MainActor private enum TileShapes {
    static let male = make(SilhouetteData.male), female = make(SilhouetteData.female)
    // Músculos "entrenados" del dibujo, con distinta fuerza como en Inicio.
    private static let heat: [String: Double] = ["chest": 1, "front_delts": 0.55, "biceps_short": 0.55, "biceps_long": 0.55, "abs": 0.2]
    private static func make(_ all: [SilhouettePiece]) -> [TilePiece] {
        all.filter { $0.view == "front" }.map { TilePiece(path: path($0.d), heat: heat[$0.zone], decor: $0.zone.isEmpty) }
    }
    private static func path(_ d: String) -> Path {
        var p = Path(), first = true, x: Double?
        for t in d.split(separator: " ") {
            if let n = Double(t) {
                guard let px = x else { x = n; continue }
                let pt = CGPoint(x: px, y: n)
                if first { p.move(to: pt); first = false } else { p.addLine(to: pt) }
                x = nil
            } else if t == "M" { first = true } else if t == "Z" { p.closeSubpath() }
        }
        return p
    }
}

private struct TileBody: View {
    let pieces: [TilePiece]
    let colors: Palette
    var body: some View {
        Canvas { ctx, size in
            // De la cabeza a la cadera, centrado y llenando el cuadro.
            let k = max(size.width / 324, size.height / 290)
            ctx.translateBy(x: (size.width - 324 * k) / 2, y: 0)
            ctx.scaleBy(x: k, y: k)
            ctx.translateBy(x: -26, y: -34)
            for s in pieces {
                let fill: Color = s.heat.map(colors.heatColor) ?? Color(s.decor ? colors.silBase : colors.silIdle)
                ctx.fill(s.path, with: .color(fill))
                ctx.stroke(s.path, with: .color(colors.bg), style: StrokeStyle(lineWidth: 3, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }
}
