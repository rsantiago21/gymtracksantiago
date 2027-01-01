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
        messages = Demo.on ? (Demo.screen == "coach-meta" ? Self.goalSample : Self.sample) : Disk.read([CoachMessage].self, Self.file(id)) ?? []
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
                let context = [CoachText.today(messages), CoachText.context(store.db, settings: store.settings, food: FoodStore.shared.log), CoachText.rules].filter { !$0.isEmpty }.joined(separator: "\n")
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
                // Si propone una meta de comida, el renglón para la app no se muestra: va la tarjeta.
                let said = CoachGoal.read(reply, messages + [m])
                var answer = CoachMessage(role: "assistant", text: said.text.isEmpty ? "Te propongo este cambio:" : said.text)
                answer.goal = said.goal
                messages.append(contentsOf: [m, answer])
                messages = Array(messages.suffix(100))
                waiting = nil
                if !Demo.on { Disk.write(messages, Self.file(owner)) }
            } else { problem = failure }
        }
    }

    private static var goalSample: [CoachMessage] {
        var m = CoachMessage(role: "assistant", text: "Dale: 15 días de corte con 750 kcal menos por día. Tocá Aplicar y la app lo pone.")
        m.goal = GoalProposal(goal: .cut, deficit: 750, days: 15)
        return [CoachMessage(role: "user", text: "¿Podés poner el déficit por 15 días?"), m]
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
                    ForEach(chat.messages) { m in
                        Bubble(text: m.text, mine: m.isUser)
                        // Solo la última propuesta: las de antes ya no valen.
                        if let g = m.goal, m.id == chat.messages.last(where: { $0.goal != nil })?.id { GoalCard(proposal: g) }
                    }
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
            Text("Para responder ve tu perfil, tus rutinas, tus últimos pesos, tus últimos 5 entrenos y tus calorías de hoy. No es un médico.")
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

// Lo que propone para la meta de comida. Los números son los de la app, no los del coach.
// Nada cambia hasta tocar "Aplicar", y se puede deshacer.
private struct GoalCard: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = FoodStore.shared
    @ObservedObject private var app = Store.shared
    let proposal: GoalProposal
    @State private var before: (targets: Food.TargetSettings, goals: Food.Goals)?
    @State private var showGoals = false

    var body: some View {
        let next = Food.proposed(proposal, store.log, db: app.db), t = Food.computeTargets(store.log, db: app.db, settings: next)
        Card {
            if !t.ok {
                title("Cambiar tu meta de comida")
                text("Para calcularla falta: \(t.missing.joined(separator: ", ")).")
                Button("Completar mis datos") { showGoals = true }.buttonStyle(.primary)
            } else if t.goal == .cut && t.limit <= 0 {
                title("Meta de comida")
                text("Con tus datos la app no pone un déficit. Hablalo con un profesional de salud.")
            } else if applied {
                let now = store.targets
                Label("Meta aplicada", systemImage: "checkmark").font(.headline).foregroundStyle(pal.accent)
                text("\(num(now.kcal)) kcal y \(num(now.protein)) g de proteína al día. \(Food.cutText(now))")
                if before != nil { Button("Deshacer", action: undo).buttonStyle(.secondary) }
            } else {
                title("\(num(t.kcal)) kcal · \(num(t.protein)) g proteína al día")
                text(detail(t))
                Button("Aplicar") { apply(next) }.buttonStyle(.primary)
                Text("Es una estimación, no una indicación médica.").font(.caption).foregroundStyle(pal.muted)
            }
            if let e = store.error { Text(e).font(.footnote).foregroundStyle(pal.danger) }
        }
        .padding(.trailing, 40)
        .sheet(isPresented: $showGoals) { FoodGoalsSheet() }
    }
    private func num(_ v: Double) -> String { Food.big(v, max: 0) }
    private func title(_ s: String) -> some View { Text(s).font(.headline).fixedSize(horizontal: false, vertical: true) }
    private func text(_ s: String) -> some View { Text(s).font(.subheadline).foregroundStyle(pal.muted).fixedSize(horizontal: false, vertical: true) }
    private func detail(_ t: Food.Targets) -> String {
        let cut = Food.cutText(t)
        return (cut.isEmpty ? "Objetivo: \(t.goal.label)." : cut)
            + ((t.deficit.map { $0 < proposal.deficit } ?? false) ? " Es lo más que permite la app." : "")
            + (t.floored ? " Subida a tu gasto en reposo para no bajar de ahí." : "")
    }
    // La propuesta ya es la meta en uso (también al volver a abrir la conversación).
    private var applied: Bool {
        let s = store.log.targets
        return store.log.goals.auto == true && s.goal == proposal.goal.rawValue && (s.deficit ?? 0) == (proposal.goal == .cut ? proposal.deficit : 0)
            && (s.until != nil) == (proposal.days > 0) && (s.until.map { $0 >= Dates.iso() } ?? true)
    }
    private func apply(_ next: Food.TargetSettings) {
        let was = (targets: store.log.targets, goals: store.log.goals)
        if store.change({ $0.targets = next; $0.goals.auto = true }) { before = was; Haptics.success() }
    }
    private func undo() {
        guard let b = before, store.change({ $0.targets = b.targets; $0.goals = b.goals }) else { return }
        before = nil
        Haptics.tap()
    }
}
