// Más: lo que no cabe en la barra de abajo.
import GymTrackCore
import SwiftUI

struct MasSheet: View {
    @ObservedObject private var store = Store.shared
    @State private var about = false

    var body: some View {
        SheetPage("Más", detents: [.fraction(0.7), .large]) {
            VStack(spacing: 0) {
                row("Historial", "clock.arrow.circlepath", .historial)
                row("Ejercicios", "list.bullet", .ejercicios)
                row("Perfil", "person", .perfil)
                row("Ajustes", "gearshape", .ajustes)
                row("Coach", "star", .coach)
                row("Calculadora", "function", .calculadora)
                if store.isAdmin { row("Admin", "key", .admin) }
                MasRow(title: "Acerca de", symbol: "info.circle", last: true) { about = true }
            }
        }
        .sheet(isPresented: $about) { AcercaSheet() }
        .task {
            guard Demo.on, ["acerca", "mas-ajustes"].contains(Demo.screen) else { return }
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            if Demo.screen == "acerca" { about = true } else { Router.shared.sheet = .ajustes }
        }
    }
    // La hoja se cambia por la otra.
    private func row(_ title: String, _ symbol: String, _ to: AppSheet) -> some View {
        MasRow(title: title, symbol: symbol) { Router.shared.sheet = to }
    }
}

private struct MasRow: View {
    @Environment(\.pal) private var pal
    let title: String, symbol: String
    var last = false
    let action: () -> Void
    var body: some View {
        Button { Haptics.tap(); action() } label: {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 20)).foregroundStyle(pal.accent).frame(width: 30)
                Text(title).font(.body.weight(.semibold))
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(pal.muted)
            }
            .padding(.vertical, 8).frame(minHeight: 56)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) { if !last { Rectangle().fill(pal.line).frame(height: 1).padding(.leading, 44) } }
        }
        .buttonStyle(.plain)
    }
}

// ---------- Acerca de ----------
struct AcercaSheet: View {
    var body: some View { SheetPage("Acerca de") { AcercaBody() } }
}

private struct AcercaBody: View {
    @Environment(\.pal) private var pal
    private var version: String {
        let i = Bundle.main.infoDictionary
        return "\(i?["CFBundleShortVersionString"] as? String ?? "—") (\(i?["CFBundleVersion"] as? String ?? "—"))"
    }
    var body: some View {
        VStack(spacing: 6) {
            LogoView().frame(width: 130).padding(.bottom, 4)
            HStack(spacing: 0) { Text("GYM"); Text("TRACK").foregroundStyle(pal.accent) }
                .font(.system(size: 34, weight: .black)).accessibilityElement(children: .combine)
            Text("Control de entrenamiento personal").font(.subheadline).foregroundStyle(pal.muted)
            Text("Versión \(version)").font(.footnote.monospacedDigit()).foregroundStyle(pal.muted)
            if let t = Firma.text { Text(t).font(.footnote).foregroundStyle(pal.muted).multilineTextAlignment(.center).padding(.top, 4) }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 14)

        Text("Créditos").font(.headline)
        Card {
            credit("Dibujos de los ejercicios", "Free Exercise DB, dominio público", "https://github.com/yuhonas/free-exercise-db")
            credit("Mapa satelital", "Apple, y EOxCloudless de EOX IT Services GmbH (con datos Copernicus Sentinel 2025 modificados), CC BY-NC-SA 4.0", "https://cloudless.eox.at")
            credit("Mapa de senderos", "OpenFreeMap y OpenMapTiles, con datos de los colaboradores de OpenStreetMap", "https://www.openstreetmap.org/copyright")
            credit("Relieve y altura", "Terrain Tiles en AWS", "https://registry.opendata.aws/terrain-tiles/")
            credit("Clima", "Open-Meteo.com, licencia CC BY 4.0", "https://open-meteo.com/")
            credit("Comida", "USDA FoodData Central", "https://fdc.nal.usda.gov/", last: true)
        }
        Text("Hecho para uso personal :)").font(.footnote).foregroundStyle(pal.muted).frame(maxWidth: .infinity)
    }
    private func credit(_ what: String, _ who: String, _ url: String, last: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Link(destination: URL(string: url)!) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(what).font(.subheadline.weight(.semibold)).foregroundStyle(pal.text)
                        Text(who).font(.footnote).foregroundStyle(pal.muted).multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right").font(.caption.bold()).foregroundStyle(pal.muted)
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            if !last { Divider().overlay(pal.line) }
        }
    }
}
