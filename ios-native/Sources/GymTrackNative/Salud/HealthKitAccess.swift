// Lo básico para escribir en la app Salud (comida y rutas): permiso, guardar y
// borrar lo que anotó GymTrack.
import Foundation
import HealthKit

enum HealthKitAccess {
    static let store = HKHealthStore()
    static var available: Bool { !Demo.on && HKHealthStore.isHealthDataAvailable() }
    static let deniedText = "GymTrack no tiene permiso en Salud. Activalo en Salud › tu foto › Apps › GymTrack."

    // Pide permiso. iOS muestra su ventana solo la primera vez.
    static func request(write: Set<HKSampleType>, read: Set<HKObjectType> = []) async throws {
        try await store.requestAuthorization(toShare: write, read: read)
    }
    static func canWrite(_ type: HKObjectType) -> Bool { store.authorizationStatus(for: type) == .sharingAuthorized }

    // Con la misma id, guardar otra vez reemplaza lo anterior en lugar de sumarlo.
    static func metadata(syncId: String) -> [String: Any] {
        [HKMetadataKeySyncIdentifier: syncId, HKMetadataKeySyncVersion: Int(Date().timeIntervalSince1970 * 1000), HKMetadataKeyWasUserEntered: true]
    }
    static func save(_ samples: [HKObject]) async throws {
        if !samples.isEmpty { try await store.save(samples) }
    }
    // Borra por id. iOS solo deja borrar lo que escribió esta app.
    static func delete(_ type: HKSampleType, syncIds: [String]) async throws {
        guard !syncIds.isEmpty else { return }
        let mine = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier, allowedValues: syncIds)
        do { _ = try await store.deleteObjects(of: type, predicate: mine) }
        catch let e as HKError where e.code == .errorNoData { return }      // ya no estaba
    }
}
