// Piezas de pantalla que usan todas las secciones, para que todo se vea igual.
import GymTrackCore
import SwiftUI
import UIKit

// ---------- Vidrio ----------
// Liquid Glass de Apple desde iOS 26; en iPhone más viejos, material borroso.
// No usarlo en los botones alrededor del cuerpo (Santiago los prefiere sin círculo).
struct Glass<S: Shape>: ViewModifier {
    @Environment(\.pal) private var pal
    var shape: S
    var tint: Color?
    var interactive: Bool
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.tint(tint).interactive(interactive), in: shape)
        } else {
            content
                .background(tint.map { AnyShapeStyle($0.opacity(0.35)) } ?? AnyShapeStyle(.clear), in: shape)
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(Color.white.opacity(pal.isLight ? 0.6 : 0.18), lineWidth: 1))
                .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
        }
    }
}
extension View {
    func glass<S: Shape>(_ shape: S = Capsule(), tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(Glass(shape: shape, tint: tint, interactive: interactive))
    }
}

// ---------- Tarjetas y títulos ----------
struct Card<C: View>: View {
    @Environment(\.pal) private var pal
    var padding: CGFloat = 14
    @ViewBuilder var content: C
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(pal.panel.opacity(0.86), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(pal.line, lineWidth: 1))
    }
}

struct SectionTitle: View {
    @Environment(\.pal) private var pal
    let text: String
    var note: String?
    init(_ text: String, note: String? = nil) { self.text = text; self.note = note }
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text).font(.title3.bold())
            Spacer(minLength: 8)
            if let note { Text(note).font(.footnote).foregroundStyle(pal.muted) }
        }
    }
}

struct EmptyNote: View {
    @Environment(\.pal) private var pal
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.subheadline).foregroundStyle(pal.muted).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity).padding(.vertical, 18)
    }
}

// Dato con su nombre arriba: "Series" / "42".
struct StatCell: View {
    @Environment(\.pal) private var pal
    let label: String, value: String
    var sub: String?
    var subColor: Color?
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(pal.muted)
            Text(value).font(.title3.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
            if let sub { Text(sub).font(.caption2).foregroundStyle(subColor ?? pal.muted) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// ---------- Botones ----------
struct PrimaryButton: ButtonStyle {
    @Environment(\.pal) private var pal
    @Environment(\.isEnabled) private var enabled
    var wide = true
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.headline).lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, 18).frame(maxWidth: wide ? .infinity : nil, minHeight: 50)
            .foregroundStyle(pal.onAccent)
            .background(pal.accent.opacity(enabled ? 1 : 0.4), in: RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle())
            .scaleEffect(c.isPressed ? 0.97 : 1).animation(.easeOut(duration: 0.12), value: c.isPressed)
    }
}
struct SecondaryButton: ButtonStyle {
    @Environment(\.pal) private var pal
    var wide = true
    var danger = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, 14).frame(maxWidth: wide ? .infinity : nil, minHeight: 44)
            .foregroundStyle(danger ? pal.danger : pal.text)
            .background(pal.panel2, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(pal.line, lineWidth: 1))
            .contentShape(Rectangle())
            .opacity(c.isPressed ? 0.7 : 1)
    }
}
extension ButtonStyle where Self == PrimaryButton { static var primary: PrimaryButton { PrimaryButton() } }
extension ButtonStyle where Self == SecondaryButton {
    static var secondary: SecondaryButton { SecondaryButton() }
    static var danger: SecondaryButton { SecondaryButton(danger: true) }
}

// Botones para elegir uno entre pocos (kg / lb, 7 / 30 / 90 días...).
struct Segments<T: Hashable>: View {
    @Environment(\.pal) private var pal
    let options: [(T, String)]
    @Binding var selection: T
    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { value, label in
                let on = value == selection
                Button { selection = value; Haptics.tap() } label: {
                    Text(label).font(.footnote.weight(on ? .bold : .medium)).lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(on ? pal.onAccent : pal.muted)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background(on ? pal.accent : .clear, in: Capsule())
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(pal.panel2, in: Capsule())
        .overlay(Capsule().stroke(pal.line, lineWidth: 1))
    }
}

// ---------- Escribir ----------
// Número con coma o punto. Sin barra arriba del teclado: se cierra tocando
// afuera o deslizando la pantalla (ver .closesKeyboard()).
struct NumberField: View {
    @Environment(\.pal) private var pal
    let placeholder: String
    @Binding var value: Double?
    var integer = false
    var width: CGFloat? = nil
    var limit: Double? = nil                 // si se escribe más, queda en esto
    @State private var text = ""
    @FocusState private var focused: Bool
    var body: some View {
        TextField(placeholder, text: $text)
            .keyboardType(integer ? .numberPad : .decimalPad)
            .multilineTextAlignment(.center)
            .font(.body.weight(.semibold).monospacedDigit())
            .focused($focused)
            .frame(width: width).frame(minHeight: 44)
            .background(pal.panel2, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(focused ? pal.accent : pal.line, lineWidth: 1))
            .onAppear { text = show(value) }
            .onChange(of: text) { _, typed in
                let t = SetText.typed(typed, integer: integer)      // sin segunda coma ni números enormes
                if t != typed { text = t; return }
                let v = Num.parse(t)
                let new = integer ? v.map { $0.rounded(.towardZero) } : v
                if new != value { value = new }
                if let limit, let new, new > limit { text = show(limit) }      // quien lo recibe ya lo bajó
            }
            .onChange(of: value) { _, v in if !focused || Num.parse(text) != v { text = show(v) } }
    }
    private func show(_ v: Double?) -> String { v.map { Num.text($0, max: integer ? 0 : 2) } ?? "" }
}

struct TextBox: ViewModifier {
    @Environment(\.pal) private var pal
    func body(content: Content) -> some View {
        content.padding(12).background(pal.panel2, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(pal.line, lineWidth: 1))
    }
}
extension View {
    // Aspecto de los campos de texto: TextField("Nombre", text: $x).box()
    func box() -> some View { modifier(TextBox()) }
    // Tocar un lugar vacío o deslizar cierra el teclado.
    func closesKeyboard() -> some View {
        scrollDismissesKeyboard(.interactively)
            .background(Color.black.opacity(0.0001).onTapGesture { Keyboard.close() })
    }
}
enum Keyboard {
    @MainActor static func close() { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
}

// ---------- Cuánto se bajó una lista ----------
// Negativo al jalar más allá del tope. Desde iOS 18 lo dice la propia lista.
struct ScrollY: ViewModifier {
    let changed: (CGFloat) -> Void
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollGeometryChange(for: CGFloat.self, of: { g in g.contentOffset.y + g.contentInsets.top }, action: { _, y in changed(y) })
        } else {
            content
        }
    }
}
// Lo mismo en iOS 17: va de fondo en el contenido de la lista.
struct ScrollYOld: View {
    let changed: (CGFloat) -> Void
    @State private var start: CGFloat?
    var body: some View {
        if #available(iOS 18.0, *) { Color.clear } else {
            GeometryReader { g in
                Color.clear.onChange(of: g.frame(in: .global).minY, initial: true) { _, y in
                    if start == nil { start = y }
                    changed((start ?? y) - y)
                }
            }
        }
    }
}

// ---------- Hojas ----------
// Contenido de una ventana que sube desde abajo, con título y Cerrar.
//   .sheet(isPresented: $x) { SheetPage("Metas") { ... } }
struct SheetPage<C: View>: View {
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    let title: String
    var detents: Set<PresentationDetent>
    let content: C
    init(_ title: String, detents: Set<PresentationDetent> = [.large], @ViewBuilder content: () -> C) {
        self.title = title; self.detents = detents; self.content = content()
    }
    var body: some View {
        SheetBody(title: title, dismiss: { dismiss() }) { content }
            .toasts()
            .themed()
            .presentationDetents(detents)
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(26)
    }
}
// El aviso corto de Router.say. Las ventanas tapan el de la pantalla principal:
// cada una lo muestra arriba (.toasts()).
struct ToastPill: View {
    let text: String
    var body: some View {
        Text(text).font(.subheadline.weight(.semibold)).multilineTextAlignment(.center)
            .padding(.horizontal, 18).padding(.vertical, 12).glass(Capsule())
            .padding(.horizontal, 24).transition(.move(edge: .top).combined(with: .opacity))
            .onTapGesture { Router.shared.toast = nil }
    }
}
private struct Toasts: ViewModifier {
    @ObservedObject private var router = Router.shared
    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) { if let t = router.toast { ToastPill(text: t).padding(.top, 14) } }
            .animation(.easeOut(duration: 0.2), value: router.toast)
    }
}
extension View { func toasts() -> some View { modifier(Toasts()) } }

private struct SheetBody<C: View>: View {
    @Environment(\.pal) private var pal
    let title: String
    let dismiss: () -> Void
    @ViewBuilder let content: C
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title).font(.title2.bold()).lineLimit(2)
                Spacer()
                Button(action: dismiss) {
                    Image(systemName: "xmark").font(.subheadline.bold()).frame(width: 36, height: 36).background(pal.panel2, in: Circle())
                }
                .buttonStyle(.plain).accessibilityLabel("Cerrar")
            }
            .padding(.horizontal, 18).padding(.top, 22).padding(.bottom, 10)
            .contentShape(Rectangle()).onTapGesture { Keyboard.close() }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) { content }
                    .padding(.horizontal, 18).padding(.bottom, 28)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .closesKeyboard()
        }
        .background(pal.bg.ignoresSafeArea())
    }
}

// ---------- Otros ----------
enum Haptics {
    @MainActor static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    @MainActor static func thump() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    @MainActor static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
}

// Que la pantalla no se apague mientras alguien lo pida (entreno, apnea, ruta, video).
@MainActor
enum KeepAwake {
    private static var who: Set<String> = []
    static func set(_ name: String, _ on: Bool) {
        if on { who.insert(name) } else { who.remove(name) }
        UIApplication.shared.isIdleTimerDisabled = !who.isEmpty
    }
}

// Barra de avance.
struct Bar: View {
    @Environment(\.pal) private var pal
    var value: Double                       // 0...1
    var color: Color?
    var height: CGFloat = 8
    var body: some View {
        GeometryReader { g in
            Capsule().fill(pal.line)
            Capsule().fill(color ?? pal.accent).frame(width: g.size.width * max(0, min(1, value.isFinite ? value : 0)))
        }
        .frame(height: height)
    }
}

// Menú de compartir del iPhone.
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
