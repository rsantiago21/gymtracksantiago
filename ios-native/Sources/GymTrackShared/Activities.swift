// Lo que comparten la app y la pantalla bloqueada: los datos que se muestran
// ahí (Live Activities) y los botones que se pueden tocar sin abrir la app.
import ActivityKit
import AppIntents
import Foundation

// ---------- Ruta ----------
public struct RouteActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        // Línea de la ruta en una caja de 0 a 1 (x, y, x, y...); máximo unos 70 puntos.
        public var line: [Float]
        public var distance: Double          // metros
        public var elapsed: Double           // segundos grabados hasta ahora, sin pausas
        public var runningSince: Date?       // desde cuándo corre el reloj; nil = en pausa
        public var gain: Double              // metros de subida
        public var pace: String              // "12:30 /km" o "4,8 km/h"
        public var offRoute: Bool

        public init(line: [Float], distance: Double, elapsed: Double, runningSince: Date?,
                    gain: Double, pace: String, offRoute: Bool) {
            self.line = line; self.distance = distance; self.elapsed = elapsed
            self.runningSince = runningSince; self.gain = gain; self.pace = pace; self.offRoute = offRoute
        }

        public var paused: Bool { runningSince == nil }
        // Fecha que usa el reloj: así avanza solo, sin que la app lo actualice.
        public var clockStart: Date { (runningSince ?? Date()).addingTimeInterval(-elapsed) }
    }

    public var sport: String        // "Senderismo"
    public var symbol: String       // ícono del deporte
    public init(sport: String, symbol: String) { self.sport = sport; self.symbol = symbol }
}

// ---------- Entreno ----------
public struct WorkoutActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var exercise: String          // ejercicio de la serie que sigue ("" = no queda ninguna)
        public var setText: String           // "Serie 2 de 4 · 60 kg × 8"
        public var done: Int
        public var total: Int
        public var restStart: Date?          // nil = sin descanso en curso
        public var restEnd: Date?
        public var clockStart: Date?         // desde cuándo corre el reloj del entreno, sin las pausas; nil = en pausa

        public init(exercise: String, setText: String, done: Int, total: Int, restStart: Date?, restEnd: Date?, clockStart: Date? = nil) {
            self.exercise = exercise; self.setText = setText; self.done = done; self.total = total
            self.restStart = restStart; self.restEnd = restEnd; self.clockStart = clockStart
        }
    }

    public var name: String
    public var startedAt: Date
    public init(name: String, startedAt: Date) { self.name = name; self.startedAt = startedAt }
}

// ---------- Botones ----------
// iOS corre estos botones dentro de la app (LiveActivityIntent), aunque la
// pantalla esté bloqueada. La app deja acá qué hacer con cada uno al arrancar.
@MainActor
public final class LockScreenActions {
    public static let shared = LockScreenActions()
    public var pauseRoute: () async -> Void = {}
    public var resumeRoute: () async -> Void = {}
    public var finishSet: () async -> Void = {}
    public var addRest: (Double) async -> Void = { _ in }
}

public struct PauseRouteIntent: LiveActivityIntent {
    public static let title: LocalizedStringResource = "Pausar ruta"
    public static let isDiscoverable = false
    public init() {}
    public func perform() async throws -> some IntentResult {
        await LockScreenActions.shared.pauseRoute()
        return .result()
    }
}

public struct ResumeRouteIntent: LiveActivityIntent {
    public static let title: LocalizedStringResource = "Seguir ruta"
    public static let isDiscoverable = false
    public init() {}
    public func perform() async throws -> some IntentResult {
        await LockScreenActions.shared.resumeRoute()
        return .result()
    }
}

public struct FinishSetIntent: LiveActivityIntent {
    public static let title: LocalizedStringResource = "Serie hecha"
    public static let isDiscoverable = false
    public init() {}
    public func perform() async throws -> some IntentResult {
        await LockScreenActions.shared.finishSet()
        return .result()
    }
}

public struct AddRestIntent: LiveActivityIntent {
    public static let title: LocalizedStringResource = "15 segundos más de descanso"
    public static let isDiscoverable = false
    public init() {}
    public func perform() async throws -> some IntentResult {
        await LockScreenActions.shared.addRest(15)
        return .result()
    }
}
