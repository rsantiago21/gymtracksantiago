// El logo de GymTrack: mancuerna, montañas y agua. Mismos trazos que los SVG
// (cuadro 98 274 828 476).
import SwiftUI
import UIKit

enum Logo {
    static let ratio = 828.0 / 476.0
    // light: placas azul oscuro, para fondos claros; si no, blancas.
    // halo: sombra oscura alrededor, para ponerlo sobre una foto.
    static func draw(_ c: CGContext, in r: CGRect, light: Bool = false, halo: Bool = false) {
        let k = min(r.width / 828, r.height / 476)
        let plates = CGMutablePath(), peaks = CGMutablePath(), water = CGMutablePath()
        for (x, y, w, h, q) in [(106.0, 412.0, 64.0, 200.0, 28.0), (194, 318, 88, 388, 34), (742, 318, 88, 388, 34), (854, 412, 64, 200, 28)] {
            plates.addRoundedRect(in: CGRect(x: x, y: y, width: w, height: h), cornerWidth: q, cornerHeight: q)
        }
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
        peaks.move(to: p(322, 486)); peaks.addLine(to: p(430, 320)); peaks.addQuadCurve(to: p(474, 320), control: p(452, 288))
        peaks.addLine(to: p(540, 420)); peaks.addLine(to: p(580, 362)); peaks.addQuadCurve(to: p(620, 362), control: p(600, 334)); peaks.addLine(to: p(702, 486)); peaks.closeSubpath()
        water.move(to: p(322, 538)); water.addLine(to: p(430, 704)); water.addQuadCurve(to: p(474, 704), control: p(452, 736))
        water.addLine(to: p(540, 604)); water.addLine(to: p(580, 662)); water.addQuadCurve(to: p(620, 662), control: p(600, 690)); water.addLine(to: p(702, 538)); water.closeSubpath()

        c.saveGState()
        c.translateBy(x: r.midX - 414 * k, y: r.midY - 238 * k); c.scaleBy(x: k, y: k); c.translateBy(x: -98, y: -274)
        c.setLineJoin(.round)
        if halo {
            c.saveGState()
            c.setShadow(offset: .zero, blur: 10, color: CGColor(gray: 0, alpha: 0.55))
            c.setStrokeColor(CGColor(red: 8 / 255, green: 10 / 255, blue: 13 / 255, alpha: 0.6)); c.setLineWidth(44)
            for s in [plates, peaks, water] { c.addPath(s); c.strokePath() }
            c.restoreGState()
        }
        fill(c, plates, 318, 706, light ? ("#232a78", "#12153f") : ("#ffffff", "#c9d4ff"), edge: false)
        fill(c, peaks, 300, 490, ("#ffd766", "#ff5f7a"), edge: true)
        fill(c, water, 530, 728, ("#5b8cff", "#3a4fd6"), edge: true)
        c.restoreGState()
    }
    private static func fill(_ c: CGContext, _ path: CGPath, _ y0: Double, _ y1: Double, _ colors: (String, String), edge: Bool) {
        guard let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [UIColor(hexRGB: colors.0).cgColor, UIColor(hexRGB: colors.1).cgColor] as CFArray, locations: [0, 1]) else { return }
        func paint(_ p: CGPath) {
            c.saveGState(); c.addPath(p); c.clip()
            c.drawLinearGradient(g, start: CGPoint(x: 0, y: y0), end: CGPoint(x: 0, y: y1), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            c.restoreGState()
        }
        paint(path)
        if edge { paint(path.copy(strokingWithWidth: 16, lineCap: .round, lineJoin: .round, miterLimit: 10)) }
    }
}

struct LogoView: View {
    @Environment(\.pal) private var pal
    var body: some View {
        Canvas { ctx, size in
            ctx.withCGContext { Logo.draw($0, in: CGRect(origin: .zero, size: size), light: pal.isLight) }
        }
        .aspectRatio(Logo.ratio, contentMode: .fit).accessibilityHidden(true)
    }
}
