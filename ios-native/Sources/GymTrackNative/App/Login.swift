// Entrar, crear cuenta y recuperar la contraseña.
import GymTrackCore
import SwiftUI

struct LoginView: View {
    @Environment(\.pal) private var pal
    @State private var creating = false
    @State private var email = ""
    @State private var password = ""
    @State private var message = ""
    @State private var busy = false
    @FocusState private var field: Int?

    var body: some View {
        ZStack {
            pal.bg.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 16) {
                    LogoView().frame(width: 150).padding(.top, 60)
                    HStack(spacing: 0) { Text("GYM"); Text("TRACK").foregroundStyle(pal.accent) }
                        .font(.system(size: 34, weight: .black))
                    Text(creating ? "Crear cuenta" : "Iniciar sesión").font(.title3.bold()).padding(.bottom, 8)
                    TextField("Correo", text: $email)
                        .keyboardType(.emailAddress).textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .focused($field, equals: 0).submitLabel(.next).onSubmit { field = 1 }.box()
                    SecureField("Contraseña", text: $password)
                        .textContentType(creating ? .newPassword : .password)
                        .focused($field, equals: 1).submitLabel(.go).onSubmit(submit).box()
                    if !message.isEmpty { Text(message).font(.subheadline).foregroundStyle(pal.muted).multilineTextAlignment(.center) }
                    Button(action: submit) { if busy { ProgressView() } else { Text(creating ? "Crear cuenta" : "Iniciar sesión") } }
                        .buttonStyle(.primary).disabled(busy || email.isEmpty || password.isEmpty)
                    Button(creating ? "¿Ya tenés cuenta? Iniciar sesión" : "¿No tenés cuenta? Crear cuenta") { creating.toggle(); message = "" }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(pal.accent).padding(.top, 6)
                    if !creating { Button("Olvidé mi contraseña", action: forgot).font(.subheadline).foregroundStyle(pal.muted) }
                }
                .padding(.horizontal, 26).frame(maxWidth: 460).frame(maxWidth: .infinity)
            }
            .closesKeyboard()
        }
    }

    private func submit() {
        guard !busy, !email.isEmpty, !password.isEmpty else { return }
        run {
            if creating {
                try await SupabaseAPI.shared.signUp(email: email.trimmingCharacters(in: .whitespaces), password: password)
                message = "Revisá tu correo para confirmar la cuenta y después iniciá sesión."
                creating = false
            } else {
                try await Store.shared.signIn(email: email, password: password)
            }
        }
    }
    private func forgot() {
        guard email.contains("@") else { message = "Escribí tu correo primero."; field = 0; return }
        run {
            try await SupabaseAPI.shared.recover(email: email.trimmingCharacters(in: .whitespaces))
            message = "Te enviamos un correo para cambiar tu contraseña."
        }
    }
    private func run(_ work: @escaping () async throws -> Void) {
        busy = true; message = ""
        Task {
            do { try await work() } catch { message = error.localizedDescription }
            busy = false
        }
    }
}
