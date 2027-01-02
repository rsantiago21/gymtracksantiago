// De una frase de la app a los pedazos grabados que la dicen: los más largos que haya
// ("aguanta", "kilómetro 3", "5 minutos", "42 segundos", los ejercicios) y un número
// suelto, con sus partes. Igual que js/core/voice-pieces.js: si cambia una, cambia la otra.
import Foundation

public enum VoicePieces {
    static let maxWords = 12

    public static func key(_ text: String) -> String {
        var s = text.lowercased().replacingOccurrences(of: #"\([^)]*\)"#, with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(\d)[.,](?=\d)"#, with: "$1_", options: .regularExpression)     // 1,5 sigue siendo un número
        s = s.replacingOccurrences(of: #"[^\p{L}\p{N}_]+"#, with: " ", options: .regularExpression)
        return s.replacingOccurrences(of: "_", with: ",").trimmingCharacters(in: .whitespaces)
    }

    // 437 → 400 37 · 1,05 → 1 coma 0 5
    static func number(_ word: String) -> [String]? {
        let p = word.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        guard p.count <= 2, p.allSatisfy({ !$0.isEmpty && $0.allSatisfy { ("0"..."9").contains($0) } }), p[0].count <= 3, let n = Int(p[0]) else { return nil }
        var out = n <= 100 ? [String(n)] : [n < 200 ? "ciento" : String(n - n % 100)] + (n % 100 > 0 ? [String(n % 100)] : [])
        if p.count == 2 {
            guard p[1].count <= 2, let d = Int(p[1]) else { return nil }
            out.append("coma")
            out += p[1].hasPrefix("0") ? p[1].map { String($0) } : [String(d)]
        }
        return out
    }

    private static func build(_ text: String, _ has: (String) -> Bool) -> [String]? {
        let k = key(text)
        if k.isEmpty { return nil }
        if has(k) { return [k] }
        let w = k.split(separator: " ").map(String.init)
        var out: [String] = [], i = 0
        next: while i < w.count {
            var n = min(maxWords, w.count - i)
            while n > 0 {
                let piece = w[i..<(i + n)].joined(separator: " ")
                if has(piece) { out.append(piece); i += n; continue next }
                n -= 1
            }
            guard let parts = number(w[i]), parts.allSatisfy(has) else { return nil }
            out += parts; i += 1
        }
        return out
    }

    // Un ejercicio que creó la persona no está grabado: se dice lo de antes de los dos
    // puntos ("Descanso terminado. Siguiente serie").
    public static func of(_ text: String, has: (String) -> Bool) -> [String]? {
        if let whole = build(text, has) { return whole }
        guard let colon = text.range(of: ": "), colon.lowerBound > text.startIndex else { return nil }
        return build(String(text[..<colon.lowerBound]), has)
    }
}
