// Perfil: sexo, edad, altura, actividad, objetivo y metas de la semana
// (js/features/progress/profile.js).
import GymTrackCore
import SwiftUI

struct PerfilSheet: View {
    @ObservedObject private var store = Store.shared
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var p = UserProfile()
    @State private var start = UserProfile()
    @State private var sessions = 5
    @State private var goals: [String: Double] = [:]
    @State private var startSessions = 5
    @State private var startGoals: [String: Double] = [:]
    @State private var editing = false
    @State private var ready = false
    @State private var error = ""

    var body: some View {
        SheetPage("Perfil") {
            if ready {
                person
                activity
                week
                groups
                Card { SectionTitle("Tus números"); MetricasGrid(profile: p) }
            }
            if !error.isEmpty { Text(error).font(.footnote.weight(.semibold)).foregroundStyle(pal.danger) }
            Button("Guardar", action: save).buttonStyle(.primary)
        }
        .onAppear(perform: load)
    }

    private var person: some View {
        Card {
            Text("Sexo").font(.footnote).foregroundStyle(pal.muted)
            Segments(options: [("m", "Hombre"), ("f", "Mujer")], selection: Binding(get: { p.sex ?? "m" }, set: { p.sex = $0 }))
            if let b = p.birthdate.flatMap(Dates.day) {
                DatePicker(selection: Binding(get: { b }, set: { p.birthdate = Dates.iso($0) }), in: ...Date(), displayedComponents: .date) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Fecha de nacimiento")
                        if let a = BodyMetrics.age(p.birthdate) { Text("\(a) años").font(.footnote).foregroundStyle(pal.muted) }
                    }
                }
                .frame(minHeight: 44)
            } else {
                HStack {
                    Text("Fecha de nacimiento")
                    Spacer()
                    Button("Poner") { p.birthdate = "2000-01-01" }.buttonStyle(SecondaryButton(wide: false))
                }
            }
            HStack {
                Text("Altura")
                Spacer()
                NumberField(placeholder: "—", value: Binding(get: { p.heightCm }, set: { p.heightCm = $0; error = "" }), width: 110)
                Text("cm").font(.footnote).foregroundStyle(pal.muted)
            }
        }
    }
    private var activity: some View {
        Card {
            menu("Nivel de actividad", value: p.activityLevel ?? "", options: BodyMetrics.activities.map { ($0.id, "\($0.label) (\($0.detail))") }) { p.activityLevel = $0.isEmpty ? nil : $0 }
            Divider().overlay(pal.line)
            menu("Objetivo principal", value: p.goal ?? "", options: TrainingGoals.options.map { ($0.id, $0.label) }) { g in
                p.goal = g.isEmpty ? nil : g
                suggest()                              // al cambiar el objetivo, las series sugeridas
            }
        }
    }
    private func menu(_ label: String, value: String, options: [(String, String)], set: @escaping (String) -> Void) -> some View {
        HStack {
            Text(label)
            Spacer(minLength: 8)
            Menu {
                Picker(label, selection: Binding(get: { value }, set: set)) {
                    Text("—").tag("")
                    ForEach(options, id: \.0) { o in Text(o.1).tag(o.0) }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(options.first { $0.0 == value }?.1 ?? "Elegir").font(.subheadline.bold()).multilineTextAlignment(.trailing)
                    Image(systemName: "chevron.up.chevron.down").font(.caption)
                }
                .foregroundStyle(pal.accent).frame(minHeight: 44).contentShape(Rectangle())
            }
        }
    }
    private var week: some View {
        Card {
            Stepper(value: $sessions, in: 1...21) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Meta de sesiones semanales").font(.subheadline)
                    Text("\(sessions) por semana").font(.headline).monospacedDigit()
                }
            }
        }
    }
    private var groups: some View {
        Card {
            HStack {
                Text("Meta semanal (series por grupo)").font(.headline)
                Spacer(minLength: 8)
                Button(editing ? "Listo" : "Editar") { editing.toggle() }.font(.subheadline.bold()).foregroundStyle(pal.accent).frame(minHeight: 44)
            }
            ForEach(TrainingGoals.groups, id: \.id) { g in
                if editing {
                    Stepper(value: Binding(get: { Int(goals[g.id] ?? 0) }, set: { goals[g.id] = Double($0) }), in: 0...TrainingGoals.maxSets) { row(g.id, g.label) }
                } else { row(g.id, g.label) }
            }
            if editing {
                Text("Entre 0 y \(TrainingGoals.maxSets) series por semana en cada grupo.").font(.footnote).foregroundStyle(pal.muted)
                if TrainingGoals.suggested[p.goal ?? ""] != nil { Button("Volver a las del objetivo", action: suggest).buttonStyle(.secondary) }
            }
        }
    }
    private func row(_ id: String, _ label: String) -> some View {
        HStack {
            Text(label).foregroundStyle(pal.muted)
            Spacer()
            Text(goals[id].map { "\(Num.text($0)) \($0 == 1 ? "serie" : "series")" } ?? "—").bold().monospacedDigit()
        }
        .font(.subheadline)
    }

    private func suggest() { if let s = TrainingGoals.suggested[p.goal ?? ""] { goals = s } }

    private func load() {
        guard !ready else { return }
        start = store.db.profile
        p = start
        if (p.sex ?? "").isEmpty { p.sex = store.settings["silhouette"].string == "female" ? "f" : "m" }
        sessions = store.settings.weeklySessionGoal; startSessions = sessions
        goals = store.settings.trainingGoals; startGoals = goals
        ready = true
    }
    private func save() {
        if let h = p.heightCm, !(h >= 80 && h <= 250) { error = "Revisá la altura (en cm)."; return }
        // Solo lo que se cambió acá, encima de lo que haya ahora en la cuenta.
        var now = store.db.profile
        if p.sex != start.sex { now.sex = p.sex }
        if p.birthdate != start.birthdate { now.birthdate = p.birthdate }
        if p.heightCm != start.heightCm { now.heightCm = p.heightCm }
        if p.activityLevel != start.activityLevel { now.activityLevel = p.activityLevel }
        if p.goal != start.goal { now.goal = p.goal }
        if now != store.db.profile { store.saveProfile(now) }
        let sex = p.sex
        store.setSettings {
            // Un solo ajuste: el sexo decide también la silueta
            $0["silhouette"] = .string(sex == "f" ? "female" : "male")
            if sessions != startSessions { $0["weeklySessionGoal"] = JSON(sessions) }
            if goals != startGoals { $0["trainingGoals"] = .object(goals.mapValues { .number($0) }) }
        }
        Haptics.success()
        Router.shared.say("Perfil guardado")
        dismiss()
    }
}
