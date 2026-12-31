// La pantalla principal: logo arriba, silueta fija, panel que sube desde
// abajo y la barra de secciones. Encima de la barra va, si hace falta, el
// cuadro del entreno en curso o el de la ruta que se está grabando.
import GymTrackCore
import SwiftUI

struct Shell: View {
    @ObservedObject private var store = Store.shared
    @ObservedObject private var router = Router.shared
    @ObservedObject private var stage = StageState.shared
    @ObservedObject private var training = WorkoutSession.shared
    @ObservedObject private var route = RouteSession.shared
    @ObservedObject private var intro = Intro.shared
    @Environment(\.pal) private var pal
    @State private var drag: CGFloat = 0
    @State private var dockHeight: CGFloat = 0

    private let bar: CGFloat = 64, peek: CGFloat = 72, round: CGFloat = 56

    var body: some View {
        GeometryReader { g in
            let bottom = max(g.safeAreaInsets.bottom, 10)
            let full = g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom
            let dock = dockHeight > 0 ? dockHeight + 8 : 0
            // Entrenando, en Entrenar el cuadro reemplaza al panel bajado.
            let training = training.isActive && router.section == .entrenar
            let downTop = training ? full : full - bar - bottom - dock - peek
            let upTop = full * 0.30
            let top = max(g.safeAreaInsets.top, min(full, (router.panelUp ? upTop : downTop) + drag))
            // Los botones redondos: fijos encima de la barra (o del cuadro de abajo). No siguen al panel.
            let gap: CGFloat = training ? max(dock, peek) : dock + 8
            let roundTop: CGFloat = full - bar - bottom - gap - round
            // Con la lista del entreno abierta taparían los ✓ de las series: ahí se esconden, como en la web.
            let roundOff = training && router.panelUp
            ZStack(alignment: .top) {
                pal.bg
                VStack(spacing: 0) {
                    topBar.padding(.top, g.safeAreaInsets.top).frame(height: 46 + g.safeAreaInsets.top).opacity(intro.ui)
                    StageView(widgets: widgets, lens: lens, panelUp: router.panelUp, lower: { move(false) }, footInset: training ? 64 : 0)
                }
                // Mismo alto en todas las secciones; solo se achica si hay un cuadro abajo.
                .frame(height: full - bar - bottom - (training ? max(dock, peek) : dock + peek))

                panel(height: full - top - bar - bottom)
                    .offset(y: top)
                    .opacity(intro.ui)
                    .zIndex(training && router.panelUp ? 3 : 1)

                floating.offset(y: roundTop)
                    .opacity(roundOff ? 0 : intro.ui)
                    .allowsHitTesting(!roundOff).accessibilityHidden(roundOff)
                    .zIndex(4)

                VStack(spacing: 8) {
                    Spacer()
                    docks
                        .background(GeometryReader { d in Color.clear.preference(key: HeightKey.self, value: d.size.height) })
                        .onPreferenceChange(HeightKey.self) { h in Task { @MainActor in if h != dockHeight { withAnimation(.easeOut(duration: 0.25)) { dockHeight = h } } } }
                    tabs.frame(height: bar - 8).padding(.horizontal, 14).padding(.bottom, bottom - 2)
                }
                .opacity(intro.ui)
                .zIndex(2)

                if intro.playing {
                    // Un toque la termina, igual que en la web.
                    Color.black.opacity(0.0001).contentShape(Rectangle()).onTapGesture { intro.skip() }
                        .accessibilityElement().accessibilityLabel("Abriendo GymTrack").accessibilityIdentifier("animacion-apertura")
                        .zIndex(7)
                }
                EntrenoHost().zIndex(8)
                if let t = router.toast { toast(t).padding(.top, g.safeAreaInsets.top + 8).zIndex(9) }
            }
            .frame(height: full, alignment: .top)
            .ignoresSafeArea()
        }
        .ignoresSafeArea(.keyboard)
        .animation(.spring(duration: 0.36, bounce: 0.12), value: router.panelUp)
        .animation(.spring(duration: 0.36, bounce: 0.12), value: training.isActive)
        .animation(.easeOut(duration: 0.2), value: router.toast)
        .sheet(item: $router.sheet) { SheetSwitch(sheet: $0) }
        .fullScreenCover(item: $router.full) { FullSwitch(full: $0) }
        .task { Firma.check(); if !Demo.on { await store.refresh() } }
        .task {
            await intro.play()
            await RouteSession.shared.askPermission()        // la ubicación, apenas se abre la app
        }
        // El mapa de Rutas se prepara desde Entrenar, para que abra sin esperar.
        .onChange(of: router.section) { _, s in
            guard s == .entrenar, !Demo.on else { return }
            Task { try? await Task.sleep(nanoseconds: 700_000_000); if router.section == .entrenar, router.full == nil { RutasMapa.shared.warm(); RutasMapa.shared.left() } }
        }
        .overlay { TourHost() }
    }

    private struct HeightKey: PreferenceKey {
        static var defaultValue: CGFloat { 0 }
        static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
    }

    private var widgets: [StageSlot: StageWidget] {
        switch router.section {
        case .inicio: return InicioStage.widgets()
        case .entrenar: return EntrenarStage.widgets()
        case .progreso: return ProgresoStage.widgets()
        case .rutinas: return RutinasStage.widgets()
        }
    }
    private var lens: StageLens {
        switch router.section {
        case .inicio: return InicioStage.lens()
        case .entrenar: return EntrenarStage.lens()
        case .progreso: return ProgresoStage.lens()
        case .rutinas: return RutinasStage.lens()
        }
    }

    private var topBar: some View {
        HStack(spacing: 0) {
            Text("GYM").fontWeight(.black); Text("TRACK").fontWeight(.black).foregroundStyle(pal.accent)
            Spacer()
            if router.section == .entrenar, let d = training.draft { WorkoutClock(draft: d).padding(.trailing, 10) }
            if !store.online {
                Label("Sin señal", systemImage: "wifi.slash").font(.caption).foregroundStyle(pal.muted)
            } else if store.loading {
                ProgressView().controlSize(.small)
            }
        }
        .font(.system(size: 16)).tracking(0.5)
        .padding(.horizontal, 16)
    }

    // ---------- Panel ----------
    private func panel(height: CGFloat) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 7) {
                Capsule().fill(pal.accent.opacity(0.8)).frame(width: 52, height: 5)
                HStack(spacing: 10) {
                    Image(systemName: "chevron.up").font(.footnote.bold()).foregroundStyle(pal.accent)
                        .rotationEffect(.degrees(router.panelUp ? 180 : 0))
                        .frame(width: 28, height: 28).background(pal.accent.opacity(0.16), in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text(training.isActive && router.section == .entrenar ? "Tu entreno" : router.section.title).font(.subheadline.bold())
                        if !router.panelUp { Text("Deslizá hacia arriba para ver más").font(.caption2).foregroundStyle(pal.muted) }
                    }
                    .lineLimit(1).minimumScaleFactor(0.75)
                }
                .padding(.horizontal, router.panelUp ? 16 : round + 24)      // a los lados flotan Coach y Calculadora
            }
            .dynamicTypeSize(...DynamicTypeSize.xLarge)      // alto fijo: con letra gigante se cortaba
            .padding(.top, 8).frame(maxWidth: .infinity).frame(height: peek - 6, alignment: .top)
            .contentShape(Rectangle())
            .onTapGesture { move(!router.panelUp) }
            .gesture(dragGesture)
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
            .accessibilityLabel(router.panelUp ? "Bajar el panel" : "Subir el panel")

            PanelScroll(enabled: router.panelUp, pulled: { move(false) }) {
                SectionPanel(section: router.section)
                    .padding(.horizontal, 16)
                    // Que ni los botones redondos ni un cuadro abajo (ruta o entreno en curso) tapen lo último.
                    .padding(.bottom, training.isActive && router.section == .entrenar ? 28 : round + 28 + (dockHeight == 0 ? 0 : dockHeight + 8))
            }
            .id(router.section)
            .overlay { if !router.panelUp { Color.black.opacity(0.0001).onTapGesture { move(true) }.gesture(dragGesture) } }
        }
        .frame(height: max(0, height), alignment: .top)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24)
                .fill(router.panelUp ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(.clear))
            UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24).fill(pal.bg.opacity(router.panelUp ? 0.62 : 0.7))
        }
        .overlay(alignment: .top) {
            UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24)
                .strokeBorder(LinearGradient(colors: [pal.accent.opacity(0.55), .clear], startPoint: .top, endPoint: .init(x: 0.5, y: 0.12)), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24))
    }
    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .onChanged { v in drag = router.panelUp ? max(-60, v.translation.height) : min(20, v.translation.height) }
            .onEnded { v in
                let far = v.translation.height + v.predictedEndTranslation.height * 0.4
                withAnimation(.spring(duration: 0.36, bounce: 0.12)) { drag = 0; if abs(far) > 40 { router.panelUp = far < 0 } }
            }
    }
    private func move(_ up: Bool) { Keyboard.close(); withAnimation(.spring(duration: 0.36, bounce: 0.12)) { drag = 0; router.panelUp = up } }

    // ---------- Abajo ----------
    @ViewBuilder private var docks: some View {
        VStack(spacing: 8) {
            if route.isOn { RouteBar() }
            if training.isActive { WorkoutDock() }
        }
        .padding(.horizontal, 10)
    }
    // Coach y Calculadora, redondos y flotando como en la web.
    private var floating: some View {
        HStack {
            floater("star", "Coach") { router.sheet = .coach }
            Spacer()
            floater("plus.forwardslash.minus", "Calculadora") { router.sheet = .calculadora }
        }
        .padding(.horizontal, 16)
    }
    private func floater(_ symbol: String, _ say: String, _ run: @escaping () -> Void) -> some View {
        Button { Haptics.tap(); Keyboard.close(); run() } label: {
            // Borde y brillo del color de la app, para que se noten encima de cualquier cosa.
            Image(systemName: symbol).font(.system(size: 23, weight: .semibold)).foregroundStyle(pal.accent)
                .shadow(color: pal.accent.opacity(0.5), radius: 4)
                .frame(width: round, height: round)
                .background(pal.accent.opacity(0.14), in: Circle())
                .background(pal.bg.opacity(0.4), in: Circle())
                .glass(Circle(), interactive: true)
                .overlay(Circle().strokeBorder(pal.accent, lineWidth: 1.5))
                .shadow(color: pal.accent.opacity(0.35), radius: 10)
                .contentShape(Circle())
        }
        .buttonStyle(.plain).accessibilityLabel(say)
    }
    private var tabs: some View {
        HStack(spacing: 0) {
            ForEach(AppSection.allCases) { s in
                tab(s.title, s.symbol, on: router.section == s) { Haptics.tap(); Keyboard.close(); router.go(s) }
            }
            tab("Más", "ellipsis", on: router.sheet == .mas) { Haptics.tap(); router.sheet = .mas }
        }
        .padding(.horizontal, 6).frame(maxHeight: .infinity)
        .glass(Capsule())
    }
    private func tab(_ title: String, _ symbol: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 19, weight: on ? .bold : .regular)).frame(height: 22)
                Text(title).font(.system(size: 11, weight: on ? .bold : .medium))
            }
            .foregroundStyle(on ? pal.accent : pal.text.opacity(0.75))
            .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
    private func toast(_ t: String) -> some View {
        Text(t).font(.subheadline.weight(.semibold)).multilineTextAlignment(.center)
            .padding(.horizontal, 18).padding(.vertical, 12).glass(Capsule())
            .padding(.horizontal, 24).transition(.move(edge: .top).combined(with: .opacity))
            .onTapGesture { router.toast = nil }
    }
}

// Lista del panel: si ya está arriba de todo y se jala hacia abajo, lo baja.
private struct PanelScroll<C: View>: View {
    let enabled: Bool
    let pulled: () -> Void
    @ViewBuilder let content: C
    @State private var fired = false
    var body: some View {
        ScrollView {
            content.background(ScrollYOld(changed: moved))
        }
        .modifier(ScrollY(changed: moved))
        .scrollDisabled(!enabled)
        .closesKeyboard()
    }
    private func moved(_ y: CGFloat) {
        if y < -74, !fired, enabled { fired = true; pulled() } else if y > -4 { fired = false }
    }
}
