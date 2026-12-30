// Cuenta: correo, contraseña y salir.
import GymTrackCore
import SwiftUI

struct AccountSettings: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = Store.shared
    private enum Ask: Identifiable { case password, leave, leavePending(Int); var id: String { String(describing: self) } }
    @State private var ask: Ask?
    @State private var busy = false
    @State private var note = ""
    @State private var bad = false

    var body: some View {
        AjustesGroup("Cuenta") {
            Text(store.session?.email ?? "—").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).textSelection(.enabled)
            Button("Cambiar contraseña") { ask = .password }.buttonStyle(.secondary).disabled(busy)
            Button { leave() } label: { if busy { ProgressView().controlSize(.small) } else { Text("Cerrar sesión") } }
                .buttonStyle(.danger).disabled(busy)
            if !note.isEmpty { Text(note).font(.footnote).foregroundStyle(bad ? pal.danger : pal.green).frame(maxWidth: .infinity).multilineTextAlignment(.center) }
        }
        .alert(title, isPresented: Binding(get: { ask != nil }, set: { if !$0 { ask = nil } }), presenting: ask) { a in
            switch a {
            case .password: Button("Enviar enlace") { sendLink() }; Button("Cancelar", role: .cancel) {}
            case .leave: Button("Cerrar sesión", role: .destructive) { signOut() }; Button("Cancelar", role: .cancel) {}
            case .leavePending: Button("Salir y perderlos", role: .destructive) { signOut() }; Button("Quedarme", role: .cancel) {}
            }
        } message: { a in Text(message(a)) }
    }

    private var title: String {
        switch ask { case .password: return "Cambiar contraseña"; case .leavePending: return "Hay cambios sin subir"; default: return "Cerrar sesión" }
    }
    private func message(_ a: Ask) -> String {
        switch a {
        case .password: return "Te mandamos un enlace a \(store.session?.email ?? "tu correo") para poner la contraseña nueva."
        case .leave: return "¿Seguro que querés cerrar sesión?\(running)"
        case .leavePending(let n):
            let w = store.pendingWorkouts.count
            let what = w > 0 ? (w == 1 ? "un entreno" : "\(w) entrenos") + (n > w ? " y otros cambios" : "") : (n == 1 ? "un cambio" : "\(n) cambios")
            return "No se pudo subir \(what). Si salís ahora se pierde. Mejor esperá a tener señal.\(running)"
        }
    }
    private var running: String {
        if WorkoutSession.shared.isActive { return " Además tenés un entreno en curso." }
        return RouteSession.shared.isOn ? " Además se está grabando una ruta." : ""
    }

    private func sendLink() {
        guard let email = store.session?.email, !email.isEmpty else { say("No hay sesión activa", bad: true); return }
        guard store.online else { say("Sin señal. Intentá de nuevo cuando tengas conexión.", bad: true); return }
        busy = true
        Task {
            do {
                if !Demo.on { try await SupabaseAPI.shared.recover(email: email) }
                say("Listo. Revisá tu correo (y la carpeta de spam) y abrí el enlace para poner la contraseña nueva.")
            } catch {
                let low = error.localizedDescription.lowercased()
                let often = (error as? APIError)?.status == 429 || low.contains("rate limit") || low.contains("seconds")
                say(often ? "Ya te mandamos un enlace hace poco. Esperá un minuto e intentá de nuevo." : "Error: \(error.localizedDescription)", bad: true)
            }
            busy = false
        }
    }
    // Antes de preguntar se intenta subir lo que falta.
    private func leave() {
        guard store.pendingCount > 0 else { ask = .leave; return }
        busy = true
        Task {
            await store.uploadPending()
            busy = false
            ask = store.pendingCount > 0 ? .leavePending(store.pendingCount) : .leave
        }
    }
    private func signOut() {
        guard !Demo.on else { return }
        busy = true
        Task {
            Router.shared.sheet = nil
            await store.signOut()
            busy = false
        }
    }
    private func say(_ t: String, bad: Bool = false) { note = t; self.bad = bad }
}
