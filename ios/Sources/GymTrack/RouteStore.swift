// Rutas guardadas en el iPhone, en archivos (Application Support/rutas).
//  - recording.json: la grabación en curso (se guarda cada pocos segundos,
//    así no se pierde si la app se cierra o se acaba la batería).
//  - pending/<id>.json: rutas terminadas que la web todavía no copió a su
//    almacenamiento y a Supabase. La web las pide al abrir Rutas.
import Foundation

enum RouteStore {
    static let folder: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("rutas", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    static var pendingFolder: URL {
        let url = folder.appendingPathComponent("pending", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static var recordingFile: URL { folder.appendingPathComponent("recording.json") }

    static func write(_ object: [String: Any], to url: URL) {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func read(_ url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    static func saveRecording(_ object: [String: Any]) { write(object, to: recordingFile) }
    static func loadRecording() -> [String: Any]? { read(recordingFile) }
    static func clearRecording() { try? FileManager.default.removeItem(at: recordingFile) }

    static func savePending(_ route: [String: Any]) {
        guard let id = route["id"] as? String, isSafeId(id) else { return }
        write(route, to: pendingFolder.appendingPathComponent("\(id).json"))
    }

    static func pending() -> [[String: Any]] {
        let files = (try? FileManager.default.contentsOfDirectory(at: pendingFolder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap { read($0) }
    }

    static func ackPending(id: String) {
        guard isSafeId(id) else { return }
        try? FileManager.default.removeItem(at: pendingFolder.appendingPathComponent("\(id).json"))
    }

    // Solo letras, números y guiones (ids tipo UUID): nada de rutas raras.
    static func isSafeId(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 64 && id.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
    }
}
