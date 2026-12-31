// Una ruta grabada queda como entrenamiento en Salud, con su línea.
import CoreLocation
import GymTrackCore
import HealthKit

enum RouteHealth {
    // Devuelve un aviso si no se pudo; nil si quedó o no hacía falta.
    static func save(_ r: Route) async -> String? {
        guard HealthKitAccess.available, await RutasPrefs.shared.health, let start = r.startedAt else { return nil }
        let distance = HKQuantityType(r.sport == .bici ? .distanceCycling : .distanceWalkingRunning)
        let types: Set<HKSampleType> = [.workoutType(), HKSeriesType.workoutRoute(), distance]
        do {
            try await HealthKitAccess.request(write: types)
            guard HealthKitAccess.canWrite(.workoutType()) else { return nil }          // dijo que no: no se insiste
            let c = HKWorkoutConfiguration()
            c.locationType = .outdoor
            switch r.sport { case .caminata: c.activityType = .walking; case .senderismo: c.activityType = .hiking; case .correr: c.activityType = .running; case .bici: c.activityType = .cycling }
            let from = Date(timeIntervalSince1970: start / 1000)
            let times = r.segments.flatMap { $0 }.compactMap(\.time)
            let to = Date(timeIntervalSince1970: max(times.last ?? 0, start + max(1, r.stats.totalTime) * 1000) / 1000)
            let b = HKWorkoutBuilder(healthStore: HealthKitAccess.store, configuration: c, device: .local())
            try await b.beginCollection(at: from)
            // Las pausas: entre un tramo y el siguiente.
            var events: [HKWorkoutEvent] = []
            for (a, z) in zip(r.segments, r.segments.dropFirst()) {
                guard let p = a.last?.time, let q = z.first?.time, q > p else { continue }
                events.append(HKWorkoutEvent(type: .pause, dateInterval: DateInterval(start: Date(timeIntervalSince1970: p / 1000), duration: 0), metadata: nil))
                events.append(HKWorkoutEvent(type: .resume, dateInterval: DateInterval(start: Date(timeIntervalSince1970: q / 1000), duration: 0), metadata: nil))
            }
            if !events.isEmpty { try await b.addWorkoutEvents(events) }
            if HealthKitAccess.canWrite(distance), r.stats.distance > 0 {
                try await b.addSamples([HKQuantitySample(type: distance, quantity: HKQuantity(unit: .meter(), doubleValue: r.stats.distance), start: from, end: to)])
            }
            var meta = HealthKitAccess.metadata(syncId: "gymtrack.ruta.\(r.id)")
            meta[HKMetadataKeyWasUserEntered] = false
            meta[HKMetadataKeyIndoorWorkout] = false
            if r.stats.gain > 0 { meta[HKMetadataKeyElevationAscended] = HKQuantity(unit: .meter(), doubleValue: r.stats.gain) }
            try await b.addMetadata(meta)
            try await b.endCollection(at: to)
            guard let workout = try await b.finishWorkout(), HealthKitAccess.canWrite(HKSeriesType.workoutRoute()) else { return nil }
            let line = HKWorkoutRouteBuilder(healthStore: HealthKitAccess.store, device: nil)
            let points = r.segments.flatMap { $0 }.compactMap { p -> CLLocation? in
                guard let t = p.time else { return nil }
                return CLLocation(coordinate: .init(latitude: p.lat, longitude: p.lon), altitude: p.ele ?? 0, horizontalAccuracy: 5,
                                  verticalAccuracy: p.ele == nil ? -1 : 5, timestamp: Date(timeIntervalSince1970: t / 1000))
            }.sorted { $0.timestamp < $1.timestamp }
            guard points.count > 1, r.hasLine else { return nil }
            for i in stride(from: 0, to: points.count, by: 500) { try await line.insertRouteData(Array(points[i..<min(i + 500, points.count)])) }
            try await line.finishRoute(with: workout, metadata: nil)
            return nil
        } catch { return "La ruta se guardó, pero no se pudo anotar en Salud." }
    }
}
