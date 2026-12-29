// Anotar en la app Salud la proteína y las calorías de la comida
// (lo que antes hacía el atajo "GymTrack Salud").
import Foundation
import HealthKit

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
