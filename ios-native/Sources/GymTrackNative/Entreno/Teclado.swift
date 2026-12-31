// El teclado en el entreno: cuánto tapa, y subir lo que se está escribiendo
// para que no quede debajo. (La pantalla principal no se mueve con el teclado.)
import SwiftUI
import UIKit

@MainActor
final class KeyboardWatch: ObservableObject {
    static let shared = KeyboardWatch()
    @Published private(set) var height: CGFloat = 0
    private init() {
        let c = NotificationCenter.default
        c.addObserver(forName: UIResponder.keyboardWillChangeFrameNotification, object: nil, queue: .main) { n in
            let f = (n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue ?? .zero
            Task { @MainActor in KeyboardWatch.shared.set(max(0, UIScreen.main.bounds.height - f.minY)) }
        }
        c.addObserver(forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in KeyboardWatch.shared.set(0) }
        }
    }
    private func set(_ h: CGFloat) {
        guard h != height else { return }
        withAnimation(.easeOut(duration: 0.25)) { height = h }
        if h > 0 { reveal() }
    }
    // Lista del panel: correrla hasta que el campo se vea.
    func reveal() {
        Task {
            try? await Task.sleep(nanoseconds: 320_000_000)
            guard height > 0, Router.shared.panelUp, let field = UIResponder.focused as? UIView, let window = field.window else { return }
            var v: UIView? = field.superview
            while let x = v, !(x is UIScrollView) || x is UITextView { v = x.superview }
            guard let scroll = v as? UIScrollView else { return }
            let bottom = field.convert(field.bounds, to: window).maxY + 28, limit = window.bounds.height - height
            let top = max(0, scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height)
            if bottom > limit { scroll.setContentOffset(CGPoint(x: 0, y: min(top, scroll.contentOffset.y + bottom - limit)), animated: true) }
        }
    }
}

extension UIResponder {
    private static weak var found: UIResponder?
    // El campo donde se está escribiendo.
    @MainActor static var focused: UIResponder? {
        found = nil
        UIApplication.shared.sendAction(#selector(reportFocus), to: nil, from: nil, for: nil)
        return found
    }
    @objc private func reportFocus() { UIResponder.found = self }
}
