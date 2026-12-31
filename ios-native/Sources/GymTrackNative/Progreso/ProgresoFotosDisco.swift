// Fotos de progreso: viven SOLO en este teléfono, separadas por cuenta y
// cifradas mientras está bloqueado. No se suben a ningún lado (igual que en la web).
import AVFoundation
import GymTrackCore
import ImageIO
import SwiftUI
import UIKit

@MainActor
final class Fotos: ObservableObject {
    static let shared = Fotos()
    @Published private(set) var version = 0            // cambia al guardar o borrar
    private let thumbs = NSCache<NSString, UIImage>()
    static let maxSide: CGFloat = 1280, quality: CGFloat = 0.82

    private var folder: URL {
        let user = (Store.shared.userId ?? "local").filter { $0.isLetter || $0.isNumber || $0 == "-" }
        return Disk.folder("fotos/\(user)")
    }
    private func url(_ date: String, _ pose: String) -> URL { folder.appendingPathComponent(PhotoLog.fileName(date, pose)) }

    var files: [String] {
        if Demo.on { demoOnce() }
        return (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    }
    var entries: [PhotoLog.Entry] { PhotoLog.entries(files: files, measurements: Store.shared.db.measurements) }
    func entry(_ date: String) -> PhotoLog.Entry? { entries.first { $0.date == date } }
    func poses(_ date: String) -> Set<String> { Set(files.compactMap { PhotoLog.parse($0) }.filter { $0.date == date }.map(\.pose)) }

    // side: tamaño en puntos de pantalla, para no cargar la foto entera en las miniaturas.
    func image(_ date: String, _ pose: String, side: CGFloat = 1280) -> UIImage? {
        let key = "\(folder.lastPathComponent)|\(date)|\(pose)|\(Int(side))" as NSString
        if let i = thumbs.object(forKey: key) { return i }
        guard let data = try? Data(contentsOf: url(date, pose)), let i = Self.shrink(data, side: side) else { return nil }
        thumbs.setObject(i, forKey: key)
        return i
    }

    func save(_ image: UIImage, date: String, pose: String) throws {
        // Dibujarla de nuevo le quita el lugar y los demás datos de la cámara.
        guard let data = Self.resize(image).jpegData(compressionQuality: Self.quality) else { throw APIError(message: "No se pudo leer la foto") }
        try data.write(to: url(date, pose), options: [.atomic, .completeFileProtection])
        thumbs.removeAllObjects(); version += 1
    }
    // ---------- Copia de seguridad ----------
    var stored: [(name: String, url: URL)] { files.filter { PhotoLog.parse($0) != nil }.sorted().map { ($0, folder.appendingPathComponent($0)) } }
    // Agrega las que faltan: una foto que ya está en ese día y pose no se toca.
    func restore(_ c: Backup.Contents) -> (saved: Int, failed: Int) {
        let have = Set(files)
        var saved = 0, failed = 0
        for n in c.photos where !have.contains(n) {
            do { try c.photo(n).write(to: folder.appendingPathComponent(n), options: [.atomic, .completeFileProtection]); saved += 1 } catch { failed += 1 }
        }
        if saved > 0 { thumbs.removeAllObjects(); version += 1 }
        return (saved, failed)
    }

    func delete(date: String) throws {
        for p in poses(date) { try FileManager.default.removeItem(at: url(date, p)) }
        thumbs.removeAllObjects(); version += 1
    }

    // Lee una foto ya achicada (una del iPhone puede tener 48 MP) y derecha.
    nonisolated static func shrink(_ data: Data, side: CGFloat = 1280) -> UIImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceThumbnailMaxPixelSize: side, kCGImageSourceShouldCacheImmediately: true]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary).map { UIImage(cgImage: $0) }
    }
    static func resize(_ image: UIImage) -> UIImage {
        let w = image.size.width * image.scale, h = image.size.height * image.scale
        let k = min(1, maxSide / max(w, h, 1))
        let size = CGSize(width: (w * k).rounded(), height: (h * k).rounded())
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    }

    // Dibujos en lugar de fotos para el iPhone simulado.
    private var drew = false
    private func demoOnce() {
        guard !drew else { return }
        drew = true
        for (back, scale) in [(29, 1.0), (1, 0.9)] {
            for (pose, symbol) in [("frente", "figure.stand"), ("lado", "figure.walk"), ("espalda", "figure.arms.open")] {
                let size = CGSize(width: 600, height: 800)
                let img = UIGraphicsImageRenderer(size: size).image { c in
                    (back == 1 ? UIColor.systemTeal : UIColor.systemIndigo).withAlphaComponent(0.6).setFill(); c.fill(CGRect(origin: .zero, size: size))
                    let s = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 420))?.withTintColor(.white, renderingMode: .alwaysOriginal)
                    s?.draw(in: CGRect(x: 300 - 160 * scale, y: 100, width: 320 * scale, height: 600))
                }
                let data = Self.resize(img).jpegData(compressionQuality: 0.8)
                try? data?.write(to: url(Dates.iso(Dates.addDays(Date(), -back)), pose))
            }
        }
    }
}

// Una foto guardada, o un hueco si no hay.
struct FotoView: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var fotos = Fotos.shared
    let date: String, pose: String?
    var side: CGFloat = 1280
    var body: some View {
        // El marco manda y la foto lo llena.
        Color.clear.overlay {
            if let pose, let i = fotos.image(date, pose, side: side) { Image(uiImage: i).resizable().scaledToFill() } else {
                ZStack { pal.panel2; Text("Sin foto").font(.footnote).foregroundStyle(pal.muted) }
            }
        }
        .clipped()
    }
}

// Cámara del iPhone.
struct Camara: UIViewControllerRepresentable {
    let done: (UIImage?) -> Void
    static var available: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }
    static var denied: Bool { [.denied, .restricted].contains(AVCaptureDevice.authorizationStatus(for: .video)) }
    func makeCoordinator() -> Coordinator { Coordinator(done: done) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = .camera
        p.delegate = context.coordinator
        return p
    }
    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (UIImage?) -> Void
        init(done: @escaping (UIImage?) -> Void) { self.done = done }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            done(info[.originalImage] as? UIImage)
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
    }
}
