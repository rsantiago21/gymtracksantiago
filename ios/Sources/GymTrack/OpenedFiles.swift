// Archivos de rutas (GPX, KML, FIT) abiertos con "Abrir con GymTrack".
// Se guardan hasta que la web los pide (acción "openedFiles") y se le avisa
// con el evento "gymtrack:openedfile" para que los importe.
import Foundation
import WebKit

final class OpenedFiles {
    static let shared = OpenedFiles()
    weak var webView: WKWebView?
    private var files: [[String: Any]] = []
    private static let maxBytes = 20 * 1024 * 1024
    private static let allowed: Set<String> = ["gpx", "kml", "fit"]

    func add(_ url: URL) {
        let ext = url.pathExtension.lowercased()
        guard Self.allowed.contains(ext) else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), data.count <= Self.maxBytes else { return }
        files.append([
            "name": url.lastPathComponent,
            "ext": ext,
            "base64": data.base64EncodedString(),
        ])
        // iOS deja una copia en la carpeta Inbox de la app; ya no hace falta.
        if url.path.contains("/Inbox/") { try? FileManager.default.removeItem(at: url) }
        DispatchQueue.main.async {
            self.webView?.evaluateJavaScript("window.dispatchEvent(new Event('gymtrack:openedfile'))", completionHandler: nil)
        }
    }

    func take() -> [[String: Any]] {
        let out = files
        files.removeAll()
        return out
    }
}
