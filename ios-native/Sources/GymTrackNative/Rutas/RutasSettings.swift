import GymTrackCore
import SwiftUI

// Rutas dentro de Ajustes.
struct RutasSettings: View {
    @ObservedObject private var prefs = RutasPrefs.shared
    @Environment(\.pal) private var pal
    @State private var zones = false
    var body: some View {
        AjustesGroup("Rutas") {
            ForEach(Sport.allCases) { s in
                HStack {
                    Label(s.label, systemImage: s.symbol).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 8)
                    Segments(options: [(true, "Ritmo"), (false, "Velocidad")], selection: Binding(get: { prefs.pace(s) }, set: { prefs.setPace(s, $0) })).frame(width: 190)
                }
            }
            AjustesLine()
            AjustesLabel(title: "Si me salgo de la ruta que sigo", note: "Suena, vibra y avisa en la pantalla bloqueada")
            FueraDeRuta()
            AjustesLine()
            CorrerAvisos()
            AjustesLine()
            Toggle(isOn: $prefs.health) { AjustesLabel(title: "Guardar mis rutas en Salud", note: "Como entrenamiento, con su línea y su distancia") }.tint(pal.heat).frame(minHeight: 44)
            Toggle(isOn: $prefs.buttonNotice) { AjustesLabel(title: "Aviso con botón de Pausar", note: "Prendelo solo si el botón de la pantalla bloqueada no responde") }.tint(pal.heat).frame(minHeight: 44)
            Toggle(isOn: $prefs.videoCredit) { AjustesLabel(title: "Crédito en el video", note: "El del satélite, chiquito abajo en «Mapa plano». Si lo apagás, copialo en la descripción") }.tint(pal.heat).frame(minHeight: 44)
            AjustesLine()
            Button { zones = true } label: {
                HStack { AjustesLabel(title: "Mapas sin señal", note: "Las zonas bajadas en este teléfono"); Spacer(); Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(pal.muted) }.frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .sheet(isPresented: $zones) { SheetPage("Mapas sin señal") { ListaZonas() } }
    }
}
