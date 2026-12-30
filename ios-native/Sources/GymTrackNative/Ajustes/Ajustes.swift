// Ajustes. Se guardan en la cuenta con las mismas claves que la web, y todo
// cambia al instante también detrás de la ventana.
import GymTrackCore
import SwiftUI
import UIKit

struct AjustesSheet: View {
    var body: some View {
        ScrollViewReader { proxy in
            SheetPage("Ajustes") {
                VStack(alignment: .leading, spacing: 22) {
                    ThemeSettings()
                    ColorSettings()
                    BodySettings()
                    TrainingSettings()

                    // ===== LUGAR: Salud (parte de Comida). Interruptor de HealthFood.shared.enabled =====
                    // ===== LUGAR: Rutas (kilómetros, fuera de ruta, mapas descargados...) =====

                    SyncSettings().id("datos")
                    HelpSettings()
                    AccountSettings().id("cuenta")
                }
                .padding(.top, 4)
            }
            .task { await demo(proxy) }
        }
    }
    // Estados para las fotos de prueba.
    private func demo(_ proxy: ScrollViewProxy) async {
        guard Demo.on, Demo.screen.hasPrefix("ajustes-") else { return }
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        switch Demo.screen {
        case "ajustes-medio": proxy.scrollTo("datos", anchor: .bottom)
        case "ajustes-abajo": proxy.scrollTo("cuenta", anchor: .bottom)
        case "ajustes-claro": ThemeChoice.set("light")
        case "ajustes-auto": ThemeChoice.set("auto")
        default: break
        }
    }
}

// ---------- Tema ----------
@MainActor enum ThemeChoice {
    static func set(_ theme: String) {
        Store.shared.setSettings { $0["theme"] = .string(theme) }
        if theme == "auto" { followSystem() }
    }
    // Al volver a Auto, las ventanas abiertas se quedaban con el tema anterior.
    private static func followSystem() {
        Task {
            for wait in [50, 400] {
                try? await Task.sleep(nanoseconds: UInt64(wait) * 1_000_000)
                guard Store.shared.settings.theme == "auto" else { return }
                for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
                    for window in scene.windows {
                        window.overrideUserInterfaceStyle = .unspecified
                        var top = window.rootViewController
                        while let vc = top { vc.overrideUserInterfaceStyle = .unspecified; top = vc.presentedViewController }
                    }
                }
            }
        }
    }
}

private struct ThemeSettings: View {
    @ObservedObject private var store = Store.shared
    private let options: [(id: String, name: String)] = [("dark", "Oscuro"), ("light", "Claro"), ("auto", "Auto"), ("black", "Full black")]
    var body: some View {
        AjustesGroup("Tema") {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(options, id: \.id) { o in ThemeButton(id: o.id, name: o.name, on: store.settings.theme == o.id) }
            }
        }
    }
}
private struct ThemeButton: View {
    @Environment(\.pal) private var pal
    let id: String, name: String
    let on: Bool
    var body: some View {
        Button { Haptics.tap(); ThemeChoice.set(id) } label: {
            HStack(spacing: 8) {
                swatch.frame(width: 20, height: 20).overlay(Circle().stroke(pal.text.opacity(0.35), lineWidth: 1))
                Text(name).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(on ? pal.accent.opacity(0.2) : pal.text.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(on ? pal.accent : .clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
    @ViewBuilder private var swatch: some View {
        let light = Color(hex: "#f2f4f7"), dark = Color(hex: "#12161b")
        switch id {
        case "light": Circle().fill(light)
        case "dark": Circle().fill(dark)
        case "black": Circle().fill(.black)
        default:
            Circle().fill(LinearGradient(stops: [.init(color: light, location: 0.5), .init(color: dark, location: 0.5)], startPoint: .topLeading, endPoint: .bottomTrailing))
        }
    }
}

// ---------- Color ----------
private struct ColorSettings: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = Store.shared
    @State private var draft: String?       // mientras se mueve el dedo en el selector
    @State private var saving: Task<Void, Never>?
    var body: some View {
        AjustesGroup("Color") {
            AccentTiles()
            AjustesLine().padding(.top, 4)
            ColorPicker(selection: custom, supportsOpacity: false) {
                AjustesLabel(title: "Otro color", note: (draft ?? store.settings.accent).uppercased())
            }
            .frame(minHeight: 44)
        }
    }
    private var custom: Binding<Color> {
        Binding(get: { Color(hex: draft ?? store.settings.accent) }, set: { c in
            let hex = ColorSettings.hex(c)
            guard hex != (draft ?? store.settings.accent) else { return }
            draft = hex
            saving?.cancel()
            // El selector avisa muchas veces por segundo: se guarda al frenar.
            saving = Task {
                try? await Task.sleep(nanoseconds: 200_000_000)
                guard !Task.isCancelled else { return }
                store.setSettings { $0["accent"] = .string(hex) }
                draft = nil
            }
        })
    }
    private static func hex(_ c: Color) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(c).getRed(&r, green: &g, blue: &b, alpha: &a)
        return RGB(Double(r) * 255, Double(g) * 255, Double(b) * 255).hex
    }
}

// ---------- Cuerpo, unidades y metas ----------
private struct BodySettings: View {
    @ObservedObject private var store = Store.shared
    @State private var goals = false
    private let groups: [(String, String)] = [("chest", "Pecho"), ("back", "Espalda"), ("legs", "Piernas"), ("shoulders", "Hombros"), ("core", "Core"), ("arms", "Brazos")]

    var body: some View {
        AjustesGroup("Cuerpo, unidades y metas") {
            AjustesLabel(title: "Silueta", note: "Es el mismo dato que Sexo en tu Perfil")
            Segments(options: [("m", "Hombre"), ("f", "Mujer")], selection: sex)
            AjustesLine()
            AjustesLabel(title: "Peso en", note: "Los datos se guardan siempre en kg")
            Segments(options: [("kg", "kg"), ("lb", "lb")], selection: Binding(get: { store.settings.units }, set: { u in store.setSettings { $0["units"] = .string(u) } }))
            AjustesLine()
            AjustesStepper(title: "Entrenos por semana", value: store.settings.weeklySessionGoal, range: 1...14) { n in
                store.setSettings { $0["weeklySessionGoal"] = JSON(n) }
            }
            AjustesLine()
            DisclosureGroup(isExpanded: $goals) {
                ForEach(groups, id: \.0) { key, name in
                    AjustesStepper(title: name, value: Int(store.settings.trainingGoals[key] ?? 0), range: 0...30) { n in
                        store.setSettings { $0["trainingGoals"][key] = JSON(n) }
                    }
                }
            } label: {
                AjustesLabel(title: "Series por semana de cada grupo", note: "Tu meta para cada grupo muscular").frame(minHeight: 44).multilineTextAlignment(.leading)
            }
        }
    }
    // El sexo del perfil decide la silueta, igual que en la web.
    private var sex: Binding<String> {
        Binding(get: {
            let s = store.db.profile.sex ?? ""
            return s.isEmpty ? (store.settings["silhouette"].string == "female" ? "f" : "m") : s
        }, set: { v in
            var p = store.db.profile
            p.sex = v
            store.saveProfile(p)
            store.setSettings { $0["silhouette"] = v == "f" ? "female" : "male" }
        })
    }
}

// ---------- Durante el entreno ----------
private struct TrainingSettings: View {
    @ObservedObject private var store = Store.shared
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @State private var allowed: Bool?

    var body: some View {
        AjustesGroup("Durante el entreno") {
            AjustesStepper(title: "Descanso", note: "Para los ejercicios sin un descanso propio", value: rest, range: 15...600, step: 15,
                           text: { String(format: "%d:%02d", $0 / 60, $0 % 60) }) { n in store.setSettings { $0["restDefault"] = JSON(n) } }
            AjustesLine()
            AjustesSwitch(title: "Mantener pantalla encendida", key: "keepAwake", initial: false)
            AjustesLine()
            AjustesSwitch(title: "Avisos de voz", note: "Al terminar el descanso dice \"Descanso terminado\". Apagado: pitidos. No pausa tu música", key: "voiceCues", initial: true) { on in
                if on { CueAudio.shared.speak("Descanso terminado", language: "es-ES", rate: 1.05) }
                else { CueAudio.shared.playTones([.init(delay: 0, frequency: 880, length: 0.18), .init(delay: 0.25, frequency: 880, length: 0.18), .init(delay: 0.5, frequency: 1320, length: 0.18)], volume: 0.35) }
            }
            AjustesLine()
            AjustesSwitch(title: "Entreno en la pantalla bloqueada", note: "El ejercicio, el descanso y sus botones, sin abrir la app", key: "activeNotice", initial: true)
            if let allowed, !allowed {
                AjustesLine()
                AjustesLabel(title: "Los avisos están apagados", note: "Sin permiso, el iPhone no te avisa cuando termina el descanso con la pantalla bloqueada")
                Button("Permitir avisos", action: allow).buttonStyle(.secondary)
            }
        }
        .task(id: phase) { allowed = await Notices.shared.allowed() }
    }
    private var rest: Int { let v = store.settings["restDefault"].int ?? 90; return v > 0 ? v : 90 }
    private func allow() {
        Task {
            let ok = await Notices.shared.askPermission()
            allowed = ok
            // Si ya dijo que no una vez, solo se cambia en los Ajustes del iPhone.
            if !ok, let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
        }
    }
}

// ---------- Datos ----------
private struct SyncSettings: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = Store.shared
    var body: some View {
        AjustesGroup("Tus datos") {
            AjustesLabel(title: state, note: last)
            ForEach(store.pendingWorkouts.filter { $0.lastError != nil }) { w in
                Text("\(w.name): \(w.lastError ?? "")").font(.caption).foregroundStyle(pal.danger)
            }
            if store.online, let e = store.lastError { Text(e).font(.caption).foregroundStyle(pal.danger) }
            Button { Task { await store.refresh() } } label: {
                if store.loading { ProgressView().controlSize(.small) } else { Label("Actualizar ahora", systemImage: "arrow.clockwise") }
            }
            .buttonStyle(.secondary).disabled(store.loading || !store.online)
        }
    }
    private var state: String {
        let n = store.pendingCount
        if n > 0 { return n == 1 ? "Falta subir 1 cambio" : "Faltan subir \(n) cambios" }
        return "Todo guardado en tu cuenta"
    }
    private var last: String {
        let when = store.lastSync.map { "Última actualización: \(Dates.ago($0)), \(Dates.hour($0))" } ?? "Todavía no se actualizó"
        if store.online { return when }
        return "Sin señal. Lo que hagas queda en el teléfono y sube solo cuando vuelva. \(when)"
    }
}

// ---------- Ayuda ----------
private struct HelpSettings: View {
    var body: some View {
        AjustesGroup("Ayuda") {
            AjustesLabel(title: "Tutorial", note: "Te muestra dónde está cada cosa, con voz")
            Button("Ver tutorial") { TourGate.shared.replay() }.buttonStyle(.secondary)
        }
    }
}
