// La silueta que se arma al abrir la app: mismos tiempos que js/core/splash.js.
import Foundation

public enum IntroMotion {
    public static let spread = 0.62          // s: reparto de los arranques, del tronco hacia afuera
    public static let each = 0.52            // s: lo que tarda cada pieza en llegar
    public static let total = spread + each
    public static let uiAt = 0.7             // cuándo empieza a aparecer lo demás

    // Cuánto llegó una pieza (0...1). build: 0 al empezar … 1 armada; far: 0 el tronco … 1 lo más lejano.
    public static func piece(_ build: Double, far: Double) -> Double {
        guard build < 1 else { return 1 }
        let t = (build * total - max(0, min(1, far)) * spread) / each
        return t <= 0 ? 0 : t >= 1 ? 1 : 1 - pow(1 - t, 3)
    }
}
