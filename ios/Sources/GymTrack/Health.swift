// Anotar en la app Salud la proteína y las calorías de la comida
// (lo que antes hacía el atajo "GymTrack Salud").
import Foundation
import HealthKit
import CoreLocation

final class Health {
    static let shared = Health()
    private let store = HKHealthStore()

    func saveNutrition(day: String?, proteinGrams: Double, kcal: Double, done: @escaping (Bool, String?) -> Void) {
        guard HKHealthStore.isHealthDataAvailable() else {
            done(false, "Salud no está disponible en este teléfono")
            return
        }
        guard let proteinType = HKObjectType.quantityType(forIdentifier: .dietaryProtein),
              let energyType = HKObjectType.quantityType(forIdentifier: .dietaryEnergyConsumed) else {
            done(false, "Salud no reconoce estos datos")
            return
        }
        store.requestAuthorization(toShare: [proteinType, energyType], read: []) { _, error in
            if let error {
                done(false, error.localizedDescription)
                return
            }
            let when = Self.sampleDate(for: day)
            let metadata: [String: Any] = [HKMetadataKeyWasUserEntered: true]
            var samples: [HKQuantitySample] = []
            if proteinGrams > 0, self.store.authorizationStatus(for: proteinType) == .sharingAuthorized {
                samples.append(HKQuantitySample(
                    type: proteinType,
                    quantity: HKQuantity(unit: .gram(), doubleValue: proteinGrams),
                    start: when, end: when, metadata: metadata))
            }
            if kcal > 0, self.store.authorizationStatus(for: energyType) == .sharingAuthorized {
                samples.append(HKQuantitySample(
                    type: energyType,
                    quantity: HKQuantity(unit: .kilocalorie(), doubleValue: kcal),
                    start: when, end: when, metadata: metadata))
            }
            guard !samples.isEmpty else {
                done(false, "GymTrack no tiene permiso. Activalo en Salud › tu foto › Apps › GymTrack.")
                return
            }
            self.store.save(samples) { ok, error in
                done(ok, error?.localizedDescription)
            }
        }
    }

    // Hoy: la hora actual. Otro día ("AAAA-MM-DD"): mediodía de ese día.
    static func sampleDate(for day: String?) -> Date {
        let now = Date()
        guard let day else { return now }
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return now }
        var c = DateComponents()
        c.year = parts[0]; c.month = parts[1]; c.day = parts[2]; c.hour = 12
        let cal = Calendar.current
        guard let noon = cal.date(from: c) else { return now }
        return cal.isDateInToday(noon) ? now : noon
    }
}

// Rutas: guardar cada ruta grabada como entrenamiento en Salud, con su
// línea en el mapa (plan de Rutas, decisión 21).

extension Health {
    func saveRouteWorkout(route: [String: Any], done: @escaping (Bool, String?) -> Void) {
        guard HKHealthStore.isHealthDataAvailable() else { done(false, "Salud no está disponible en este teléfono"); return }
        func num(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
        let sport = route["sport"] as? String ?? "senderismo"
        let activity: HKWorkoutActivityType = sport == "correr" ? .running
            : sport == "bici" ? .cycling : sport == "caminata" ? .walking : .hiking
        let distanceId: HKQuantityTypeIdentifier = sport == "bici" ? .distanceCycling : .distanceWalkingRunning
        guard let distanceType = HKObjectType.quantityType(forIdentifier: distanceId) else { done(false, nil); return }

        let segments = route["segments"] as? [[[Any]]] ?? []
        var locations: [CLLocation] = []
        for seg in segments {
            for p in seg {
                guard p.count >= 4, let lat = num(p[0]), let lon = num(p[1]), let t = num(p[3]) else { continue }
                let ele = num(p[2])
                locations.append(CLLocation(
                    coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                    altitude: ele ?? 0, horizontalAccuracy: 5, verticalAccuracy: ele == nil ? -1 : 5,
                    timestamp: Date(timeIntervalSince1970: t / 1000)))
            }
        }
        guard let start = locations.first?.timestamp, let end = locations.last?.timestamp, end > start else {
            done(false, "La ruta no tiene tiempos para Salud"); return
        }
        let stats = route["stats"] as? [String: Any] ?? [:]
        let meters = num(stats["distance"]) ?? 0

        let share: Set<HKSampleType> = [HKObjectType.workoutType(), HKSeriesType.workoutRoute(), distanceType]
        storeForRoutes.requestAuthorization(toShare: share, read: []) { _, error in
            if let error { done(false, error.localizedDescription); return }
            guard self.storeForRoutes.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized else {
                done(false, "GymTrack no tiene permiso para entrenamientos. Activalo en Salud › tu foto › Apps › GymTrack.")
                return
            }
            let config = HKWorkoutConfiguration()
            config.activityType = activity
            config.locationType = .outdoor
            let builder = HKWorkoutBuilder(healthStore: self.storeForRoutes, configuration: config, device: .local())
            builder.beginCollection(withStart: start) { _, _ in
                let sample = HKQuantitySample(type: distanceType,
                                              quantity: HKQuantity(unit: .meter(), doubleValue: meters),
                                              start: start, end: end)
                builder.add([sample]) { _, _ in
                    builder.endCollection(withEnd: end) { _, _ in
                        builder.finishWorkout { workout, error in
                            guard let workout else { done(false, error?.localizedDescription); return }
                            let routeBuilder = HKWorkoutRouteBuilder(healthStore: self.storeForRoutes, device: .local())
                            routeBuilder.insertRouteData(locations) { ok, error in
                                guard ok else { done(true, error?.localizedDescription); return }
                                routeBuilder.finishRoute(with: workout, metadata: nil) { _, error in
                                    done(true, error?.localizedDescription)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var storeForRoutes: HKHealthStore { Health.routeStore }
    private static let routeStore = HKHealthStore()
}
