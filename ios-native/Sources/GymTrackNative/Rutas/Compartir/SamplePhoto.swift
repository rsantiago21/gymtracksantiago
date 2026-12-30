// Fotos de ejemplo de las rutas de prueba: paisajes dibujados en el momento,
// como js/features/rutas/sample-photos.js (no son fotos reales).
import UIKit

enum SamplePhoto {
    static let scenes = ["bosque", "rio", "niebla", "mirador", "cascada", "atardecer"]
    private static let W = 1200.0, H = 800.0
    private static let cache = NSCache<NSNumber, UIImage>()

    // Paisaje n (siempre el mismo para el mismo número).
    static func image(_ n: Int) -> UIImage {
        if let c = cache.object(forKey: n as NSNumber) { return c }
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1; f.opaque = true
        let img = UIGraphicsImageRenderer(size: CGSize(width: W, height: H), format: f).image { r in
            var p = Painter(x: r.cgContext, scene: scenes[((n % scenes.count) + scenes.count) % scenes.count], seed: Double(1234 + n * 777))
            p.draw()
        }
        cache.setObject(img, forKey: n as NSNumber)
        return img
    }

    private struct Painter {
        let x: CGContext, scene: String
        var seed: Double
        let space = CGColorSpaceCreateDeviceRGB()

        mutating func r() -> Double {
            seed = (seed * 16807).truncatingRemainder(dividingBy: 2147483647)
            return seed / 2147483647
        }
        func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { CGColor(red: r / 255, green: g / 255, blue: b / 255, alpha: a) }
        func hex(_ s: String) -> CGColor { UIColor(hexRGB: s).cgColor }
        func hsl(_ h: Double, _ s: Double, _ l: Double) -> CGColor {
            let s = s / 100, l = l / 100, c = (1 - abs(2 * l - 1)) * s, k = h / 60
            let q = c * (1 - abs(k.truncatingRemainder(dividingBy: 2) - 1)), m = l - c / 2
            let t: (Double, Double, Double)
            switch Int(k) % 6 {
            case 0: t = (c, q, 0)
            case 1: t = (q, c, 0)
            case 2: t = (0, c, q)
            case 3: t = (0, q, c)
            case 4: t = (q, 0, c)
            default: t = (c, 0, q)
            }
            return CGColor(red: t.0 + m, green: t.1 + m, blue: t.2 + m, alpha: 1)
        }
        func gradient(_ stops: [(Double, CGColor)]) -> CGGradient? {
            CGGradient(colorsSpace: space, colors: stops.map { $0.1 } as CFArray, locations: stops.map { CGFloat($0.0) })
        }
        func linear(_ y0: Double, _ y1: Double, _ stops: [(Double, CGColor)], in rect: CGRect) {
            guard let g = gradient(stops) else { return }
            x.saveGState(); x.clip(to: rect)
            x.drawLinearGradient(g, start: CGPoint(x: 0, y: y0), end: CGPoint(x: 0, y: y1), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            x.restoreGState()
        }
        func radial(_ cx: Double, _ cy: Double, _ r0: Double, _ r1: Double, _ stops: [(Double, CGColor)]) {
            guard let g = gradient(stops) else { return }
            x.drawRadialGradient(g, startCenter: CGPoint(x: cx, y: cy), startRadius: r0, endCenter: CGPoint(x: cx, y: cy), endRadius: r1, options: [])
        }
        func soft(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, _ a: Double) {
            x.saveGState()
            x.translateBy(x: cx, y: cy); x.scaleBy(x: 1, y: ry / rx)
            radial(0, 0, 0, rx, [(0, rgb(255, 255, 255, a)), (0.5, rgb(255, 255, 255, a * 0.55)), (1, rgb(255, 255, 255, 0))])
            x.restoreGState()
        }
        func band(_ y: Double, _ h: Double, _ a: Double) {
            linear(y - h, y + h, [(0, rgb(240, 245, 245, 0)), (0.5, rgb(240, 245, 245, a)), (1, rgb(240, 245, 245, 0))], in: CGRect(x: 0, y: y - h, width: W, height: h * 2))
        }
        func oval(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, _ turn: Double, _ c: CGColor) {
            x.saveGState()
            x.translateBy(x: cx, y: cy); x.rotate(by: turn)
            x.setFillColor(c)
            x.fillEllipse(in: CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2))
            x.restoreGState()
        }
        func shape(_ p: [(Double, Double)]) {
            x.beginPath()
            for (i, q) in p.enumerated() { let c = CGPoint(x: q.0, y: q.1); if i == 0 { x.move(to: c) } else { x.addLine(to: c) } }
            x.closePath()
        }
        func water(_ p: [(Double, Double)], _ a: Double) {
            x.saveGState(); shape(p); x.clip()
            linear(H * 0.4, H, [(0, rgb(236, 248, 250, a)), (1, rgb(120, 175, 185, a))], in: CGRect(x: 0, y: 0, width: W, height: H))
            x.restoreGState()
        }

        mutating func draw() {
            sky()
            mountains()
            for _ in 0..<900 {                       // primer plano
                let c = hsl(88 + r() * 45, 30 + r() * 25, 10 + r() * 20), yy = H * 0.78 + r() * H * 0.24
                let cx = r() * W, rx = 8 + r() * 20, ry = 5 + r() * 13
                oval(cx, yy, rx, ry, r() * 3, c)
            }
            if scene == "rio" || scene == "cascada" { river() }
            if scene == "mirador" || scene == "bosque" || scene == "atardecer" { trail() }
        }
        private mutating func sky() {
            let c: (String, String)
            switch scene {
            case "bosque": c = ("#8ec5e8", "#dff0ef")
            case "rio": c = ("#7db9e2", "#e5f2ea")
            case "niebla": c = ("#b9c7cc", "#e6ecec")
            case "mirador": c = ("#4f9ddb", "#cfe8f3")
            case "cascada": c = ("#93b9c4", "#dbe9e4")
            default: c = ("#3b4a86", "#f7a65a")
            }
            linear(0, H * 0.7, [(0, hex(c.0)), (1, hex(c.1))], in: CGRect(x: 0, y: 0, width: W, height: H))
            if scene == "atardecer" { radial(780, 380, 10, 260, [(0, rgb(255, 240, 190)), (0.2, rgb(255, 205, 120, 0.8)), (1, rgb(255, 170, 90, 0))]) }
            for _ in 0..<16 { let a = r() * W, b = 50 + r() * 200, c = 110 + r() * 190, d = 20 + r() * 36; soft(a, b, c, d, 0.6) }
        }
        private mutating func mountains() {
            let hue = scene == "atardecer" ? 250.0 : 145.0, layers = 6
            for k in 0..<layers {
                let near = Double(k) / Double(layers - 1), base = H * (0.36 + near * 0.36), amp = 95 - near * 35, ph = r() * 9
                func y(_ i: Double) -> Double {
                    let a = sin(i / 190 + ph) * 0.55, b = sin(i / 83 + ph * 2) * 0.28, c = sin(i / 31 + ph * 3) * 0.09
                    return base - amp * (a + b + c)
                }
                var p: [(Double, Double)] = [(0, H)]
                for i in stride(from: 0.0, through: W, by: 6) { p.append((i, y(i) - (near > 0.5 ? r() * 9 * near : 0))) }
                p.append((W, H))
                shape(p)
                x.setFillColor(hsl(hue - near * 30, 16 + near * 26, 62 - near * 43)); x.fillPath()
                if near >= 0.6 {                     // copas de árboles
                    for i in stride(from: 0.0, to: W, by: 7) {
                        let h = (10 + r() * 26) * near, c = hsl(100 + r() * 38, 28 + r() * 20, 12 + r() * 16)
                        oval(i, y(i) + r() * 70, h * 0.8, h, 0, c)
                    }
                }
                if scene == "niebla" || k == 2 { band(base + 30, 80, scene == "niebla" ? 0.6 : 0.3) }
            }
        }
        private mutating func river() {
            if scene == "cascada" {
                shape([(430, H), (470, 250), (560, 215), (700, 225), (770, 300), (800, H)])
                x.setFillColor(hex("#2b302c")); x.fillPath()
                for _ in 0..<260 {                   // plantas en la roca, a los lados del agua
                    let left = r() < 0.5, d = pow(r(), 1.6) * 85, yy = 225 + r() * 560
                    let e = left ? 430 + (H - yy) * 0.07 + d : 800 - (H - yy) * 0.06 - d
                    let c = hsl(95 + r() * 40, 28 + r() * 22, 13 + r() * 17), rx = 9 + r() * 20, ry = 7 + r() * 16
                    oval(e, yy, rx, ry, r() * 3, c)
                }
                water([(585, 232), (665, 232), (690, 690), (560, 690)], 0.95)
                x.setStrokeColor(rgb(255, 255, 255, 0.75))
                for _ in 0..<70 {
                    let a = 580 + r() * 90
                    x.setLineWidth(1 + r() * 2)
                    x.move(to: CGPoint(x: a, y: 235 + r() * 160))
                    x.addLine(to: CGPoint(x: a + (a - 625) * 0.25, y: 480 + r() * 200)); x.strokePath()
                }
                soft(625, 690, 190, 56, 0.85)
                water([(520, 700), (735, 700), (900, H), (330, H)], 0.85)
            } else {
                water([(600, 520), (640, 520), (720, 600), (690, 660), (980, H), (240, H), (560, 670), (650, 600)], 0.92)
            }
            for _ in 0..<46 {
                let c = hsl(150, 5, 24 + r() * 30), cx = 300 + r() * 640, cy = 690 + r() * 110, rx = 10 + r() * 30
                oval(cx, cy, rx, 6 + r() * 15, 0, c)
            }
        }
        private func trail() {
            x.beginPath()
            x.move(to: CGPoint(x: 470, y: H))
            x.addCurve(to: CGPoint(x: 640, y: 620), control1: CGPoint(x: 560, y: 720), control2: CGPoint(x: 690, y: 700))
            x.addLine(to: CGPoint(x: 660, y: 620))
            x.addCurve(to: CGPoint(x: 720, y: H), control1: CGPoint(x: 740, y: 700), control2: CGPoint(x: 690, y: 730))
            x.closePath()
            x.setFillColor(hex(scene == "atardecer" ? "#5b4636" : "#a98a63")); x.fillPath()
        }
    }
}

extension UIColor {
    convenience init(hexRGB s: String, alpha: CGFloat = 1) {
        let v = UInt32(s.dropFirst(s.hasPrefix("#") ? 1 : 0), radix: 16) ?? 0
        self.init(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: alpha)
    }
}
