import SwiftUI

struct LoginView: View {
    @EnvironmentObject private var store: Store
    @State private var email = ""
    @State private var password = ""
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "dumbbell.fill").font(.system(size: 54)).foregroundStyle(Theme.accent)
            Text("GymTrack").font(.largeTitle.bold())
            Text("Entrá con la misma cuenta de la web.").foregroundStyle(.secondary)

            VStack(spacing: 12) {
                TextField("Correo", text: $email)
                    .textContentType(.username)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Contraseña", text: $password)
                    .textContentType(.password)
            }
            .textFieldStyle(.roundedBorder)

            Button {
                Task { await signIn() }
            } label: {
                if busy { ProgressView() } else { Text("Entrar").frame(maxWidth: .infinity) }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(busy || email.isEmpty || password.isEmpty)

            Button("Olvidé mi contraseña") { Task { await reset() } }
                .font(.footnote)
                .disabled(busy || email.isEmpty)

            if let message {
                Text(message).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            Spacer()
        }
        .padding(24)
    }

    private func signIn() async {
        busy = true; message = nil
        defer { busy = false }
        do { try await store.signIn(email: email, password: password) }
        catch { message = error.localizedDescription }
    }

    private func reset() async {
        busy = true
        defer { busy = false }
        do {
            try await SupabaseAPI.shared.sendPasswordReset(email: email.trimmingCharacters(in: .whitespaces))
            message = "Te mandamos un correo para cambiar la contraseña."
        } catch {
            message = error.localizedDescription
        }
    }
}
