// Coach: chat con la función "ai-chat" de Supabase, la misma de la web.
import GymTrackCore
import SwiftUI

struct CoachSheet: View {
    var body: some View {
        CoachBody().themed()
            .presentationDetents([.large]).presentationDragIndicator(.visible).presentationCornerRadius(26)
    }
}

// La conversación. Queda guardada en el teléfono, aparte para cada cuenta.
@MainActor
final class CoachChat: ObservableObject {
    static let shared = CoachChat()
    @Published private(set) var messages: [CoachMessage] = []
    @Published private(set) var waiting: CoachMessage?       // enviado, sin respuesta todavía
    @Published private(set) var problem = ""
    @Published private(set) var sending = false
    private var user = ""
    private let store = Store.shared

    private static func file(_ user: String) -> String { "coach-\(user).json" }
    func open() {
        let id = store.userId ?? ""
        guard id != user else { return }
        user = id
        waiting = nil; problem = ""
        messages = Demo.on ? Self.sample : Disk.read([CoachMessage].self, Self.file(id)) ?? []
        if Demo.on, Demo.screen == "coach-error" {
            waiting = CoachMessage(role: "user", text: "¿Cuánto descanso entre series?")
            problem = CoachText.error(status: 500, message: "Falta el secreto GEMINI_API_KEY en Supabase")
        }
    }
    func clear() {
        guard !sending else { return }
        messages = []; waiting = nil; problem = ""
        if !Demo.on { Disk.remove(Self.file(user)) }
    }
    func send(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sending, !clean.isEmpty else { return }
        ask(CoachMessage(role: "user", text: clean))
    }
    func retry() { if let w = waiting, !sending { ask(w) } }

    // La pregunta entra al historial recién cuando hay respuesta: así un error
    // no deja la conversación a medias.
    private func ask(_ m: CoachMessage) {
        waiting = m; problem = ""
        guard store.online else { problem = "No hay internet. Probá de nuevo cuando tengas señal."; return }
        sending = true
        let owner = user
        Task {
            var reply: String?, failure = ""
            do {
                let context = [CoachText.today(messages), CoachText.context(store.db), CoachText.rules].filter { !$0.isEmpty }.joined(separator: "\n")
                let body = CoachText.body(messages + [m], context: context)
                if Demo.on { throw APIError(message: "Falta el secreto GEMINI_API_KEY en Supabase", status: 500) }
                let r = try await SupabaseAPI.shared.invoke(function: "ai-chat", body: body)
                reply = r["reply"].string ?? "(sin respuesta)"
            } catch {
                failure = CoachText.error(status: (error as? APIError)?.status, message: error.localizedDescription)
            }
            sending = false
            guard owner == user else { return }              // cambió la cuenta mientras tanto
            if let reply {
                messages.append(contentsOf: [m, CoachMessage(role: "assistant", text: reply)])
                messages = Array(messages.suffix(100))
                waiting = nil
                if !Demo.on { Disk.write(messages, Self.file(owner)) }
            } else { problem = failure }
        }
    }

    private static let sample = [
        CoachMessage(role: "user", text: "¿Cómo voy con el press de banca?"),
        CoachMessage(role: "assistant", text: "Vas bien: pasaste de 57,5 a 72,5 kg en 4 meses.\n\n**Para la próxima**\n* 4 series de 6 a 8 con 72,5 kg\n* Descansá 2 a 3 minutos\n* Si hacés 8 en todas, subí a 75 kg"),
    ]
}

private struct CoachBody: View {
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var chat = CoachChat.shared
    @State private var text = ""
    @State private var askClear = false
    @FocusState private var writing: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            conversation
            bar
        }
        .background(pal.bg.ignoresSafeArea())
        .onAppear { chat.open() }
        .alert("Borrar la conversación", isPresented: $askClear) {
            Button("Borrar", role: .destructive) { chat.clear() }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("Se borra de este teléfono y no se puede recuperar.") }
    }

    private var header: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Coach").font(.title2.bold())
                Text("Tu asistente de entrenamiento").font(.footnote).foregroundStyle(pal.muted)
            }
            Spacer()
            if !chat.messages.isEmpty {
                Button { askClear = true } label: { circle("trash") }.buttonStyle(.plain).disabled(chat.sending).accessibilityLabel("Borrar la conversación")
            }
            Button { dismiss() } label: { circle("xmark") }.buttonStyle(.plain).accessibilityLabel("Cerrar")
        }
        .padding(.horizontal, 18).padding(.top, 22).padding(.bottom, 10)
    }
    private func circle(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.subheadline.bold()).frame(width: 36, height: 36).background(pal.panel2, in: Circle())
            .frame(width: 44, height: 44).contentShape(Rectangle())
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Bubble(text: "Hola, soy tu coach. Contame cómo entrenaste hoy o preguntame lo que quieras sobre tu plan.", mine: false)
                    ForEach(chat.messages) { m in Bubble(text: m.text, mine: m.isUser) }
                    if let w = chat.waiting { Bubble(text: w.text, mine: true) }
                    if chat.sending { thinking }
                    if !chat.problem.isEmpty { problem }
                    if chat.messages.isEmpty && chat.waiting == nil { ideas }
                    Color.clear.frame(height: 1).id("fin")
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .defaultScrollAnchor(chat.messages.isEmpty ? .top : .bottom)
            .closesKeyboard()
            .onChange(of: chat.messages.count) { _, _ in toEnd(proxy) }
            .onChange(of: chat.sending) { _, _ in toEnd(proxy) }
            .onChange(of: writing) { _, on in if on { toEnd(proxy, after: 0.35) } }
        }
    }
    private func toEnd(_ proxy: ScrollViewProxy, after wait: Double = 0.05) {
        Task {
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("fin", anchor: .bottom) }
        }
    }
    private var thinking: some View {
        HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Pensando…").font(.subheadline).foregroundStyle(pal.muted) }
            .padding(.horizontal, 6).padding(.vertical, 6)
    }
    private var problem: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(chat.problem, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(pal.danger)
                .fixedSize(horizontal: false, vertical: true)
            Button("Reintentar") { chat.retry() }.buttonStyle(SecondaryButton(wide: false))
        }
        .padding(.vertical, 4)
    }
    // Ideas para empezar: solo escriben la pregunta, no la mandan.
    private var ideas: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(["¿Qué me conviene entrenar hoy?", "¿Qué músculo tengo más atrasado?", "¿Cuánto descanso entre series?"], id: \.self) { q in
                Button { text = q; writing = true } label: { Text(q).frame(maxWidth: .infinity, alignment: .leading) }.buttonStyle(.secondary)
            }
            Text("Para responder ve tu perfil, tus rutinas, tus últimos pesos y tus últimos 5 entrenos. No es un médico.")
                .font(.caption).foregroundStyle(pal.muted).padding(.top, 2)
        }
        .padding(.top, 10)
    }

    private var bar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Escribí un mensaje…", text: $text, axis: .vertical).lineLimit(1...5).focused($writing).box()
            Button { chat.send(text); if chat.waiting != nil { text = "" } } label: {
                Image(systemName: "arrow.up").font(.headline).foregroundStyle(pal.onAccent)
                    .frame(width: 46, height: 46).background(pal.accent.opacity(ready ? 1 : 0.35), in: Circle()).contentShape(Circle())
            }
            .buttonStyle(.plain).disabled(!ready).accessibilityLabel("Enviar")
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(pal.panel.opacity(0.9).ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(pal.line).frame(height: 1) }
    }
    private var ready: Bool { !chat.sending && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

private struct Bubble: View {
    @Environment(\.pal) private var pal
    let text: String, mine: Bool
    var body: some View {
        content.font(.subheadline).textSelection(.enabled)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .foregroundStyle(mine ? pal.onAccent : pal.text)
            .background(mine ? pal.accent : pal.panel2, in: RoundedRectangle(cornerRadius: 18))
            .frame(maxWidth: 520, alignment: mine ? .trailing : .leading)
            .padding(mine ? .leading : .trailing, 40)
            .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
    }
    // Las respuestas traen **negritas** y listas.
    private var content: Text {
        guard !mine, let a = try? AttributedString(markdown: CoachText.tidy(text), options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else { return Text(text) }
        return Text(a)
    }
}
