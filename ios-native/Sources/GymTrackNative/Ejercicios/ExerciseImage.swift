// Dibujo de un ejercicio: alterna la posición inicial y la final.
import GymTrackCore
import SwiftUI
import UIKit

struct ExerciseImage: View {
    @Environment(\.pal) private var pal
    let guide: ExerciseGuide?
    var animated = true
    @State private var second = false
    private static let cache = NSCache<NSString, UIImage>()
    static func image(_ guide: ExerciseGuide, _ n: Int) -> UIImage? {
        let key = "ejercicios/\(guide.img)/\(n)"
        if let i = cache.object(forKey: key as NSString) { return i }
        guard !guide.img.isEmpty, let url = Bundle.main.url(forResource: key, withExtension: "jpg"), let i = UIImage(contentsOfFile: url.path) else { return nil }
        cache.setObject(i, forKey: key as NSString)
        return i
    }
    var body: some View {
        if let guide, let a = Self.image(guide, 0) {
            ZStack {
                Image(uiImage: a).resizable().scaledToFit()
                if animated, let b = Self.image(guide, 1) { Image(uiImage: b).resizable().scaledToFit().opacity(second ? 1 : 0) }
            }
            .background(.white)
            .task {
                while animated && !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 1_100_000_000)
                    withAnimation(.easeInOut(duration: 0.25)) { second.toggle() }
                }
            }
            .accessibilityHidden(true)
        } else {
            ZStack { pal.panel2; Image(systemName: "dumbbell").foregroundStyle(pal.muted) }.accessibilityHidden(true)
        }
    }
}
