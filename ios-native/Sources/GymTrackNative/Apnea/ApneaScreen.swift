// Apnea, a pantalla completa: menú con dos botones grandes, Tablas, Historial
// y la sesión. Nada empieza con un toque: siempre hay una vista previa con
// el botón Empezar.
import GymTrackCore
import SwiftUI

enum ApneaPage: Hashable { case tables, history, record, manual, preview(ApneaType) }

struct ApneaScreen: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var runner = ApneaRunner.shared
    @State private var path: [ApneaPage] = []

    var body: some View {
        ZStack {
            pal.bg.ignoresSafeArea()
            if let run = runner.run {
                ApneaSessionView(run: run)
            } else if let outcome = runner.outcome {
                ApneaOutcomeView(outcome: outcome) { runner.outcome = nil }
            } else if Demo.on && Demo.screen == "apnea-progreso" {
                ScrollView { VStack(spacing: 14) { ApneaTodayCard(); ApneaProgressView() }.padding(16) }
            } else {
                // Una página a la vez: el menú o la última que se abrió.
                Group { if let p = path.last { page(p) } else { ApneaMenu(path: $path) } }
                    .id(path.last)
                    .transition(.opacity)
                    .environment(\.apneaBack, goBack)
                    .overlay(alignment: .leading) { edge }
            }
        }
        .animation(.easeOut(duration: 0.2), value: runner.run == nil)
        .animation(.easeOut(duration: 0.18), value: path)
        .onAppear(perform: enter)
        // Al terminar se vuelve a donde tiene sentido: Tablas, o el menú si fue el récord.
        .onChange(of: runner.run?.id) { _, id in
            if id != nil { path = runner.run?.table == nil ? [] : [.tables] }
        }
    }

    private func goBack() {
        if path.isEmpty { Router.shared.full = nil } else { path.removeLast() }
    }
    // Deslizar desde el borde izquierdo también vuelve.
    @ViewBuilder private var edge: some View {
        if !path.isEmpty {
            Color.black.opacity(0.0001).frame(width: 14).ignoresSafeArea()
                .gesture(DragGesture(minimumDistance: 12).onEnded { v in if v.translation.width > 60 { goBack() } })
                .accessibilityHidden(true)
        }
    }
    @ViewBuilder private func page(_ p: ApneaPage) -> some View {
        switch p {
        case .tables: ApneaTables(path: $path)
        case .history: ApneaHistory()
        case .record: ApneaRecordIntro()
        case .manual: ApneaManual(path: $path)
        case .preview(let t): ApneaPreview(type: t)
        }
    }

    private func enter() {
        if let e = ApneaStore.shared.entry {
            ApneaStore.shared.entry = nil
            path = e == .tables ? [.tables] : [.tables, e]
        }
        guard Demo.on, path.isEmpty else { return }
        switch Demo.screen {
        case "apnea-tablas": path = [.tables]
        case "apnea-previa": path = [.tables, .preview(.o2)]
        case "apnea-historial": path = [.history]
        case "apnea-record": path = [.record]
        case "apnea-sesion": runner.demoSession()
        case "apnea-resultado": if let s = ApneaStore.shared.data.sessions.first(where: { !$0.completed }) { runner.outcome = .table(s) }
        default: break
        }
    }
}

// Marco de cada página: título, volver, botón (i) y, si hace falta, un botón
// fijo abajo que nunca se esconde. Con encabezado propio, como las demás
// ventanas de la app: con el de iOS (NavigationStack), en el iPhone de Santiago
// respondían los botones de arriba y nada de lo de abajo.
struct ApneaPageFrame<C: View, F: View>: View {
    @Environment(\.pal) private var pal
    @Environment(\.apneaBack) private var back
    let title: String
    @ViewBuilder var content: C
    @ViewBuilder var foot: F
    @State private var info = false

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(spacing: 16) { content }
                    .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 24)
                    .frame(maxWidth: .infinity)
            }
            .closesKeyboard()
            foot
        }
        .background(pal.bg.ignoresSafeArea())
        .sheet(isPresented: $info) { ApneaInfoSheet() }
    }
    private var header: some View {
        HStack {
            Button { Haptics.tap(); back() } label: { icon("chevron.left") }.buttonStyle(.plain).accessibilityLabel("Volver")
            Spacer(minLength: 8)
            Text(title).font(.headline).lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            Button { info = true } label: { icon("info.circle") }.buttonStyle(.plain).accessibilityLabel("Seguridad y cómo funcionan las tablas")
        }
        .padding(.horizontal, 10).padding(.vertical, 4)
    }
    private func icon(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 19, weight: .semibold)).foregroundStyle(pal.accent)
            .frame(width: 48, height: 48).contentShape(Rectangle())
    }
}
extension ApneaPageFrame where F == EmptyView {
    init(title: String, @ViewBuilder content: () -> C) { self.init(title: title, content: content, foot: { EmptyView() }) }
}
private struct ApneaBackKey: EnvironmentKey { static let defaultValue: @MainActor () -> Void = {} }
extension EnvironmentValues { var apneaBack: @MainActor () -> Void { get { self[ApneaBackKey.self] } set { self[ApneaBackKey.self] = newValue } } }

// El botón Empezar, siempre a la vista.
struct ApneaStartBar: View {
    @Environment(\.pal) private var pal
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) { Text(title).font(.title3.weight(.heavy)).frame(minHeight: 60) }
            .buttonStyle(.primary)
            .padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 8)
            .background {
                LinearGradient(colors: [pal.bg.opacity(0), pal.bg, pal.bg], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea().allowsHitTesting(false)
            }
    }
}

// ---------- Menú ----------
struct ApneaMenu: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = ApneaStore.shared
    @ScaledMetric(relativeTo: .largeTitle) private var hero: CGFloat = 68
    @Binding var path: [ApneaPage]

    var body: some View {
        ApneaPageFrame(title: "Apnea") {
            record
            HStack(spacing: 12) {
                tile("trophy", "Prueba de récord", "Tu máximo") { path = [.record] }
                tile("list.bullet.rectangle", "Tablas", tablesNote) { path = [.tables] }
            }
            Button { path = [.history] } label: {
                Label("Historial", systemImage: "clock.arrow.circlepath").font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .glass(RoundedRectangle(cornerRadius: 18), interactive: true).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { path = [.manual] } label: {
                Text("Anotar récord").font(.subheadline.weight(.semibold)).foregroundStyle(pal.accent)
                    .frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private var record: some View {
        VStack(spacing: 4) {
            Text("Tu récord").font(.subheadline).foregroundStyle(pal.muted)
            Text(store.current.map { Apnea.time($0.sec) } ?? "—")
                .font(.system(size: hero, weight: .heavy, design: .rounded).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.5)
            Text(recordNote).font(.footnote).foregroundStyle(pal.muted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 18)
        .accessibilityElement(children: .combine)
    }
    private var recordNote: String {
        guard let r = store.current else { return "Aún no tenés récord" }
        let day = r.date.map(Dates.long) ?? ""
        guard let b = store.best, b.id != r.id else { return day }
        return "\(day) · mejor de siempre \(Apnea.time(b.sec))"
    }
    private var tablesNote: String {
        guard store.current != nil, let st = ApneaPlanStatus(store.data) else { return "CO2 y O2" }
        if let t = st.today { return "Hoy: \(t.rawValue.uppercased())" }
        return st.done != nil ? "Hecha hoy" : "CO2 y O2"
    }
    private func tile(_ symbol: String, _ title: String, _ note: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 34, weight: .medium)).foregroundStyle(pal.accent).frame(height: 42)
                Text(title).font(.headline).multilineTextAlignment(.center)
                Text(note).font(.footnote).foregroundStyle(pal.muted)
            }
            .padding(12).frame(maxWidth: .infinity, minHeight: 172)
            .glass(RoundedRectangle(cornerRadius: 24), interactive: true).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// ---------- Botón (i) ----------
struct ApneaInfoSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = ApneaStore.shared
    var body: some View {
        SheetPage("Sobre la apnea") {
            ApneaSafety()
            ForEach(ApneaType.allCases, id: \.self) { t in
                ApneaInfoItem(title: t.label, text: ApneaTexts.trains(t) + " " + ApneaTexts.how(t, record: store.current?.sec, prefs: store.data.prefs))
            }
            Button("Entendido") { dismiss() }.buttonStyle(.primary)
        }
    }
}
private struct ApneaInfoItem: View {
    @Environment(\.pal) private var pal
    let title: String, text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text(text).font(.subheadline).foregroundStyle(pal.muted).fixedSize(horizontal: false, vertical: true)
        }
    }
}
private struct ApneaSafety: View {
    @Environment(\.pal) private var pal
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(pal.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text(ApneaTexts.safetyTitle).font(.headline).foregroundStyle(pal.orange)
                Text(ApneaTexts.safety).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(pal.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(pal.orange.opacity(0.4), lineWidth: 1))
    }
}

// ---------- Prueba de récord ----------
struct ApneaRecordIntro: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = ApneaStore.shared
    var body: some View {
        ApneaPageFrame(title: "Prueba de récord") {
            Card(padding: 18) {
                ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("\(i + 1)").font(.headline.monospacedDigit()).foregroundStyle(pal.accent).frame(width: 18)
                        Text(s).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 4)
                }
            }
        } foot: {
            ApneaStartBar(title: "Empezar") { ApneaRunner.shared.startRecord() }
        }
    }
    private var steps: [LocalizedStringKey] {
        ["Sentate o acostate cómodo. Nada de agua.",
         "Respirá tranquilo \(Apnea.time(store.data.prefs.prepSec)) (podés saltarlo).",
         "Tomá aire y aguantá. Marcá la primera contracción si querés.",
         "Tocá **Respiré** en cuanto respirés."]
    }
}

struct ApneaManual: View {
    @Environment(\.pal) private var pal
    @Binding var path: [ApneaPage]
    @State private var minutes = 1
    @State private var seconds = 30
    @State private var saved = false                       // dos toques seguidos no guardan dos
    private var total: Int { minutes * 60 + seconds }
    private var valid: Bool { (10...900).contains(total) }
    var body: some View {
        ApneaPageFrame(title: "Anotar récord") {
            Text("Si ya sabés tu apnea máxima en seco, ponela en minutos y segundos.")
                .font(.subheadline).foregroundStyle(pal.muted).frame(maxWidth: .infinity, alignment: .leading)
            Card {
                HStack(spacing: 0) {
                    wheel("min", 0...15, $minutes)
                    wheel("s", 0...59, $seconds)
                }
            }
            if !valid { Text("Tiene que estar entre 0:10 y 15:00.").font(.footnote).foregroundStyle(pal.orange) }
        } foot: {
            ApneaStartBar(title: "Guardar \(Apnea.time(total))") {
                guard !saved else { return }
                saved = true
                ApneaStore.shared.update { $0.add(ApneaRecord(sec: Double(total), manual: true)) }
                Haptics.success()
                path.removeAll { $0 == .manual }
            }
            .disabled(!valid)
        }
        .onAppear {
            guard let s = ApneaStore.shared.current.map({ Int($0.sec) }) else { return }
            minutes = min(15, s / 60); seconds = s % 60
        }
    }
    private func wheel(_ unit: String, _ range: ClosedRange<Int>, _ value: Binding<Int>) -> some View {
        Picker(unit, selection: value) {
            ForEach(range, id: \.self) { Text("\($0) \(unit)").tag($0) }
        }
        .pickerStyle(.wheel).frame(maxWidth: .infinity).frame(height: 180).clipped()
    }
}
