// Archivos de la app en el teléfono (Application Support/GymTrack).
import Foundation

enum Disk {
    static let dir: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        // Con datos de mentira (iPhone simulado) se usa otra carpeta.
        let d = base.appendingPathComponent(Demo.on ? "GymTrackDemo" : "GymTrack", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()
    static func folder(_ name: String) -> URL {
        let d = dir.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    // Se puede leer con el teléfono bloqueado (después del primer desbloqueo):
    // hace falta para los botones de la pantalla bloqueada.
    static func write<T: Encodable>(_ value: T, _ name: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: dir.appendingPathComponent(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    static func read<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        guard let data = try? Data(contentsOf: dir.appendingPathComponent(name)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
    static func remove(_ name: String) { try? FileManager.default.removeItem(at: dir.appendingPathComponent(name)) }
}

// Preferencias que son de este teléfono (no van a la cuenta).
enum Local {
    static let d = UserDefaults.standard
    static func bool(_ key: String, _ def: Bool) -> Bool { d.object(forKey: key) as? Bool ?? def }
}
