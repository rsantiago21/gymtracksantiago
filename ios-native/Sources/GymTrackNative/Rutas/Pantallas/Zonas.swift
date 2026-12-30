// Mapas para usar sin señal: alrededor de una ruta o de lo que se ve.
import GymTrackCore
import SwiftUI

private struct Tamano: View {
    @Environment(\.pal) private var pal
    let box: GeoBox, satellite: Bool
    var body: some View {
        let e = MapEstimate(box, satellite: satellite)
        Text(e.text).font(.subheadline).foregroundStyle(e.fits ? pal.muted : pal.orange)
    }
}

// Mapa alrededor de una ruta, con margen ajustable.
struct MapaDeRuta: View {
    let route: Route
    @Environment(\.pal) private var pal
    @State private var km = 1.0
    @State private var sat = true
    @State private var started = false
    var body: some View {
        SheetPage(started ? "Mapas sin señal" : "Mapa sin señal para esta ruta", detents: [.medium, .large]) {
            if started { ListaZonas() }
            else if let b = Geo.bounds(route.segments, waypoints: route.waypoints) {
                let box = b.expanded(km: km)
                Text("Baja el mapa, los senderos y las curvas de nivel alrededor de la ruta.").font(.subheadline).foregroundStyle(pal.muted)
                Segments(options: [(0.5, "0,5 km"), (1, "1 km"), (2, "2 km"), (5, "5 km")], selection: $km)
                Toggle(isOn: $sat) { Text("Incluir satélite").font(.subheadline.weight(.semibold)) }.tint(pal.heat)
                Tamano(box: box, satellite: sat)
                Button { ZonasMapa.shared.start(MapArea(id: route.id, name: route.name, box: box, satellite: sat)); started = true } label: { Label("Descargar", systemImage: "square.and.arrow.down") }
                    .buttonStyle(.primary).disabled(!MapEstimate(box, satellite: sat).fits)
            }
        }
    }
}

struct ZonasSheet: View {
    let view: GeoBox?
    @Environment(\.pal) private var pal
    @State private var name = ""
    @State private var sat = true
    @State private var started = false
    var body: some View {
        SheetPage("Mapas sin señal") {
            Text("Acercá el mapa de Rutas a la zona que querés y bajala. Funciona sin señal.").font(.subheadline).foregroundStyle(pal.muted)
            if let b = view, !started {
                TextField("Nombre de la zona (ej. Corcovado)", text: $name).box()
                Toggle(isOn: $sat) { Text("Incluir satélite").font(.subheadline.weight(.semibold)) }.tint(pal.heat)
                Tamano(box: b, satellite: sat)
                Button {
                    let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    ZonasMapa.shared.start(MapArea(name: n.isEmpty ? "Zona" : n, box: b, satellite: sat)); started = true; Keyboard.close()
                } label: { Label("Descargar lo que se ve", systemImage: "square.and.arrow.down") }
                .buttonStyle(.primary).disabled(!MapEstimate(b, satellite: sat).fits)
            }
            SectionTitle("Zonas bajadas")
            ListaZonas()
        }
    }
}

struct ListaZonas: View {
    @ObservedObject private var zones = ZonasMapa.shared
    @Environment(\.pal) private var pal
    @State private var delete: MapArea?
    var body: some View {
        VStack(spacing: 10) {
            if zones.areas.isEmpty { EmptyNote("Todavía no hay zonas bajadas.") }
            ForEach(zones.areas) { a in
                Card {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(a.name).font(.subheadline.bold())
                            Text(status(a)).font(.caption).foregroundStyle(a.status == .ready ? pal.green : pal.muted)
                            if let e = a.error { Text(e).font(.caption).foregroundStyle(pal.orange) }
                        }
                        Spacer()
                        if a.status == .downloading { small("Pausar", pal.text) { zones.pause(a.id) } } else if a.status != .ready { small("Seguir", pal.accent) { zones.resume(a.id) } }
                        small("Borrar", pal.danger) { delete = a }
                    }
                    if a.status == .downloading { Bar(value: Double(a.done + a.failed) / Double(max(1, a.total)), height: 5) }
                }
            }
        }
        .alert("¿Borrar esta zona?", isPresented: Binding(get: { delete != nil }, set: { if !$0 { delete = nil } }), presenting: delete) { a in
            Button("Cancelar", role: .cancel) {}
            Button("Borrar", role: .destructive) { zones.delete(a.id) }
        } message: { Text("\($0.name) deja de estar para usar sin señal.") }
    }
    private func small(_ t: String, _ c: Color, _ run: @escaping () -> Void) -> some View {
        Button(t) { Haptics.tap(); run() }.buttonStyle(.plain).font(.footnote.weight(.semibold)).foregroundStyle(c).frame(minWidth: 44, minHeight: 44)
    }
    private func status(_ a: MapArea) -> String {
        let s: String
        switch a.status {
        case .downloading: s = "Bajando \(min(100, Int(Double(a.done + a.failed) / Double(max(1, a.total)) * 100))) %"
        case .ready: s = "Lista"
        case .paused: s = "En pausa"
        case .partial: s = "Incompleta"
        case .limit: s = "Llegó al límite"
        case .error: s = "Error"
        }
        return "\(s) · \(MapEstimate.mb(a.bytes))\(a.satellite ? " · con satélite" : "")"
    }
}
