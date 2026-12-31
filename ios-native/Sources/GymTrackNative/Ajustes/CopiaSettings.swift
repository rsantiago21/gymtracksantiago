// Copia de seguridad de lo que vive solo en este teléfono (fotos de progreso y
// comida). El archivo es el mismo de la web: ver Backup.
import GymTrackCore
import SwiftUI
import UniformTypeIdentifiers

struct CopiaSettings: View {
    @Environment(\.pal) private var pal
    @State private var busy = false
    @State private var file: File?
    @State private var picking = false
    @State private var note: (text: String, bad: Bool)?
    private struct File: Identifiable { let url: URL, text: String; var id: URL { url } }

    var body: some View {
        AjustesGroup("Copia de seguridad") {
            AjustesLabel(title: "Fotos de progreso y comida", note: "Están solo en este teléfono. Guardá una copia en Archivos o iCloud. La misma copia sirve en la web y acá")
            HStack(spacing: 10) {
                Button("Guardar copia", action: make).buttonStyle(.secondary)
                Button("Recuperar copia") { picking = true }.buttonStyle(.secondary)
            }
            .disabled(busy)
            if busy { ProgressView().controlSize(.small) }
            if let note { Text(note.text).font(.footnote).foregroundStyle(note.bad ? pal.danger : pal.text).fixedSize(horizontal: false, vertical: true) }
        }
        .sheet(item: $file, onDismiss: { if let f = made { note = (f.text, false); try? FileManager.default.removeItem(at: f.url); made = nil } }) { f in
            ShareSheet(items: [f.url]).presentationDetents([.medium, .large])
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.zip]) { r in
            if case .success(let u) = r { restore(u) }
        }
    }
    @State private var made: File?

    private func make() {
        guard FoodStore.shared.readable else { note = ("No se pudo leer la comida guardada. Probá de nuevo.", true); return }
        busy = true; note = nil
        let food = FoodStore.shared.log, photos = Fotos.shared.stored
        Task {
            do {
                // Leer y juntar las fotos puede tardar: fuera de la pantalla.
                let url = try await Task.detached(priority: .userInitiated) { () throws -> URL in
                    let data = try Backup.make(food: food, photos: photos.map { ($0.name, try Data(contentsOf: $0.url)) })
                    let u = FileManager.default.temporaryDirectory.appendingPathComponent(Backup.fileName())
                    try data.write(to: u, options: [.atomic, .completeFileProtection])
                    return u
                }.value
                let f = File(url: url, text: Backup.madeText(photos: photos.count, foods: food.entries.count))
                made = f; file = f
            } catch { note = ("No se pudo armar la copia. \(error.localizedDescription)", true) }
            busy = false
        }
    }
    private func restore(_ url: URL) {
        busy = true; note = nil
        Task {
            do {
                let c = try await Task.detached(priority: .userInitiated) { () throws -> Backup.Contents in
                    let open = url.startAccessingSecurityScopedResource()
                    defer { if open { url.stopAccessingSecurityScopedResource() } }
                    return try Backup.Contents(Data(contentsOf: url))
                }.value
                var m = Backup.Merged()
                guard FoodStore.shared.change({ m = Backup.merge(c.food, into: &$0) }) else { throw APIText(FoodStore.shared.error ?? "No se pudo guardar en el teléfono.") }
                let p = Fotos.shared.restore(c)
                note = (Backup.restoredText(photos: p.saved, failed: p.failed, m), p.failed > 0)
            } catch { note = (error.localizedDescription, true) }
            busy = false
        }
    }
}
