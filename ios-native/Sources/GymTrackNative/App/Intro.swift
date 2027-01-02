// La animación al abrir: la silueta se arma pieza por pieza, brillando, y
// después aparece lo demás alrededor. Igual que la web (js/core/splash.js).
// También al volver después de un buen rato, si no hay nada en curso: iOS deja
// la app abierta por horas y si no casi nunca se vería.
import Foundation
import GymTrackCore
import SwiftUI
import UIKit

@MainActor
final class Intro: ObservableObject {
    static let shared = Intro()
    @Published private(set) var build: Double        // 0 sin piezas → 1 armada
    @Published private(set) var ui: Double           // lo demás: barra, datos, panel
    @Published private(set) var playing: Bool
    private var leftAt: Date?
    private var turn = 0                             // un toque o abrir otra vez cancela la anterior

    private static var wanted: Bool {
        if Demo.on, ProcessInfo.processInfo.environment["GYMTRACK_INTRO"] != "1" { return false }
        return !UIAccessibility.isReduceMotionEnabled
    }
    private static var free: Bool {
        let r = Router.shared
        return r.sheet == nil && r.full == nil && r.section == .inicio && !WorkoutSession.shared.isActive && !RouteSession.shared.isOn
    }

    private init() {
        let on = Self.wanted
        build = on ? 0 : 1; ui = on ? 0 : 1; playing = on
        let c = NotificationCenter.default
        _ = c.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.leftAt = Date() }
        }
        _ = c.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let at = self.leftAt, Date().timeIntervalSince(at) > 600, Self.free, !Router.shared.panelUp, Store.shared.session != nil else { return }
                Task { await self.play() }
            }
        }
    }

    // Vuelve cuando terminó.
    func play() async {
        guard Self.wanted, Self.free else { end(); return }
        turn += 1
        let mine = turn
        build = 0; ui = 0; playing = true
        // Que la pantalla ya esté a la vista: lo primero que dibuja iOS al abrir se salta cuadros.
        for _ in 0..<30 where UIApplication.shared.applicationState != .active { try? await Task.sleep(nanoseconds: 50_000_000) }
        // En la prueba espera más: el iPhone simulado avisa que abrió cuando la animación ya pasó.
        try? await Task.sleep(nanoseconds: Demo.on ? 6_000_000_000 : 150_000_000)
        guard mine == turn, playing else { return }
        withAnimation(.linear(duration: IntroMotion.total)) { build = 1 }
        try? await Task.sleep(nanoseconds: UInt64(IntroMotion.uiAt * 1_000_000_000))
        guard mine == turn, playing else { return }
        withAnimation(.easeOut(duration: 0.42)) { ui = 1 }
        try? await Task.sleep(nanoseconds: 550_000_000)
        guard mine == turn else { return }
        playing = false
    }
    func skip() { turn += 1; withAnimation(.easeOut(duration: 0.2)) { end() } }
    private func end() {
        if build != 1 { build = 1 }
        if ui != 1 { ui = 1 }
        if playing { playing = false }
    }
}
