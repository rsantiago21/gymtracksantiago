// Colores de la app según el tema y el acento de Ajustes. En cualquier vista:
//   @Environment(\.pal) private var pal
//   Text("Hola").foregroundStyle(pal.muted)
import GymTrackCore
import SwiftUI
import UIKit

extension Color {
    init(_ c: RGB) { self.init(.sRGB, red: c.r / 255, green: c.g / 255, blue: c.b / 255) }
    init(hex: String) { self.init(RGB(hex: hex)) }
}

struct Palette: Equatable {
    var theme: String                      // dark, light, black
    var bg, panel, panel2, line, text, muted: Color
    var accent, onAccent, heat: Color
    var danger, blue, orange, green: Color
    var silIdle, silBase: RGB
    var heatRGB: RGB
    var isLight: Bool { theme == "light" }

    init(theme: String, accentHex: String) {
        self.theme = theme
        let c: [String]
        switch theme {
        case "light": c = ["#f2f4f7", "#ffffff", "#f7f9fb", "#e2e6eb", "#0b0d10", "#6b7280", "#c8cdd4", "#dfe3e8"]
        case "black": c = ["#000000", "#0a0a0b", "#111113", "#1d1d20", "#f2f4f7", "#89929d", "#2a2a2a", "#1a1a1a"]
        default:      c = ["#0e1116", "#181d24", "#1f242c", "#2e3540", "#f2f4f7", "#89929d", "#3a4048", "#2a2f36"]
        }
        bg = Color(hex: c[0]); panel = Color(hex: c[1]); panel2 = Color(hex: c[2]); line = Color(hex: c[3])
        text = Color(hex: c[4]); muted = Color(hex: c[5]); silIdle = RGB(hex: c[6]); silBase = RGB(hex: c[7])
        let a = ThemeColors.accent(accentHex, theme: theme)
        accent = Color(hex: a.accent); onAccent = Color(hex: a.contrast); heatRGB = RGB(hex: a.heat); heat = Color(hex: a.heat)
        let light = theme == "light"
        danger = Color(hex: light ? "#d92d2d" : "#ff6464"); blue = Color(hex: light ? "#1d6fb8" : "#7cc4ff")
        orange = Color(hex: light ? "#c2610c" : "#ff9f4a"); green = Color(hex: light ? "#15803d" : "#4ade80")
    }

    // Tono de un músculo según cuánto se trabajó (0...1), como .is-heat en la web.
    func heatColor(_ v: Double) -> Color {
        let soft = heatRGB.mix(RGB(hex: "#fff3e8"), 0.22)
        return Color(heatRGB.mix(soft, 0.25 + max(0, min(1, v)) * 0.75))
    }
    // Recuperación: rojo (0, recién entrenado) → verde (1, listo).
    static func recovery(_ p: Double) -> Color {
        // hsl(p*120, 72 %, 48 %)
        let h = max(0, min(1, p)) * 120 / 360, s = 0.72, l = 0.48
        let v = l + s * min(l, 1 - l)
        return Color(hue: h, saturation: v == 0 ? 0 : 2 * (1 - l / v), brightness: v)
    }
}

private struct PaletteKey: EnvironmentKey { static let defaultValue = Palette(theme: "black", accentHex: "#0ee8e1") }
extension EnvironmentValues {
    var pal: Palette { get { self[PaletteKey.self] } set { self[PaletteKey.self] = newValue } }
}

// Claro u oscuro del iPhone, sin importar el tema que use la app. Con
// preferredColorScheme(nil) una ventana abierta se quedaba con el tema anterior.
@MainActor
final class SystemLook: ObservableObject {
    static let shared = SystemLook()
    @Published private(set) var dark = UIScreen.main.traitCollection.userInterfaceStyle != .light
    private var watching = false
    func watch() {
        guard !watching, let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        watching = true
        read(scene)
        scene.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak self] (s: UIWindowScene, _: UITraitCollection) in self?.read(s) }
    }
    private func read(_ scene: UIWindowScene) {
        let now = scene.traitCollection.userInterfaceStyle != .light
        if now != dark { dark = now }
    }
}

// Pone el tema en todo lo de adentro. Usarlo también en cada hoja o pantalla
// completa: las ventanas nuevas no heredan todo.
struct Themed: ViewModifier {
    @ObservedObject private var store = Store.shared
    @ObservedObject private var look = SystemLook.shared
    func body(content: Content) -> some View {
        let t = store.settings.theme
        let theme = t == "auto" ? (look.dark ? "dark" : "light") : ["light", "dark", "black"].contains(t) ? t : "black"
        let pal = Palette(theme: theme, accentHex: store.settings.accent)
        content
            .environment(\.pal, pal)
            .environment(\.locale, Dates.locale)
            .tint(pal.accent)
            .foregroundStyle(pal.text)
            .preferredColorScheme(theme == "light" ? .light : .dark)
            .onAppear { look.watch() }
    }
}
extension Themed {
    // El color que eligió, para dibujar sobre los videos: siempre van sobre fondo
    // oscuro, aunque la app esté en claro.
    @MainActor static func videoAccent() -> String { ThemeColors.readable(Store.shared.settings.accent, theme: "dark") }
}
extension View { func themed() -> some View { modifier(Themed()) } }
