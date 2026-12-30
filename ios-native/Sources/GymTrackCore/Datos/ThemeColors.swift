// Colores: temas, acentos listos y contraste. Versión Swift de theme.js y accents.js.
import Foundation

public struct RGB: Hashable, Sendable {
    public var r: Double, g: Double, b: Double        // 0...255
    public init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }
    public init(hex: String) {
        var h = hex.replacingOccurrences(of: "#", with: "")
        if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
        let v = Int(h.prefix(6), radix: 16) ?? 0
        self.init(Double(v >> 16 & 255), Double(v >> 8 & 255), Double(v & 255))
    }
    public var hex: String {
        "#" + [r, g, b].map { String(format: "%02x", Int(max(0, min(255, $0)).rounded())) }.joined()
    }
    var lum: Double {
        let c = [r, g, b].map { v -> Double in let x = v / 255; return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
    }
    public func contrast(_ o: RGB) -> Double { let a = max(lum, o.lum), b = min(lum, o.lum); return (a + 0.05) / (b + 0.05) }
    var saturation: Double { let mx = max(r, g, b), mn = min(r, g, b); return mx > 0 ? (mx - mn) / mx : 0 }

    // color-mix(in oklab, self p, other): como mezcla la web los colores de la silueta.
    public func mix(_ o: RGB, _ p: Double) -> RGB {
        func lin(_ v: Double) -> Double { let x = v / 255; return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        func lab(_ c: RGB) -> (Double, Double, Double) {
            let r = lin(c.r), g = lin(c.g), b = lin(c.b)
            let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
            let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
            let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
            return (0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                    1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                    0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
        }
        let x = lab(self), y = lab(o)
        let L = x.0 * p + y.0 * (1 - p), A = x.1 * p + y.1 * (1 - p), B = x.2 * p + y.2 * (1 - p)
        let l = pow(L + 0.3963377774 * A + 0.2158037573 * B, 3)
        let m = pow(L - 0.1055613458 * A - 0.0638541728 * B, 3)
        let s = pow(L - 0.0894841775 * A - 1.2914855480 * B, 3)
        func gam(_ v: Double) -> Double { 255 * max(0, min(1, v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055)) }
        return RGB(gam(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
                   gam(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
                   gam(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s))
    }
}

public struct AccentOption: Identifiable, Sendable { public let name: String, hex: String; public var id: String { hex } }

public enum ThemeColors {
    public static let options: [String: [AccentOption]] = [
        "dark": [.init(name: "Océano", hex: "#66b8ff"), .init(name: "Laguna", hex: "#4fd8d0"), .init(name: "Orquídea", hex: "#e39bf7"),
                 .init(name: "Rosa", hex: "#ff94c2"), .init(name: "Lima", hex: "#cbe86b"), .init(name: "Blanco", hex: "#f2f4f7")],
        "light": [.init(name: "Cobalto", hex: "#2563eb"), .init(name: "Laguna", hex: "#0c7f8c"), .init(name: "Uva", hex: "#9d2fce"),
                  .init(name: "Frambuesa", hex: "#d61f78"), .init(name: "Marino", hex: "#1e3a8a"), .init(name: "Negro", hex: "#111111")],
        "black": [.init(name: "Eléctrico", hex: "#4db2ff"), .init(name: "Turquesa", hex: "#0ee8e1"), .init(name: "Fucsia", hex: "#f57dff"),
                  .init(name: "Rosa neón", hex: "#ff80b8"), .init(name: "Lima", hex: "#c8f53c"), .init(name: "Blanco", hex: "#ffffff")],
    ]
    static let bg = ["light": "#f2f4f7", "dark": "#0e1116", "black": "#000000"]
    static let text = ["light": "#0b0d10", "dark": "#f2f4f7", "black": "#f2f4f7"]

    // El acento, aclarado u oscurecido si no se lee sobre el fondo del tema.
    public static func readable(_ hex: String, theme: String) -> String {
        let back = RGB(hex: bg[theme] ?? bg["dark"]!), c = RGB(hex: hex), txt = text[theme] ?? text["dark"]!
        if c.contrast(back) >= 3.6 { return hex }
        if c.saturation < 0.25 { return txt }
        let to = theme == "light" ? 0.0 : 255.0
        var t = 0.05
        while t <= 1 {
            let m = RGB(c.r + (to - c.r) * t, c.g + (to - c.g) * t, c.b + (to - c.b) * t)
            if m.contrast(back) >= 3.6 { return m.hex }
            t += 0.05
        }
        return txt
    }
    // Acento legible, texto que va encima y color de la silueta.
    public static func accent(_ hex: String, theme: String) -> (accent: String, contrast: String, heat: String) {
        let a = readable(hex, theme: theme), c = RGB(hex: hex)
        let seen = c.contrast(RGB(hex: bg[theme] ?? bg["dark"]!)) >= 2
        return (a, RGB(hex: a).lum > 0.4 ? "#101500" : "#ffffff", c.saturation < 0.25 ? "#ff7a1a" : seen ? hex : a)
    }
}
