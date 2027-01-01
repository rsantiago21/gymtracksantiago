// "Metas del día": calorías y proteína según el cuerpo y el objetivo, metas a
// mano, escaneos corporales y la clave de USDA. Las cuentas están en Core
// (Food.computeTargets).
import GymTrackCore
import SwiftUI

struct FoodGoalsSheet: View {
    @ObservedObject private var store = FoodStore.shared
    @ObservedObject private var app = Store.shared
    var body: some View {
        SheetPage("Metas del día") {
            BodyTargets(t: store.targets, auto: store.today.goals.auto)
            ManualGoals(goals: store.today.goals)
            Scans()
            UsdaKeyBox()
            Footnote("Son estimaciones con fórmulas estándar, no una indicación médica.")
        }
    }
}

private struct Footnote: View {
    @Environment(\.pal) private var pal
    let text: String
    init(_ t: String) { text = t }
    var body: some View { Text(text).font(.footnote).foregroundStyle(pal.muted).fixedSize(horizontal: false, vertical: true) }
}

// ---------- Según el cuerpo ----------
private struct BodyTargets: View {
    @Environment(\.pal) private var pal
    let t: Food.Targets, auto: Bool
    private enum Fix: String, Identifiable { case profile, weight; var id: String { rawValue } }
    @State private var fix: Fix?
    @State private var showSteps = false
    private var units: Units { Store.shared.units }

    var body: some View {
        Card {
            SectionTitle("Según tu cuerpo", note: auto ? "en uso" : nil)
            Segments(options: Food.GoalKind.allCases.map { ($0, $0.label) },
                     selection: Binding(get: { t.goal }, set: { g in
                         // Elegir a mano quita el corte con fecha.
                         FoodStore.shared.change { $0.targets = Food.TargetSettings(goal: g.rawValue, activity: $0.targets.activity) }
                     }))
            if !Food.cutText(t).isEmpty { Text("\(Food.cutText(t)) Tocá un objetivo para quitarlo.").font(.subheadline).fixedSize(horizontal: false, vertical: true) }
            activity
            if t.ok { result } else { missing }
        }
        .sheet(item: $fix) { f in if f == .profile { PerfilSheet() } else { PesoSheet() } }
    }
    private var activity: some View {
        Menu {
            ForEach(Food.activities, id: \.id) { a in
                Button { FoodStore.shared.change { $0.targets.activity = a.id } } label: {
                    let name = "\(a.label) (×\(Num.text(a.factor, max: 3)))"
                    if a.id == t.activity { Label(name, systemImage: "checkmark") } else { Text(name) }
                }
            }
        } label: {
            HStack {
                Text("Nivel de actividad").font(.subheadline).foregroundStyle(pal.muted)
                Spacer(minLength: 8)
                Text(Food.activities.first { $0.id == t.activity }?.label ?? "Elegir").font(.subheadline.weight(.semibold)).foregroundStyle(pal.text)
                Image(systemName: "chevron.up.chevron.down").font(.caption.bold()).foregroundStyle(pal.muted)
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
    }
    @ViewBuilder private var result: some View {
        HStack(spacing: 12) {
            big(Food.big(t.kcal), "kcal", "Calorías"); big(Food.big(t.protein), "g", "Proteína")
        }
        Footnote(t.byScan ? "Con tu masa libre de grasa del escaneo (Katch-McArdle)." : "Con tu perfil y tu último peso (Mifflin-St Jeor). Un escaneo lo hace más preciso.")
        Footnote(Food.pace(t, units: units))
        if t.byScan, let d = t.scan.flatMap({ Dates.day($0.date) }), Dates.daysBetween(d, Date()) > 90 {
            Footnote("Tu escaneo tiene más de 3 meses; uno nuevo dará números más exactos.")
        }
        DisclosureGroup(isExpanded: $showSteps) { steps.padding(.top, 8) } label: {
            Text("Ver el cálculo").font(.subheadline.weight(.semibold)).foregroundStyle(pal.text).frame(minHeight: 36)
        }
        if auto {
            Label("Comida usa estas metas.", systemImage: "checkmark.circle.fill").font(.subheadline.weight(.semibold)).foregroundStyle(pal.accent)
        } else {
            Button("Usar estas metas") { if FoodStore.shared.change({ $0.goals.auto = true }) { Haptics.success() } }.buttonStyle(.primary)
        }
    }
    private var steps: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(Food.steps(t, units: units).enumerated()), id: \.offset) { i, s in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(i + 1).").foregroundStyle(pal.muted)
                    (Text(verbatim: s.text + " ").foregroundStyle(pal.muted) + Text(verbatim: s.value).bold() + Text(verbatim: s.note.isEmpty ? "" : " " + s.note).foregroundStyle(pal.muted))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.footnote)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func big(_ v: String, _ unit: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(pal.muted)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(v).font(.title.bold().monospacedDigit()); Text(unit).font(.footnote).foregroundStyle(pal.muted)
            }
            .lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(pal.panel2, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
    @ViewBuilder private var missing: some View {
        Text("Para calcular tus metas falta: \(t.missing.joined(separator: ", ")).").font(.subheadline).fixedSize(horizontal: false, vertical: true)
        Footnote("Con un escaneo que tenga masa libre de grasa o % de grasa no hacen falta altura, edad ni sexo.")
        if t.missing.contains(where: { ["altura", "fecha de nacimiento", "sexo"].contains($0) }) { Button("Abrir Perfil") { fix = .profile }.buttonStyle(.secondary) }
        if t.missing.contains("peso") { Button("Anotar peso") { fix = .weight }.buttonStyle(.secondary) }
    }
}

// ---------- A mano ----------
private struct ManualGoals: View {
    @Environment(\.pal) private var pal
    let goals: Food.DayGoals
    @State private var protein: Double?
    @State private var kcal: Double?
    init(goals: Food.DayGoals) {
        self.goals = goals
        _protein = State(initialValue: goals.protein); _kcal = State(initialValue: goals.kcal)
    }
    private var changed: Bool { protein != goals.protein || kcal != goals.kcal }
    var body: some View {
        Card {
            SectionTitle("A mano", note: goals.auto || goals.isEmpty ? nil : "en uso")
            HStack(spacing: 12) { field("Proteína (g)", $protein, false); field("Calorías (kcal)", $kcal, true) }
            Button("Guardar metas a mano") { save() }.buttonStyle(.secondary).disabled(!changed).opacity(changed ? 1 : 0.5)
        }
        // Al pasar a las calculadas, los cuadros muestran esas.
        .onChange(of: goals) { _, g in protein = g.protein; kcal = g.kcal }
    }
    private func field(_ label: String, _ v: Binding<Double?>, _ integer: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(pal.muted)
            NumberField(placeholder: "—", value: v, integer: integer)
        }
    }
    private func save() {
        Keyboard.close()
        func pos(_ v: Double?) -> Double? { v.flatMap { $0 > 0 ? $0 : nil } }
        let g = Food.Goals(protein: pos(protein), kcal: pos(kcal)?.rounded(), auto: false)
        if FoodStore.shared.change({ $0.goals = g }) { Haptics.success() }
    }
}

// ---------- Escaneos ----------
private struct Scans: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = FoodStore.shared
    @State private var adding = false
    @State private var pendingDelete: Food.Scan?
    var body: some View {
        Card {
            SectionTitle("Escaneos corporales")
            Footnote("Si te hacés un escaneo (InBody o similar), anotalo: el cálculo usa tu composición real.")
            ForEach(Food.sortedScans(store.log)) { s in row(s) }
            Button { adding = true } label: { Label("Añadir escaneo", systemImage: "plus") }.buttonStyle(.secondary)
        }
        .sheet(isPresented: $adding) { ScanSheet() }
        .confirmationDialog("¿Borrar este escaneo?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), titleVisibility: .visible) {
            Button("Borrar", role: .destructive) { if let id = pendingDelete?.id { store.change { $0.scans.removeAll { $0.id == id } } } }
            Button("Cancelar", role: .cancel) {}
        }
    }
    private func row(_ s: Food.Scan) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Dates.day(s.date).map(Dates.long) ?? s.date).font(.subheadline.weight(.semibold))
                Text(s.summary(Store.shared.units)).font(.caption).foregroundStyle(pal.muted)
            }
            Spacer(minLength: 4)
            Button { pendingDelete = s } label: { Image(systemName: "trash").foregroundStyle(pal.muted).frame(width: 44, height: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityLabel("Borrar escaneo")
        }
    }
}

private struct ScanSheet: View { var body: some View { SheetPage("Escaneo") { ScanForm() } } }

private struct ScanForm: View {
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var weight: Double?
    @State private var bodyFat: Double?
    @State private var lean: Double?
    @State private var muscle: Double?
    @State private var visceral: Double?
    @State private var water: Double?
    @State private var note = ""
    @State private var error = ""
    @State private var saved = false                       // dos toques seguidos no guardan dos
    private var units: Units { Store.shared.units }

    var body: some View {
        DatePicker("Fecha", selection: $date, in: ...Date(), displayedComponents: .date).frame(minHeight: 44)
        pair(("Peso (\(units.label))", $weight), ("% de grasa", $bodyFat))
        pair(("Masa libre de grasa (\(units.label))", $lean), ("Masa muscular (\(units.label))", $muscle))
        pair(("Grasa visceral (nivel)", $visceral), ("Agua corporal (%)", $water))
        TextField("Nota (opcional), ej. InBody del gym", text: $note).box()
        if !error.isEmpty { Text(error).font(.footnote).foregroundStyle(pal.danger) }
        Button("Guardar escaneo") { save() }.buttonStyle(.primary)
    }
    private func pair(_ a: (String, Binding<Double?>), _ b: (String, Binding<Double?>)) -> some View {
        HStack(alignment: .bottom, spacing: 12) { field(a.0, a.1); field(b.0, b.1) }
    }
    private func field(_ label: String, _ v: Binding<Double?>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(pal.muted)
            NumberField(placeholder: "—", value: v)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func save() {
        Keyboard.close()
        guard !saved else { return }
        let made = Food.makeScan(date: Dates.iso(date), weight: weight, bodyFat: bodyFat, lean: lean, muscle: muscle, visceral: visceral, water: water,
                                 note: String(note.prefix(60)), units: units)
        switch made {
        case .failure(let p): error = p.text
        case .success(let s):
            guard FoodStore.shared.change({ $0.scans.append(s) }) else { error = FoodStore.shared.error ?? "No se pudo guardar."; return }
            saved = true
            Haptics.success(); dismiss()
        }
    }
}

// ---------- USDA ----------
private struct UsdaKeyBox: View {
    @Environment(\.pal) private var pal
    @State private var key = UsdaKey.value
    @State private var open = false
    var body: some View {
        Card {
            DisclosureGroup(isExpanded: $open) {
                VStack(alignment: .leading, spacing: 8) {
                    Footnote("La búsqueda por internet usa una clave de prueba, con pocas búsquedas por hora. Podés poner la tuya, gratis en api.data.gov.")
                    TextField("Sin clave usa la de prueba", text: $key).textInputAutocapitalization(.never).autocorrectionDisabled().box()
                        .onChange(of: key) { _, k in UsdaKey.value = k }
                }
                .padding(.top, 8)
            } label: { Text("Clave USDA propia (opcional)").font(.subheadline.weight(.semibold)).foregroundStyle(pal.text).frame(minHeight: 32) }
        }
    }
}
