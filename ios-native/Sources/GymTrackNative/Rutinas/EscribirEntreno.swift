// "Escribir el entreno": un cuadro para ponerlo con palabras y pasarlo a la lista de la rutina.
// Lo lee RoutineText en el teléfono; el coach solo ayuda con lo que no quedó claro.
import GymTrackCore
import SwiftUI

struct WorkoutTextBox: View {
    @Environment(\.pal) private var pal
    private static let key = "gymtrack_entreno_texto"      // lo escrito no se pierde si se cierra la ventana
    static func forget() { UserDefaults.standard.removeObject(forKey: key) }
    let onWrite: () -> Void
    let onResult: (RoutineTextResult) -> Void
    init(onWrite: @escaping () -> Void, onResult: @escaping (RoutineTextResult) -> Void) { self.onWrite = onWrite; self.onResult = onResult }

    @AppStorage(WorkoutTextBox.key) private var text = ""
    @State private var open = false
    @State private var reading = false
    @State private var message = ""
    @FocusState private var writing: Bool

    var body: some View {
        VStack(spacing: 10) {
            Button { withAnimation { open.toggle(); message = "" }; if open { writing = true } else { Keyboard.close() } } label: {
                Label("Escribir el entreno", systemImage: "square.and.pencil")
            }
            .buttonStyle(.secondary).accessibilityHint(open ? "Cerrar el cuadro" : "Abrir un cuadro para escribirlo")
            if open {
                TextEditor(text: $text)
                    .font(.body).focused($writing).autocorrectionDisabled().scrollContentBackground(.hidden)
                    .padding(8).frame(height: 165)
                    .background(alignment: .topLeading) {
                        if text.isEmpty {
                            Text("5 rondas:\n10 burpees con salto\n15 wall balls 9 kg\ncorrer 400 m").foregroundStyle(pal.muted.opacity(0.7))
                                .padding(.horizontal, 13).padding(.vertical, 16).accessibilityHidden(true)
                        }
                    }
                    .background(pal.panel2, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(writing ? pal.accent : pal.line, lineWidth: 1))
                    .accessibilityLabel("El entreno, con tus palabras")
                    .onChange(of: writing) { _, on in if on { onWrite() } }
                    .onChange(of: text) { _, t in if t.count > 2000 { text = String(t.prefix(2000)) } }
                Button(action: read) {
                    if reading { HStack(spacing: 8) { ProgressView().tint(pal.onAccent); Text("Leyendo…") } } else { Text("Pasar a la rutina") }
                }
                .buttonStyle(.primary).disabled(reading)
            }
            if !message.isEmpty {
                Text(message).font(.footnote.weight(.semibold)).foregroundStyle(pal.orange).frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func read() {
        guard !reading else { return }
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { message = "Escribí el entreno primero."; writing = true; return }
        Keyboard.close(); message = ""; reading = true
        let store = Store.shared, aliases = store.settings["exerciseAliases"]
        let catalog = store.db.exercises.filter { !store.index.isArchived($0.id) }
            .map { RoutineText.Entry(name: $0.name, type: $0.type, mine: $0.isMine, also: aliases[String($0.id)].string) }
        let coach: (@Sendable (JSON) async throws -> String)?
        if store.online && !Demo.on { coach = { (body: JSON) async throws -> String in try await WorkoutTextBox.ask(body) } } else { coach = nil }
        Task {
            let r = await Self.result(words, catalog, coach)
            reading = false
            if r.items.isEmpty { message = "No encontré ejercicios ahí. Probá con uno por renglón: 10 burpees."; return }
            withAnimation { open = false }
            onResult(r)
        }
    }
    // Fuera de la pantalla: armar la lista para buscar tarda un poco.
    nonisolated private static func result(_ words: String, _ catalog: [RoutineText.Entry], _ coach: (@Sendable (JSON) async throws -> String)?) async -> RoutineTextResult {
        let work = Task.detached(priority: .userInitiated) { () async -> RoutineTextResult in
            await RoutineText.result(words, catalog: catalog, ask: coach)
        }
        return await work.value
    }
    // El coach, con 25 segundos como mucho.
    private static func ask(_ body: JSON) async throws -> String {
        try await withThrowingTaskGroup(of: String.self) { g in
            g.addTask { () async throws -> String in
                let r = try await SupabaseAPI.shared.invoke(function: "ai-chat", body: body)
                return r["reply"].string ?? ""
            }
            g.addTask { () async throws -> String in
                try await Task.sleep(nanoseconds: 25_000_000_000)
                throw APIError(message: "El coach tardó demasiado", status: nil)
            }
            defer { g.cancelAll() }
            return try await g.next() ?? ""
        }
    }
}

// Botón chico al final de una fila.
struct SmallButton: View {
    @Environment(\.pal) private var pal
    let title: String
    let action: () -> Void
    init(_ title: String, action: @escaping () -> Void) { self.title = title; self.action = action }
    var body: some View {
        Button(action: action) {
            Text(title).font(.footnote.bold()).foregroundStyle(pal.accent).padding(.horizontal, 12).frame(minHeight: 32)
                .overlay(Capsule().stroke(pal.accent.opacity(0.6), lineWidth: 1))
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
