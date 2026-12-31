// Los widgets dibujados, con los colores que él eligió en Ajustes. Están acá, y
// no en la extensión, para poder sacarles fotos desde la app en las pruebas.
import GymTrackCore
import SwiftUI
import WidgetKit

public struct WidgetLook {
    public let bg, panel, line, text, muted, accent, onAccent, green: Color
    public init(theme t: String, accent hex: String, scheme: ColorScheme) {
        let theme = t == "auto" ? (scheme == .dark ? "dark" : "light") : ["light", "dark", "black"].contains(t) ? t : "black"
        func c(_ h: String) -> Color { let v = RGB(hex: h); return Color(.sRGB, red: v.r / 255, green: v.g / 255, blue: v.b / 255) }
        let a = ThemeColors.accent(hex, theme: theme), light = theme == "light"
        // Los mismos tonos que Palette (Theme.swift).
        bg = c(light ? "#f2f4f7" : theme == "black" ? "#000000" : "#0e1116")
        panel = c(light ? "#ffffff" : theme == "black" ? "#161618" : "#1f242c")
        line = c(light ? "#d3d8df" : theme == "black" ? "#3a3a3e" : "#3a4048")
        text = c(light ? "#0b0d10" : "#f2f4f7"); muted = c(light ? "#6b7280" : "#89929d")
        accent = c(a.accent); onAccent = c(a.contrast); green = c(light ? "#15803d" : "#4ade80")
    }
}

public enum WidgetSize: Sendable { case small, medium, circle, rectangle, inline }

// Lo que hace falta para dibujar cualquiera: los datos (nil = la app todavía no dejó nada) y el día.
public struct WidgetContent {
    public let snapshot: WidgetSnapshot?, date: Date
    public init(snapshot: WidgetSnapshot?, date: Date) { self.snapshot = snapshot; self.date = date }
    var ready: WidgetSnapshot? { snapshot.flatMap { $0.signedIn ? $0 : nil } }
    func look(_ scheme: ColorScheme) -> WidgetLook { WidgetLook(theme: snapshot?.theme ?? "black", accent: snapshot?.accent ?? "#0ee8e1", scheme: scheme) }
    var missing: String { snapshot == nil ? "Abrí GymTrack una vez para ver tus datos acá." : "Entrá a tu cuenta en GymTrack." }
}

public struct WidgetBackground: View {
    @Environment(\.colorScheme) private var scheme
    let content: WidgetContent
    public init(_ content: WidgetContent) { self.content = content }
    public var body: some View { content.look(scheme).bg }
}

// ---------- Hoy ----------
public struct TodayWidgetView: View {
    @Environment(\.colorScheme) private var scheme
    let content: WidgetContent, size: WidgetSize
    public init(_ content: WidgetContent, size: WidgetSize) { self.content = content; self.size = size }

    public var body: some View {
        let look = content.look(scheme)
        if let day = content.ready?.day(content.date) {
            switch size {
            case .inline: Label(day.kind == .training ? "Hoy: \(day.title)" : day.title, systemImage: symbol(day))
            case .rectangle: rectangle(day)
            case .medium:
                HStack(alignment: .top, spacing: 14) {
                    main(day, look)
                    side(day, look).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            default: main(day, look)
            }
        } else { MissingView(text: content.missing, size: size, look: look) }
    }
    private func symbol(_ d: WidgetSnapshot.Day) -> String {
        switch d.kind { case .done: return "checkmark.circle.fill"; case .training: return "dumbbell.fill"; case .apnea: return "lungs.fill"; case .rest: return "moon.zzz.fill" }
    }
    private func main(_ d: WidgetSnapshot.Day, _ look: WidgetLook) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: symbol(d)).font(.system(size: 13, weight: .bold))
                Text(d.eyebrow).font(.system(size: 11, weight: .heavy)).tracking(0.8)
            }
            .foregroundStyle(d.kind == .done ? look.green : d.kind == .rest ? look.muted : look.accent).widgetAccentable()
            Text(d.title).font(.system(size: 21, weight: .bold)).foregroundStyle(look.text).lineLimit(2).minimumScaleFactor(0.7)
            Text(d.detail).font(.system(size: 13, weight: .medium)).foregroundStyle(look.muted).lineLimit(2).minimumScaleFactor(0.85)
            Spacer(minLength: 0)
            if let a = d.apneaLine {
                Label { Text(a).lineLimit(1).minimumScaleFactor(0.8) } icon: { Image(systemName: a == "Apnea hecha" ? "checkmark" : "lungs.fill") }
                    .labelStyle(TightLabel())
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(a == "Apnea hecha" ? look.muted : look.text)
            } else if d.kind == .training, size == .small {
                Text("Ver y empezar").font(.system(size: 12, weight: .bold)).foregroundStyle(look.accent).widgetAccentable()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }
    // A la derecha del mediano: los ejercicios de hoy, o la semana si no hay.
    @ViewBuilder private func side(_ d: WidgetSnapshot.Day, _ look: WidgetLook) -> some View {
        if d.kind == .training, !d.exercises.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                // Con uno más que los que caben, el último renglón dice cuántos faltan.
                let show = d.exercises.count > 5 ? 4 : 5
                ForEach(Array(d.exercises.prefix(show).enumerated()), id: \.offset) { _, name in
                    HStack(spacing: 7) {
                        RoundedRectangle(cornerRadius: 1.5).fill(look.accent).frame(width: 3, height: 13).widgetAccentable()
                        Text(name).font(.system(size: 13, weight: .medium)).foregroundStyle(look.text).lineLimit(1)
                    }
                }
                if d.exercises.count > show { Text("y \(d.exercises.count - show) más").font(.system(size: 12)).foregroundStyle(look.muted).padding(.leading, 10) }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("Semana: \(d.countText)").font(.system(size: 13, weight: .semibold)).foregroundStyle(look.text)
                WeekDots(day: d, look: look, big: false)
                if d.kind != .rest, !d.next.isEmpty { Text(d.next).font(.system(size: 12)).foregroundStyle(look.muted).lineLimit(2) }
            }
        }
    }
    // Pantalla bloqueada: iOS pone el color.
    private func rectangle(_ d: WidgetSnapshot.Day) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Label { Text(d.eyebrow).font(.system(size: 12, weight: .bold)) } icon: { Image(systemName: symbol(d)).font(.system(size: 11)) }.labelStyle(TightLabel()).widgetAccentable()
            Text(d.title).font(.headline).lineLimit(1).minimumScaleFactor(0.75)
            Text(d.apneaLine.map { d.kind == .training ? "\(d.detail) · Apnea" : $0 } ?? d.detail).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// ---------- Tu semana ----------
public struct WeekWidgetView: View {
    @Environment(\.colorScheme) private var scheme
    let content: WidgetContent, size: WidgetSize
    public init(_ content: WidgetContent, size: WidgetSize) { self.content = content; self.size = size }

    public var body: some View {
        let look = content.look(scheme)
        if let d = content.ready?.day(content.date) {
            if size == .circle {
                Gauge(value: min(1, Double(d.count) / Double(d.goal))) { Image(systemName: "dumbbell.fill") } currentValueLabel: { Text("\(d.count)/\(d.goal)") }
                    .gaugeStyle(.accessoryCircular).widgetAccentable()
                    .accessibilityLabel("Entrenos de esta semana").accessibilityValue(d.countText)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Text("TU SEMANA").font(.system(size: 11, weight: .heavy)).tracking(0.8).foregroundStyle(look.accent).widgetAccentable()
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text("\(d.count)").font(.system(size: 36, weight: .bold).monospacedDigit()).foregroundStyle(look.text)
                        Text("de \(d.goal)\(size == .medium ? " entrenos" : "")").font(.system(size: 15, weight: .semibold)).foregroundStyle(look.muted)
                        if size == .medium { Spacer(minLength: 4); streak(d, look) }
                    }
                    .padding(.top, 1)
                    Spacer(minLength: 4)
                    WeekDots(day: d, look: look, big: size == .medium)
                    if size == .small { Spacer(minLength: 4); streak(d, look) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        } else { MissingView(text: content.missing, size: size, look: look) }
    }
    @ViewBuilder private func streak(_ d: WidgetSnapshot.Day, _ look: WidgetLook) -> some View {
        if d.count >= d.goal {
            Label { Text("Meta cumplida") } icon: { Image(systemName: "checkmark.circle.fill") }.labelStyle(TightLabel())
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(look.green).lineLimit(1).minimumScaleFactor(0.8).widgetAccentable()
        } else {
            Text(d.streakText.isEmpty ? "Empezá esta semana" : d.streakText).font(.system(size: 12, weight: .semibold)).foregroundStyle(look.muted).lineLimit(1).minimumScaleFactor(0.8)
        }
    }
}

// Los siete días: lleno = entrenaste, borde = hay rutina ese día, punto = libre.
struct WeekDots: View {
    @Environment(\.widgetRenderingMode) private var mode
    let day: WidgetSnapshot.Day, look: WidgetLook, big: Bool
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(day.week.enumerated()), id: \.offset) { i, m in
                VStack(spacing: 4) {
                    Text(m.letter).font(.system(size: big ? 12 : 10, weight: m.today ? .heavy : .medium)).foregroundStyle(m.today ? look.text : look.muted)
                    ZStack {
                        if m.done {
                            RoundedRectangle(cornerRadius: big ? 7 : 5).fill(look.accent.opacity(mode == .fullColor ? 1 : 0.35)).widgetAccentable()
                            Image(systemName: "checkmark").font(.system(size: big ? 13 : 9, weight: .black)).foregroundStyle(mode == .fullColor ? look.onAccent : look.text)
                        } else if m.planned {
                            RoundedRectangle(cornerRadius: big ? 7 : 5).strokeBorder(m.today ? look.accent : look.line, lineWidth: m.today ? 2 : 1.5).widgetAccentable(m.today)
                        } else {
                            Circle().fill(m.today ? look.accent : look.line).frame(width: 5, height: 5).widgetAccentable(m.today)
                        }
                    }
                    .frame(width: big ? 28 : 16, height: big ? 28 : 16)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement().accessibilityLabel("\(m.label): \(m.done ? "entrenaste" : m.planned ? "hay rutina" : "libre")")
            }
        }
    }
}

// ---------- Accesos ----------
public struct ShortcutsWidgetView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var mode
    let content: WidgetContent, size: WidgetSize
    public init(_ content: WidgetContent, size: WidgetSize) { self.content = content; self.size = size }

    static let items: [(WidgetLink, String, String)] = [
        (.hoy, "Entrenar", "dumbbell.fill"), (.rutas, "Rutas", "point.topleft.down.to.point.bottomright.curvepath"), (.apnea, "Apnea", "lungs.fill"), (.comida, "Comida", "fork.knife"),
    ]
    public var body: some View {
        let look = content.look(scheme)
        if size == .circle {
            ZStack { AccessoryWidgetBackground(); Image(systemName: Self.items[1].2).font(.system(size: 24, weight: .semibold)).widgetAccentable() }
                .accessibilityLabel("Abrir Rutas")
        } else {
            HStack(spacing: 8) {
                ForEach(Self.items, id: \.1) { link, name, symbol in
                    Link(destination: link.url) {
                        VStack(spacing: 9) {
                            Image(systemName: symbol).font(.system(size: 23, weight: .semibold)).foregroundStyle(look.accent).frame(height: 28).widgetAccentable()
                            Text(name).font(.system(size: 12, weight: .semibold)).foregroundStyle(look.text).lineLimit(1).minimumScaleFactor(0.75)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(look.panel.opacity(mode == .fullColor ? 1 : 0.15), in: RoundedRectangle(cornerRadius: 16))
                    }
                    .accessibilityLabel("Abrir \(name)")
                }
            }
        }
    }
}

private struct MissingView: View {
    let text: String, size: WidgetSize, look: WidgetLook
    var body: some View {
        switch size {
        case .circle: ZStack { AccessoryWidgetBackground(); Image(systemName: "dumbbell.fill").font(.title3) }.accessibilityLabel(text)
        case .inline: Label("GymTrack", systemImage: "dumbbell.fill")
        case .rectangle: Text(text).font(.caption).frame(maxWidth: .infinity, alignment: .leading)
        default:
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "dumbbell.fill").font(.title2).foregroundStyle(look.accent).widgetAccentable()
                Text(text).font(.system(size: 14, weight: .medium)).foregroundStyle(look.text).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

private struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View { HStack(spacing: 4) { configuration.icon; configuration.title } }
}
