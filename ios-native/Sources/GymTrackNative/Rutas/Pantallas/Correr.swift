// Correr en Rutas: elegir una carrera (libre, con meta o con series), correr en
// pista sin mapa, y las vueltas de una carrera guardada. Las cuentas están en
// RunWorkout y RunEngine (GymTrackCore), con pruebas.
import GymTrackCore
import SwiftUI

extension RunKind {
    @MainActor func color(_ pal: Palette) -> Color {
        switch self { case .work: return pal.orange; case .rest: return pal.green; case .warm, .cool: return pal.blue; default: return pal.accent }
    }
}
@MainActor
private func chosen() -> RunWorkout? { RutasPrefs.shared.runId.flatMap { RunWorkouts.find($0, Store.shared.settings.raw) } }

// ---------- "Listo para empezar" ----------
// Qué carrera y si es en pista. Tocar acá nunca empieza nada.
struct CarreraOpciones: View {
    @ObservedObject private var prefs = RutasPrefs.shared
    @ObservedObject private var store = Store.shared
    @Environment(\.pal) private var pal
    var guided = false                       // siguiendo una ruta no puede ser en pista
    @State private var pick = ["rutas-carrera", "rutas-editar"].contains(Demo.screen)
    @State private var lap = Demo.screen == "rutas-pista"
    var body: some View {
        let w = chosen()
        VStack(spacing: 8) {
            Button { Haptics.tap(); pick = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: w == nil ? "infinity" : "timer").font(.headline).foregroundStyle(pal.accent).frame(width: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(w?.name ?? "Carrera libre").font(.subheadline.bold()).lineLimit(1)
                        if let w { Text(w.detail).font(.caption).foregroundStyle(pal.muted).lineLimit(1).minimumScaleFactor(0.8) }
                    }
                    Spacer(minLength: 6)
                    Text("Cambiar").font(.footnote.weight(.semibold)).foregroundStyle(pal.accent)
                }
                .padding(.horizontal, 12).frame(minHeight: 50).background(pal.panel2, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(pal.line, lineWidth: 1)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityHint("Elegir intervalos o una meta")
            if !guided {
                HStack(spacing: 10) {
                    Image(systemName: "oval").font(.headline).foregroundStyle(pal.accent).frame(width: 26)
                    Toggle(isOn: $prefs.runTrack) { Text("Pista, sin mapa").font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8) }.tint(pal.heat)
                    if prefs.runTrack {
                        Button { Haptics.tap(); lap = true } label: { Text("\(prefs.runLap) m").font(.footnote.bold().monospacedDigit()).foregroundStyle(pal.accent).padding(.horizontal, 10).frame(minHeight: 44).contentShape(Rectangle()) }
                            .buttonStyle(.plain).accessibilityLabel("Vuelta de \(prefs.runLap) metros. Cambiar")
                    }
                }
                .padding(.horizontal, 12)
            }
        }
        .sheet(isPresented: $pick) { ElegirCarrera() }
        .sheet(isPresented: $lap) { PistaSheet() }
    }
}

private struct PistaSheet: View {
    @ObservedObject private var prefs = RutasPrefs.shared
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        SheetPage("Pista", detents: [.medium, .large]) {
            Text("Cuánto mide una vuelta").font(.subheadline.weight(.semibold))
            Segments(options: [(200, "200 m"), (300, "300 m"), (400, "400 m")], selection: $prefs.runLap)
            AjustesStepper(title: "Otra medida", value: prefs.runLap, range: 50...2000, step: 10, text: { "\($0) m" }) { prefs.runLap = $0 }
            AjustesLine()
            Toggle(isOn: $prefs.runAutoLap) { AjustesLabel(title: "Contar las vueltas solas", note: "Con el GPS, cada vez que pasás por donde empezaste. El botón Vuelta siempre funciona y es más exacto.") }.tint(pal.heat)
            Text("La distancia sale de las vueltas, no del GPS.").font(.footnote).foregroundStyle(pal.muted)
            Button("Listo") { dismiss() }.buttonStyle(.primary)
        }
    }
}

// Los avisos al correr (acá y en Ajustes).
struct CorrerAvisos: View {
    @ObservedObject private var store = Store.shared      // la voz de Ajustes
    @ObservedObject private var prefs = RutasPrefs.shared
    @Environment(\.pal) private var pal
    var body: some View {
        Toggle(isOn: Binding(get: { Voice.run }, set: { v in if v { Voice.setRun(true) } else { prefs.runVoice = false } })) { AjustesLabel(title: "Voz al correr", note: "Dice cada paso y cada vuelta. Baja la música un momento, no la pausa.") }.tint(pal.heat).frame(minHeight: 44)
        Toggle(isOn: $prefs.runKm) { AjustesLabel(title: "Avisar cada kilómetro", note: "En la carrera libre o con una sola meta") }.tint(pal.heat).frame(minHeight: 44)
    }
}

// ---------- Elegir ----------
private struct ElegirCarrera: View {
    @ObservedObject private var prefs = RutasPrefs.shared
    @ObservedObject private var store = Store.shared
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var edit: RunWorkout?
    var body: some View {
        let own = RunWorkouts.own(store.settings.raw)
        SheetPage("Tipo de carrera") {
            row(nil)
            if !own.isEmpty {
                Text("Mías").font(.headline)
                ForEach(own) { row($0, own: true) }
            }
            Button { edit = RunWorkout(name: "", warm: .time(600), reps: 6, work: .distance(400), rest: .time(90), cool: .time(300)) } label: { Label("Crear una", systemImage: "plus") }.buttonStyle(.secondary)
            Text("Listas para usar").font(.headline)
            ForEach(RunWorkouts.ready) { row($0) }
            Card { CorrerAvisos() }
        }
        .sheet(item: $edit) { w in EditarCarrera(w) { saved in prefs.runId = saved?.id; if saved != nil { dismiss() } } }
        .onAppear { if Demo.screen == "rutas-editar" { edit = RunWorkouts.ready[3] } }
    }
    private func row(_ w: RunWorkout?, own: Bool = false) -> some View {
        let on = prefs.runId == w?.id
        return HStack(spacing: 4) {
            Button { Haptics.tap(); prefs.runId = w?.id; dismiss() } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(w?.name ?? "Carrera libre").font(.subheadline.bold()).multilineTextAlignment(.leading)
                        if w == nil || !w!.name.hasSuffix(w!.detail) { Text(w?.detail ?? "Sin meta").font(.caption).foregroundStyle(pal.muted).multilineTextAlignment(.leading) }
                    }
                    Spacer(minLength: 6)
                    if on { Image(systemName: "checkmark").font(.subheadline.bold()).foregroundStyle(pal.accent) }
                }
                .padding(.vertical, 10).padding(.leading, 14).frame(minHeight: 52).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            if let w {
                Button { Haptics.tap(); edit = own ? w : RunWorkout(name: "", warm: w.warm, reps: w.reps, work: w.work, rest: w.rest, cool: w.cool) } label: {
                    Image(systemName: own ? "pencil" : "slider.horizontal.3").font(.subheadline.weight(.semibold)).foregroundStyle(pal.muted).frame(width: 48, height: 52).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(own ? "Cambiar \(w.name)" : "Hacer una como \(w.name)")
            } else { Spacer().frame(width: 14) }
        }
        .background(pal.panel2, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(on ? pal.accent : pal.line, lineWidth: on ? 2 : 1))
    }
}

// ---------- Crear y cambiar ----------
private struct EditarCarrera: View {
    @ObservedObject private var store = Store.shared
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var w: RunWorkout
    @State private var ask = false
    private let known: Bool
    let done: (RunWorkout?) -> Void
    init(_ w: RunWorkout, done: @escaping (RunWorkout?) -> Void) {
        _w = State(initialValue: w); self.done = done
        known = RunWorkouts.own(Store.shared.settings.raw).contains { $0.id == w.id }
    }
    var body: some View {
        SheetPage(known ? "Cambiar carrera" : "Crear carrera") {
            Text(w.detail).font(.subheadline.weight(.semibold)).foregroundStyle(pal.accent)
            TextField("Nombre (\(w.autoName))", text: $w.name).box().onChange(of: w.name) { _, v in if v.count > RunWorkout.nameMax { w.name = String(v.prefix(RunWorkout.nameMax)) } }
            Card {
                AjustesStepper(title: "Repeticiones", value: w.reps, range: 1...RunWorkout.maxReps) { w.reps = $0 }
                AjustesLine()
                MetaEditor(title: w.reps > 1 ? "Rápido" : "Correr", goal: Binding(get: { w.work }, set: { w.work = $0 ?? w.work }), none: nil, open: false, start: .distance(400))
                if w.reps > 1 { AjustesLine(); MetaEditor(title: "Descanso", goal: $w.rest, none: "Sin", open: true, start: .time(90)) }
            }
            Card {
                MetaEditor(title: "Calentar", goal: $w.warm, none: "Sin", open: true, start: .time(600))
                AjustesLine()
                MetaEditor(title: "Enfriar", goal: $w.cool, none: "Sin", open: true, start: .time(300))
            }
            Text("«Libre» dura hasta que toqués Siguiente.").font(.footnote).foregroundStyle(pal.muted)
            Button("Guardar y usar") {
                var out = w
                out.name = out.name.trimmingCharacters(in: .whitespacesAndNewlines)
                if out.name.isEmpty { out.name = out.autoName }
                if out.reps < 2 { out.rest = nil }
                store.setSettings { RunWorkouts.save(out, &$0) }
                Haptics.success(); dismiss(); done(out)
            }
            .buttonStyle(.primary)
            if known { Button("Borrar") { ask = true }.buttonStyle(.danger) }
        }
        .alert("¿Borrar esta carrera?", isPresented: $ask) {
            Button("Cancelar", role: .cancel) {}
            Button("Borrar", role: .destructive) { store.setSettings { RunWorkouts.delete(w.id, &$0) }; dismiss(); done(nil) }
        } message: { Text("Las que ya corriste no cambian.") }
    }
}
// Sin / Tiempo / Distancia / Libre, y cuánto.
private struct MetaEditor: View {
    let title: String
    @Binding var goal: RunGoal?
    let none: String?, open: Bool, start: RunGoal
    private enum Mode: Hashable { case none, time, distance, open }
    private var mode: Mode { guard let g = goal else { return .none }; return g.s != nil ? .time : g.m != nil ? .distance : .open }
    private static let secs: [Double] = [10, 15, 20, 30, 40, 45, 60, 75, 90, 105, 120, 150, 180, 210, 240, 300, 360, 420, 480, 600, 720, 900, 1200, 1500, 1800, 2400, 2700, 3000, 3600, 4500, 5400, 7200, 10800]
    private static let mets: [Double] = [50, 60, 80, 100, 150, 200, 250, 300, 400, 500, 600, 800, 1000, 1200, 1500, 1600, 2000, 2500, 3000, 4000, 5000, 6000, 8000, 10000, 12000, 15000, 18000, 21097, 25000, 30000, 42195]
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold)); Spacer(minLength: 6)
                if mode == .time || mode == .distance {
                    let list = mode == .time ? Self.secs : Self.mets, v = goal?.s ?? goal?.m ?? 0
                    move("minus", list.last { $0 < v }); Text(goal?.text ?? "").font(.subheadline.bold().monospacedDigit()).frame(minWidth: 74); move("plus", list.first { $0 > v })
                }
            }
            Segments(options: ([none.map { (Mode.none, $0) }, (Mode.time, "Tiempo"), (Mode.distance, "Distancia"), open ? (Mode.open, "Libre") : nil] as [(Mode, String)?]).compactMap { $0 },
                     selection: Binding(get: { mode }, set: { m in
                         guard m != mode else { return }
                         switch m {
                         case .none: goal = nil
                         case .time: goal = start.s != nil ? start : .time(60)
                         case .distance: goal = start.m != nil ? start : .distance(title == "Descanso" ? 200 : 1000)
                         case .open: goal = .open
                         }
                     }))
        }
        .accessibilityElement(children: .contain).accessibilityLabel(title)
    }
    private func move(_ symbol: String, _ to: Double?) -> some View {
        Button { if let to { Haptics.tap(); goal = mode == .time ? .time(to) : .distance(to) } } label: { Image(systemName: symbol).font(.subheadline.bold()).frame(width: 44, height: 44).contentShape(Rectangle()) }
            .buttonStyle(.plain).disabled(to == nil).opacity(to == nil ? 0.3 : 1).accessibilityLabel("\(title), \(symbol == "plus" ? "más" : "menos")")
    }
}

// ---------- Mientras corre ----------
// El paso de ahora, cuánto falta y qué sigue.
struct PasoCarrera: View {
    @ObservedObject private var route = RouteSession.shared
    @Environment(\.pal) private var pal
    var big = false
    @State private var ask = false
    var body: some View {
        if let r = route.run, r.workout != nil {
            let c = r.step?.kind.color(pal) ?? pal.accent
            VStack(alignment: .leading, spacing: big ? 8 : 6) {
                HStack {
                    Text(r.step?.title ?? "Carrera terminada").font(big ? .title3.bold() : .headline).foregroundStyle(c).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 8)
                    if let s = r.step {
                        Button { Haptics.tap(); if s.goal.isOpen { route.skipStep() } else { ask = true } } label: {
                            Label("Siguiente", systemImage: "forward.end.fill").font(.footnote.weight(.bold)).foregroundStyle(s.goal.isOpen ? pal.onAccent : pal.text).padding(.horizontal, 12).frame(minHeight: 40)
                                .background(s.goal.isOpen ? pal.accent : pal.panel, in: Capsule()).overlay(Capsule().stroke(pal.line, lineWidth: 1)).contentShape(Capsule())
                        }
                        .buttonStyle(.plain).disabled(route.paused).opacity(route.paused ? 0.4 : 1)
                    }
                }
                if r.step != nil {
                    TimelineView(.periodic(from: Date(), by: 0.25)) { t in
                        let e = route.elapsed(t.date)
                        VStack(alignment: .leading, spacing: big ? 8 : 6) {
                            Text(Self.left(r, e)).font(.system(size: big ? 76 : 44, weight: .heavy, design: .rounded).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.5)
                            if r.step?.goal.isOpen == false { Bar(value: r.progress(e), color: c, height: big ? 8 : 6) }
                        }
                    }
                }
                Text(r.step == nil ? "Tocá Terminar para guardarla, o seguí corriendo." : r.next.map { "Sigue: \($0.title)\($0.goal.isOpen ? "" : ", \($0.goal.text)")" } ?? "Es lo último").font(.footnote.weight(.medium)).foregroundStyle(pal.muted).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(pal.panel2, in: RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(c.opacity(0.6), lineWidth: 1.5))
            .alert("¿Pasar a lo que sigue?", isPresented: $ask) {
                Button("Cancelar", role: .cancel) {}
                Button("Pasar") { route.skipStep() }
            } message: { Text("Este paso queda por la mitad.") }
        }
    }
    static func left(_ r: RunEngine, _ elapsed: Double) -> String {
        guard let g = r.left(elapsed) else { return "" }
        if let s = g.s { return RouteFormat.duration(s.rounded(.up)) }
        guard let m = g.m else { return RouteFormat.duration(floor(r.stepTime(elapsed))) }
        // En pista es lo que calcula el teléfono: termina al marcar la vuelta.
        if r.track != nil { return m > 5 ? "≈ \(RunText.meters((m / 10).rounded() * 10))" : "Marcá la vuelta" }
        return RunText.meters(m)
    }
}

// Toda la pantalla en pista: números grandes y el botón Vuelta.
struct PistaNumeros: View {
    @ObservedObject private var route = RouteSession.shared
    @ObservedObject private var prefs = RutasPrefs.shared
    @Environment(\.pal) private var pal
    var body: some View {
        if let r = route.run, r.track != nil {
            VStack(spacing: 14) {
                if r.workout != nil { PasoCarrera(big: true) }
                else {
                    TimelineView(.periodic(from: Date(), by: 0.25)) { t in
                        VStack(spacing: 0) {
                            Text("Esta vuelta").font(.subheadline.weight(.semibold)).foregroundStyle(pal.muted)
                            Text(RouteFormat.duration(floor(r.lapTime(route.elapsed(t.date))))).font(.system(size: 92, weight: .heavy, design: .rounded).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.5)
                        }
                    }
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 2), spacing: 14) {
                    cell("Vueltas") { Text("\(r.lapCount)") }
                    cell("Última vuelta") { Text(r.lastLap.map { RouteFormat.duration($0) } ?? "–") }
                    cell("Distancia") { Text(RouteFormat.km(route.stats.distance)) }
                    Button { Haptics.tap(); prefs.setPace(.correr, !prefs.pace(.correr)) } label: {
                        cell(prefs.pace(.correr) ? "Ritmo" : "Velocidad") { Text(RouteFormat.paceOrSpeed(distance: route.stats.distance, seconds: route.stats.movingTime, pace: prefs.pace(.correr))) }
                    }
                    .buttonStyle(.plain).accessibilityHint("Cambia entre ritmo y velocidad")
                    cell("Tiempo total") { RouteClockText() }
                }
                Spacer(minLength: 0)
                Button { route.lap() } label: {
                    VStack(spacing: 2) {
                        Text(r.lapLabel).font(.system(size: 34, weight: .heavy, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
                        Text("+\(RunText.meters(r.lapLength))").font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(pal.onAccent).frame(maxWidth: .infinity, minHeight: 116).background(pal.accent, in: RoundedRectangle(cornerRadius: 26)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(route.paused).opacity(route.paused ? 0.35 : 1).accessibilityLabel(r.lapLabel)
            }
            .foregroundStyle(pal.text)
        }
    }
    private func cell<T: View>(_ label: String, @ViewBuilder _ value: () -> T) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(.footnote.weight(.medium)).foregroundStyle(pal.muted)
            value().font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.5)
        }
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
}

// ---------- Guardada ----------
// Cada vuelta, serie o kilómetro, con una barra según la velocidad.
struct TablaVueltas: View {
    @Environment(\.pal) private var pal
    let run: RunRecord
    var body: some View {
        let top = run.laps.map(speed).max() ?? 0, series = run.laps.contains { $0.kind == .work }
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(series ? run.name ?? "Series" : run.lapM == nil ? "Kilómetros" : "Vueltas", note: run.lapM.map { "Pista de \(RunText.meters($0))" })
            if let f = run.fast {
                Text("Las \(f.count) rápidas: \(RouteFormat.duration(f.s)) de promedio, a \(RouteFormat.paceOrSpeed(distance: f.m, seconds: f.s, pace: true))").font(.subheadline.weight(.semibold)).foregroundStyle(pal.orange)
            }
            VStack(spacing: 0) {
                ForEach(Array(run.laps.enumerated()), id: \.offset) { _, l in
                    let c = l.kind.color(pal), strong = l.kind == .work || !series
                    HStack(spacing: 10) {
                        Text(l.title).font(.subheadline.weight(strong ? .bold : .regular)).foregroundStyle(strong ? pal.text : pal.muted).lineLimit(1).minimumScaleFactor(0.7).frame(width: 92, alignment: .leading)
                        Bar(value: top > 0 ? speed(l) / top : 0, color: strong ? c : c.opacity(0.45), height: 6)
                        Text(RunText.meters(l.m)).font(.footnote).foregroundStyle(pal.muted).frame(width: 58, alignment: .trailing)
                        Text(RouteFormat.duration(l.s)).font(.subheadline.bold()).frame(width: 56, alignment: .trailing)
                    }
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).frame(minHeight: 36).accessibilityElement(children: .combine)
                }
            }
        }
    }
    private func speed(_ l: RunLap) -> Double { l.s > 0 ? l.m / l.s : 0 }
}
