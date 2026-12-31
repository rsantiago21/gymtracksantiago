// Ventanas y festejos del entreno. Va una sola vez, en la pantalla principal
// (Shell), para que funcionen desde cualquier sección.
import GymTrackCore
import SwiftUI

struct EntrenoHost: View {
    @ObservedObject private var session = WorkoutSession.shared
    var body: some View {
        ZStack {
            if let c = session.celebration { RecordCelebration(card: c).id(c.id).transition(.opacity) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeOut(duration: 0.2), value: session.celebration)
        .allowsHitTesting(session.celebration != nil)
        .sheet(item: $session.sheet) { EntrenoSheetView(sheet: $0) }
        .alert("¿Descartar entrenamiento?", isPresented: $session.askDiscard) {
            Button("Descartar", role: .destructive) { session.discard() }
            Button("Seguir entrenando", role: .cancel) {}
        } message: { Text("Se perderán los datos sin guardar.") }
        .confirmationDialog(session.askSwap.map { "Ya tenés \($0.done) \($0.done == 1 ? "serie hecha" : "series hechas") de \(Store.shared.name($0.from))" } ?? "",
                            isPresented: Binding(get: { session.askSwap != nil }, set: { if !$0 { session.askSwap = nil } }), titleVisibility: .visible, presenting: session.askSwap) { c in
            Button("Dejarlas ahí y seguir con \(Store.shared.name(c.to))") { session.answerSwap(c, all: false) }
            if c.from.type == c.to.type { Button("Pasar todo a \(Store.shared.name(c.to))") { session.answerSwap(c, all: true) } }
            Button("Cancelar", role: .cancel) {}
        }
        .task { if Demo.on { await demo() } }
    }

    // Estados para las fotos de prueba.
    private func demo() async {
        let store = Store.shared
        let today = EntrenoHome.routines(store.db.routines, on: Date())
        try? await Task.sleep(nanoseconds: 900_000_000)
        switch Demo.screen {
        case "entrenar-rutina": session.start(routines: today)
        case "entrenar-ciclo", "entrenar-ciclo-fin":
            if let r = today.last { RutinasDemo.putCycle(on: r, end: Demo.screen.hasSuffix("fin")); session.start(routines: [r]) }
        case "entrenar-cargar": session.open(.load)
        case "entrenar-libre": session.startBlank()
        case "entrenar-curso-agregar": session.open(.add)
        case "entrenar-curso-cambiar": if let b = session.draft?.blocks.first(where: { $0.exercise.name == "Sentadilla" }) { session.open(.replace(b.id)) }
        case "entrenar-curso-terminar": session.open(.finish)
        case "entrenar-curso-musculo": session.open(.zone("lats"))
        case "entrenar-curso-descanso": session.open(.rest)
        case "entrenar-curso-record":
            session.celebrate(RecordCard(title: "¡Récord de peso!", name: "Press de banca", detail: "75 kg × 6", before: "Antes: 72,5 kg × 7"), zones: ["chest"])
        case "entrenar-ejercicio": if let e = store.db.exercises.first { session.open(.info(e)) }
        case "entrenar-fin":
            if let w = store.db.workouts.first {
                session.open(.recap(WorkoutRecap(name: w.name, blocks: w.ex, minutes: 62, records: [RecordCard(title: "¡Récord de peso!", name: "Sentadilla", detail: "95 kg × 8", before: "")], offline: false)))
            }
        default: break
        }
    }
}

// Tarjeta de récord en el centro. Se va sola o al tocarla.
private struct RecordCelebration: View {
    @Environment(\.pal) private var pal
    let card: RecordCard
    @State private var burst = false
    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 8) {
                Image(systemName: "trophy.fill").font(.system(size: 44)).foregroundStyle(pal.accent).padding(.bottom, 4)
                    .scaleEffect(burst ? 1 : 0.4)
                    .background { ForEach(0..<14, id: \.self) { spark($0) } }
                Text(card.title).font(.title2.weight(.heavy))
                Text(card.name).font(.headline).foregroundStyle(pal.muted)
                Text(card.detail).font(.system(size: 34, weight: .heavy)).monospacedDigit().foregroundStyle(pal.accent)
                if !card.before.isEmpty { Text(card.before).font(.subheadline).foregroundStyle(pal.muted) }
            }
            .multilineTextAlignment(.center).padding(28)
            .frame(maxWidth: 310)
            .background(pal.panel, in: RoundedRectangle(cornerRadius: 26))
            .overlay(RoundedRectangle(cornerRadius: 26).stroke(pal.accent.opacity(0.7), lineWidth: 1.5))
            .scaleEffect(burst ? 1 : 0.8)
        }
        .contentShape(Rectangle())
        .onTapGesture { WorkoutSession.shared.closeCelebration() }
        .onAppear { withAnimation(.spring(duration: 0.55, bounce: 0.35)) { burst = true } }
        .accessibilityElement(children: .combine)
    }
    private func spark(_ i: Int) -> some View {
        let a = Double(i) / 14 * 2 * Double.pi, r: Double = burst ? (i % 2 == 0 ? 74 : 58) : 8
        return Circle().fill(i % 3 == 0 ? pal.orange : pal.accent).frame(width: 6, height: 6)
            .offset(x: cos(a) * r, y: sin(a) * r).opacity(burst ? 0.85 : 0)
    }
}

struct EntrenoSheetView: View {
    let sheet: EntrenoSheet
    @ObservedObject private var session = WorkoutSession.shared
    var body: some View {
        switch sheet {
        case .ready(let plan): StartSheet(plan: plan)
        case .load: StartSheet(plan: nil)
        case .add: ExercisePickerSheet(already: session.draft?.blocks.map(\.exercise.id) ?? []) { session.add($0) }
        case .replace(let id): AddExerciseSheet(single: true, like: session.draft?.blocks.first { $0.id == id }?.exercise) { list in if let e = list.first { session.swap(id, to: e) } }
        case .zone(let z): ZoneExercisesSheet(zone: z)
        case .byMuscle: ZoneExercisesSheet(zone: nil)
        case .order: OrderSheet()
        case .finish: FinishSheet()
        case .rest: RestSheet()
        case .info(let e): ExerciseInfoSheet(exercise: e)
        case .recap(let r): RecapSheet(recap: r)
        }
    }
}
