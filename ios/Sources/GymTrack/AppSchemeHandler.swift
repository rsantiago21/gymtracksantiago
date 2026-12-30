// Sirve los archivos de la app web que van dentro de la app (carpeta Web/)
// con la dirección gymtrack://app/... Así los módulos JavaScript cargan bien
// (desde file:// no cargan) y el almacenamiento local queda en un solo lugar.
import Foundation
import WebKit

final class AppSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "gymtrack"
    static let host = "app"
    static let startURL = URL(string: "gymtrack://app/index.html")!

    private let root: URL = {
        let base = Bundle.main.resourceURL ?? Bundle.main.bundleURL
        return base.appendingPathComponent("Web", isDirectory: true).standardizedFileURL
    }()

    // Pedidos que la página ya canceló (no se les puede responder después).
    private var stopped = Set<ObjectIdentifier>()

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(URLError(.badURL))
            return
        }
        // Mapas de Rutas: del teléfono si están bajados, si no de internet.
        if url.path.hasPrefix("/offline/") {
            serveOffline(urlSchemeTask, url: url)
            return
        }
        var path = url.path
        if path.isEmpty || path == "/" { path = "/index.html" }

        var file = root.appendingPathComponent(String(path.dropFirst())).standardizedFileURL
        // Que nadie pida archivos fuera de la carpeta Web/
        guard file.path == root.path || file.path.hasPrefix(root.path + "/") else {
            respond(urlSchemeTask, url: url, status: 403, data: Data("Prohibido".utf8), mime: "text/plain")
            return
        }
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: file.path, isDirectory: &isDir), isDir.boolValue {
            file.appendPathComponent("index.html")
        }
        guard let data = try? Data(contentsOf: file) else {
            respond(urlSchemeTask, url: url, status: 404, data: Data("No encontrado".utf8), mime: "text/plain")
            return
        }
        respond(urlSchemeTask, url: url, status: 200, data: data, mime: Self.mimeType(for: file.pathExtension))
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        // Los archivos de la app se responden de una vez; los del mapa pueden
        // tardar, así que se anota para no responder a un pedido cancelado.
        stopped.insert(ObjectIdentifier(urlSchemeTask))
    }

    private func serveOffline(_ task: WKURLSchemeTask, url: URL) {
        let parts = url.path.split(separator: "/").map(String.init).dropFirst()   // sin "offline"
        let path = Array(parts)
        let maps = OfflineMaps.shared
        let key = ObjectIdentifier(task)
        let finish: (Int, Data, String) -> Void = { status, data, mime in
            DispatchQueue.main.async {
                if self.stopped.remove(key) != nil { return }
                self.respond(task, url: url, status: status, data: data, mime: mime)
            }
        }
        DispatchQueue.global(qos: .userInitiated).async {
            // Estilo del mapa
            if path == ["style.json"] {
                if let data = maps.prepareStyle() { finish(200, data, "application/json; charset=utf-8") }
                else { finish(503, Data("Sin mapa".utf8), "text/plain") }
                return
            }
            guard let kind = path.first else { finish(404, Data(), "text/plain"); return }
            var local: URL?
            var mime = "application/octet-stream"
            switch kind {
            case "vector", "dem", "sat":
                if path.count == 4, let z = Int(path[1]), let x = Int(path[2]),
                   let y = Int(path[3].split(separator: ".").first ?? "") {
                    let k: OfflineMaps.Kind = kind == "vector" ? .vector : kind == "dem" ? .dem : .sat
                    local = maps.tileFile(kind: k, z: z, x: x, y: y)
                }
                mime = kind == "vector" ? "application/x-protobuf" : kind == "dem" ? "image/png" : "image/jpeg"
            case "sprite":
                if path.count == 2 { local = maps.spriteFile(name: path[1]) }
                mime = path.last?.hasSuffix(".png") == true ? "image/png" : "application/json; charset=utf-8"
            case "fonts":
                if path.count == 3 {
                    let font = path[1].removingPercentEncoding ?? path[1]
                    local = maps.glyphFile(font: font, range: String(path[2].split(separator: ".").first ?? ""))
                }
                mime = "application/x-protobuf"
            default:
                break
            }
            if let local, let data = try? Data(contentsOf: local) {
                finish(200, data, mime)
                return
            }
            let decoded = path.map { $0.removingPercentEncoding ?? $0 }
            guard let remote = maps.upstream(for: decoded) else { finish(404, Data(), "text/plain"); return }
            var req = URLRequest(url: remote, timeoutInterval: 15)
            req.setValue(OfflineMaps.userAgent, forHTTPHeaderField: "User-Agent")
            URLSession.shared.dataTask(with: req) { data, resp, _ in
                let status = (resp as? HTTPURLResponse)?.statusCode ?? 504
                // 204: pedazo vacío (por ejemplo, mar); el mapa lo toma bien.
                if status == 200, let data { finish(200, data, mime) }
                else if status == 404 { finish(204, Data(), mime) }
                else { finish(504, Data(), "text/plain") }
            }.resume()
        }
    }

    private func respond(_ task: WKURLSchemeTask, url: URL, status: Int, data: Data, mime: String) {
        let headers = [
            "Content-Type": mime,
            "Content-Length": String(data.count),
            "Cache-Control": "no-cache",
            "Access-Control-Allow-Origin": "*",
        ]
        let response: URLResponse = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)
            ?? URLResponse(url: url, mimeType: mime, expectedContentLength: data.count, textEncodingName: nil)
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    static func mimeType(for ext: String) -> String {
        switch ext.lowercased() {
        case "html", "htm": return "text/html; charset=utf-8"
        case "js", "mjs": return "text/javascript; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "json": return "application/json; charset=utf-8"
        case "webmanifest": return "application/manifest+json"
        case "svg": return "image/svg+xml"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "webp": return "image/webp"
        case "gif": return "image/gif"
        case "ico": return "image/x-icon"
        case "wav": return "audio/wav"
        case "mp3": return "audio/mpeg"
        case "m4a": return "audio/mp4"
        case "mp4": return "video/mp4"
        case "woff2": return "font/woff2"
        case "woff": return "font/woff"
        case "ttf": return "font/ttf"
        case "txt", "md": return "text/plain; charset=utf-8"
        default: return "application/octet-stream"
        }
    }
}
