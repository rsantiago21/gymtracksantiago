// La ruta que se está grabando: GPS (también con la pantalla apagada),
// barómetro, avisos si te salís de la ruta que seguís, copia en el teléfono
// cada pocos segundos y el cuadro de la pantalla bloqueada. Las cuentas están en
// RouteTrack (GymTrackCore), con pruebas.
import AudioToolbox
import CoreLocation
import CoreMotion
import GymTrackCore
import GymTrackShared
import SwiftUI

@MainActor
final class RouteSession: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = RouteSession()

    // Hay algo grabado: grabando o en pausa.
    @Published private(set) var isOn = false
    @Published private(set) var paused = false
    @Published private(set) var stats = RouteStats()
    @Published private(set) var last: GpsReading?
    @Published private(set) var autoPaused = false
    @Published private(set) var denied = false
    @Published private(set) var imprecise = false      // «Ubicación precisa» apagada: no sirve para grabar
    @Published private(set) var guide: RouteGuide?
    @Published private(set) var offRoute = false
    @Published private(set) var lineDistance: Double?          // m hasta la ruta que se sigue
    @Published private(set) var remaining: Double?
    @Published private(set) var bySteps = false                // la distancia de ahora sale de los pasos (GPS débil)
    @Published var ready = false                               // pantalla "Listo para empezar"
    @Published private(set) var run: RunEngine?                // la carrera: series, vueltas y kilómetros (solo Correr)

    private var saving = false
    private var engine: RunEngine?, runLoop: Task<Void, Never>?, watch = LapWatch()     // run es la copia que ven las pantallas
    private var measured = 0.0                                 // metros según el teléfono (en pista, la distancia sale de las vueltas)
    private let track = RouteTrack()
    private var follow: RouteFollow?
    private let gps = CLLocationManager(), altimeter = CMAltimeter(), pedometer = CMPedometer()
    var known: CLLocation? { gps.location }          // la última que guardó el iPhone, sin prender el GPS
    private var stepRun = 0                                    // cada Empezar o Seguir cuenta desde cero
    private var baro: Double?, background: CLBackgroundActivitySession?
    private var saver: Timer?, savedAt = Date.distantPast, savedRevision = -1
    private let writer = DispatchQueue(label: "gymtrack.ruta.borrador")
    private static let draftFile = "ruta-borrador.json"

    var sport: Sport { track.sport }
    var id: String { track.id }
    var waypoints: [Waypoint] { track.waypoints }
    var segments: [[GeoPoint]] { track.segments }
    var revision: Int { track.revision }
    var startedAt: Double? { track.startedAt }
    private var now: Double { Date().timeIntervalSince1970 * 1000 }
    // Segundos grabados (corre aunque estés quieto; en pausa, no).
    func elapsed(_ at: Date = Date()) -> Double { track.elapsed(now: at.timeIntervalSince1970 * 1000) }

    private override init() {
        super.init()
        gps.delegate = self
        gps.desiredAccuracy = kCLLocationAccuracyBest
        gps.distanceFilter = kCLDistanceFilterNone
        gps.activityType = .fitness
        gps.pausesLocationUpdatesAutomatically = false
        LockScreenActions.shared.pauseRoute = { [weak self] in self?.pause(); await RouteLive.flush() }
        LockScreenActions.shared.resumeRoute = { [weak self] in self?.resume(); await RouteLive.flush() }
        let c = NotificationCenter.default
        c.addObserver(self, selector: #selector(wentBack), name: UIApplication.didEnterBackgroundNotification, object: nil)
        c.addObserver(self, selector: #selector(cameFront), name: UIApplication.willEnterForegroundNotification, object: nil)
        c.addObserver(self, selector: #selector(closing), name: UIApplication.willTerminateNotification, object: nil)
    }

    // Al abrir la app: si se estaba grabando, vuelve en pausa con todo.
    func restore() {
        if Demo.fakeRoute { return }
        Task { await RouteStore.shared.catchUp() }                 // lo que quedó sin subir
        guard let d = Disk.read(RouteDraft.self, Self.draftFile) else { RouteLive.clean(); return }
        track.restore(d)
        guide = d.guide; follow = d.guide.map(RouteFollow.init); engine = d.run; run = d.run
        isOn = true; paused = true
        updates(precise: false)
        refresh()
    }

    // ---------- Permiso ----------
    // La pregunta de la ubicación, al abrir la app. Vuelve cuando ya contestó, para
    // no juntarla con otra. Antes solo se pedía al tocar «Nueva ruta».
    func askPermission() async {
        guard Demo.asks, gps.authorizationStatus == .notDetermined else { return }
        for _ in 0..<100 where UIApplication.shared.applicationState != .active { try? await Task.sleep(nanoseconds: 100_000_000) }
        gps.requestWhenInUseAuthorization()
        for _ in 0..<400 where gps.authorizationStatus == .notDetermined { try? await Task.sleep(nanoseconds: 300_000_000) }
    }

    // ---------- Listo para empezar ----------
    // Mira el GPS sin grabar nada.
    func prepare(guide g: RouteGuide?) {
        guard !isOn else { return }
        guide = g; follow = g.map(RouteFollow.init); ready = true
        denied = false; offRoute = false; lineDistance = nil; remaining = follow?.total
        if Demo.fakeRoute { return }
        checkPermission()
        gps.desiredAccuracy = kCLLocationAccuracyBest
        gps.startUpdatingLocation()
        // De a una pregunta: ubicación, movimiento (barómetro y pasos) y avisos.
        Task {
            if gps.authorizationStatus == .notDetermined { gps.requestWhenInUseAuthorization() }
            for _ in 0..<400 where gps.authorizationStatus == .notDetermined && ready { try? await Task.sleep(nanoseconds: 300_000_000) }
            guard ready || isOn else { return }
            startBarometer()
            await Notices.shared.askPermission()
        }
    }
    func leaveReady() {
        guard ready else { return }
        ready = false
        if !isOn { guide = nil; follow = nil; stopUpdates() }
    }

    // ---------- Botones ----------
    // En pista se puede sin ubicación: cuentan las vueltas.
    func canStart(_ s: Sport) -> Bool { s == .correr && RutasPrefs.shared.runTrack && guide == nil || !denied && !imprecise }
    func start(_ s: Sport) {
        guard !isOn, canStart(s) else { return }
        RutasPrefs.shared.sport = s
        ready = false; follow = guide.map(RouteFollow.init); offRoute = false
        let p = RutasPrefs.shared
        engine = s == .correr ? RunEngine(workout: p.runId.flatMap { RunWorkouts.find($0, Store.shared.settings.raw) }, track: p.runTrack && guide == nil ? Double(p.runLap) : nil) : nil
        // En las series se descansa parado: ahí la auto-pausa confunde.
        track.start(sport: s, autoPause: s.autoPause && engine?.workout == nil && engine?.track == nil, now: now)
        run = engine; measured = 0
        isOn = true; paused = false; spotHere()
        if !Demo.fakeRoute { updates(precise: true); startSteps() }
        KeepAwake.set("ruta", true)
        refresh(); saveNow()
        Haptics.success()
        runCues(true); if let e = engine?.start() { tell(e) }
    }
    func pause() {
        guard isOn, !paused, !saving else { return }
        runTick(); runCues(false)
        stopSteps()
        track.pause(now: now); paused = true; autoPaused = false
        if !Demo.fakeRoute { updates(precise: false) }          // el GPS sigue, con poca batería, para poder seguir desde la pantalla bloqueada
        KeepAwake.set("ruta", false)
        refresh(); saveNow()
    }
    func resume() {
        guard isOn, paused, !saving else { return }
        if !Demo.fakeRoute { checkPermission(); updates(precise: true) }
        track.resume(now: now); paused = false
        if !Demo.fakeRoute { startSteps() }
        KeepAwake.set("ruta", true)
        refresh(); saveNow(); runCues(true)
    }

    // ---------- La carrera ----------
    // La vuelta a la pista, o la serie por distancia que se corrió ahí.
    func lap() {
        guard isOn, !paused, !saving, engine?.track != nil else { return }
        runTick()
        guard let e = engine?.lap(at: elapsed()), !e.isEmpty else { return }
        spotHere(); tell(e); refresh(); saveNow()
    }
    func skipStep() {
        guard isOn, !paused, !saving, engine?.step != nil else { return }
        runTick()
        if let e = engine?.skip(at: elapsed()) { stepChanged(e); refresh(); saveNow() }
    }
    // La próxima vuelta se cuenta desde acá.
    private func spotHere() { watch.reset(at: last.flatMap { now - $0.time < 3000 ? $0 : nil }) }
    // Mira seguido si toca cambiar de paso. La app sigue despierta con la pantalla
    // apagada: por la ubicación, y por un silencio mezclado con la música (como en Apnea).
    private func runCues(_ on: Bool) {
        runLoop?.cancel(); runLoop = nil
        guard let r = engine else { return }
        let needs = r.workout != nil || r.track != nil
        if needs, !Demo.on { CueAudio.shared.hold(on, for: "ruta") }
        guard on, needs else { return }
        runLoop = Task { [weak self] in
            while !Task.isCancelled {
                self?.runTick()
                try? await Task.sleep(nanoseconds: 150_000_000)
            }
        }
    }
    private func runTick() {
        guard isOn, !paused, !saving, let e = engine?.update(elapsed: elapsed(), raw: measured), !e.isEmpty else { return }
        run = engine
        stepChanged(e)
        if e != [.tick] { RouteLive.sync(self); saveNow() }
    }
    private func stepChanged(_ e: [RunEvent]) {
        if engine?.track != nil, engine?.step?.goal.m != nil, e.contains(where: { if case .step = $0 { return true }; return false }) { spotHere() }
        tell(e)
    }
    // Si pasaron varias cosas juntas se dice solo la última.
    private func tell(_ events: [RunEvent]) {
        guard let e = events.last(where: { if case .tick = $0 { return false }; return true }) ?? events.last else { return }
        func t(_ d: Double, _ f: Double, _ l: Double) -> CueAudio.Tone { .init(delay: d, frequency: f, length: l) }
        let p = RutasPrefs.shared
        let tones: [CueAudio.Tone], text: String
        switch e {
        case .tick: tones = [t(0, 1250, 0.07)]; text = ""
        case .step(let s): tones = s.kind == .work ? [t(0, 880, 0.16), t(0.22, 1320, 0.4)] : [t(0, 660, 0.4)]; text = s.spoken
        case .ten: tones = [t(0, 880, 0.12)]; text = "Diez segundos"
        case .hundred: tones = [t(0, 880, 0.12)]; text = "Faltan cien metros"
        case .lap(let n, let s): tones = [t(0, 990, 0.16)]; text = "Vuelta \(n). \(RunText.spokenTime(s))"
        case .km(let n, let s):
            guard p.runKm else { return }
            tones = [t(0, 990, 0.16)]; text = "Kilómetro \(n). \(RunText.spokenTime(s))"
        case .done: tones = CueAudio.restTones; text = "Terminaste la carrera"
        }
        CueAudio.shared.playTones(tones, volume: 0.6)
        if e != .tick { AudioServicesPlaySystemSound(kSystemSoundID_Vibrate) }
        if p.runVoice, !text.isEmpty { CueAudio.shared.speak(text, language: "es-ES", rate: 1.05) }
    }
    @discardableResult
    func addPoint(_ type: WaypointType, name: String, note: String, photo: UIImage?) -> Bool {
        let id = UUID().uuidString.lowercased()
        let saved = photo.map { RouteStore.shared.savePhoto($0, id: id) } ?? false
        guard track.addWaypoint(type: type, name: name, desc: note, photo: saved, now: now, id: id) != nil else { return false }
        objectWillChange.send(); saveNow()
        return true
    }
    // Guarda la ruta. El borrador se borra solo cuando ya quedó guardada.
    func finish(name: String) async -> Route? {
        guard isOn, !saving else { return nil }
        // La pantalla se queda en "Guardando" hasta el final.
        saving = true
        // Que termine (alturas y Salud) aunque se bloquee la pantalla.
        let app = UIApplication.shared
        var token = UIBackgroundTaskIdentifier.invalid
        token = app.beginBackgroundTask { app.endBackgroundTask(token) }
        let held = token
        let backup = track.draft(now: now, guide: guide, run: engine)
        var closing = engine
        let record = closing?.finish(at: track.elapsed(now: now))
        let done = track.finish(name: name, now: now, run: record)
        if let done, !RouteStore.shared.save(done), !Demo.on, let backup {
            // Sin espacio en el teléfono: la grabación queda en pausa, sin perder nada.
            track.restore(backup)
            paused = true; autoPaused = false; saving = false
            refresh(); app.endBackgroundTask(held)
            return nil
        }
        stopUpdates()
        RouteLive.end()                                   // con la app dormida ya no se podría quitar
        defer { saving = false; ended() }
        guard var r = done else { clearDraft(); app.endBackgroundTask(held); return nil }
        clearDraft()
        RutasPrefs.shared.runId = nil                     // la próxima empieza de cero
        if !Demo.fakeRoute, r.hasLine {
            let fixed = await MapTiles.fixHeights(r.segments)
            if fixed != r.segments {
                r.segments = fixed
                let s = Geo.stats(fixed); r.stats.maxEle = s.maxEle; r.stats.minEle = s.minEle
            }
        }
        RouteStore.shared.save(r, soon: true)
        let final = r
        Task {
            if let problem = await RouteHealth.save(final) { Router.shared.say(problem) }
            app.endBackgroundTask(held)
        }
        return r
    }
    func discard() {
        RouteStore.shared.dropPhotos(track.waypoints.filter(\.photo).map(\.id))
        track.reset(); ended(); clearDraft()
    }
    private func ended() {
        isOn = false; paused = false; autoPaused = false; bySteps = false; guide = nil; follow = nil; offRoute = false; lineDistance = nil; remaining = nil
        stats = RouteStats(); last = nil
        stopUpdates(); KeepAwake.set("ruta", false)
        runCues(false); engine = nil; run = nil
        RouteLive.end()
        Notices.shared.cancel(group: "ruta")
    }

    // ---------- GPS y barómetro ----------
    private func checkPermission() {
        denied = [.denied, .restricted].contains(gps.authorizationStatus)
        imprecise = !denied && gps.authorizationStatus != .notDetermined && gps.accuracyAuthorization == .reducedAccuracy
    }
    private func updates(precise: Bool) {
        gps.desiredAccuracy = precise ? kCLLocationAccuracyBest : kCLLocationAccuracyHundredMeters
        gps.allowsBackgroundLocationUpdates = true
        gps.showsBackgroundLocationIndicator = true
        if background == nil { background = CLBackgroundActivitySession() }
        gps.startUpdatingLocation()
        startBarometer()
        if saver == nil {
            saver = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        }
    }
    // Los pasos cuentan la distancia donde el GPS no alcanza: adentro de la casa,
    // vueltas cortas, un túnel. En bici no.
    private func startSteps() {
        stepRun += 1
        let run = stepRun
        guard track.sport.onFoot, CMPedometer.isDistanceAvailable() else { return }
        // Llega en otro hilo: el cierre no puede ser del hilo principal.
        pedometer.startUpdates(from: Date()) { @Sendable [weak self] d, _ in
            guard let d else { return }
            let meters = d.distance?.doubleValue ?? d.numberOfSteps.doubleValue * 0.7
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.stepRun == run, self.isOn, !self.paused, !self.saving else { return }
                    self.track.step(total: meters, baro: self.baro, now: self.now)
                    self.refresh()
                }
            }
        }
    }
    private func stopSteps() { stepRun += 1; pedometer.stopUpdates() }
    private func stopUpdates() {
        stopSteps()
        gps.stopUpdatingLocation()
        gps.allowsBackgroundLocationUpdates = false
        background?.invalidate(); background = nil
        altimeter.stopRelativeAltitudeUpdates(); baroOn = false; baro = nil
        saver?.invalidate(); saver = nil
    }
    private var baroOn = false
    private func startBarometer() {
        guard !baroOn, CMAltimeter.isRelativeAltitudeAvailable() else { return }
        baroOn = true
        altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] d, _ in
            guard let v = d?.relativeAltitude.doubleValue else { return }
            MainActor.assumeIsolated { self?.baro = v }
        }
    }
    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        MainActor.assumeIsolated {
            checkPermission()
            if !denied, ready || isOn, !Demo.fakeRoute { gps.startUpdatingLocation() }
        }
    }
    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations list: [CLLocation]) {
        MainActor.assumeIsolated { for l in list where l.horizontalAccuracy >= 0 { handle(l) } }
    }
    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError e: Error) {}       // sigue intentando solo

    private func handle(_ l: CLLocation) {
        let t = l.timestamp.timeIntervalSince1970 * 1000
        if let p = last?.time {
            // Repetida o en desorden.
            if t <= p, p - t < 120_000 { return }
        }
        // Lo primero que da iOS a veces es una posición vieja. Grabando sí
        // pueden llegar varias juntas con atraso: esas cuentan.
        guard l.timestamp.timeIntervalSinceNow > -15 || (isOn && !paused && last != nil) else { return }
        let good = l.verticalAccuracy > 0
        feed(GpsReading(lat: l.coordinate.latitude, lon: l.coordinate.longitude, ele: good ? l.altitude : nil, acc: l.horizontalAccuracy,
                        altAcc: good ? l.verticalAccuracy : nil, speed: l.speed >= 0 ? l.speed : nil, time: t))
    }
    private func feed(_ r: GpsReading) {
        track.feed(r, baro: baro)
        last = r
        if let f = follow, !paused {
            let event = f.handle(r)
            lineDistance = f.distance; remaining = f.remaining
            if isOn { offRoute = f.offRoute; if let event { alert(event) } }
        }
        // Volvió a pasar por donde marcó la última vuelta.
        if isOn, !paused, let e = engine, let lap = e.track, RutasPrefs.shared.runAutoLap, e.step?.goal.m == nil || e.stepLapsTotal != nil,
           let at = watch.feed(r, run: e.sinceMark, lap: lap), let events = engine?.lap(at: elapsed(Date(timeIntervalSince1970: at / 1000))), !events.isEmpty {
            stepChanged(events); saveNow()
        }
        if isOn { refresh() }
    }
    private func refresh() {
        guard !saving else { return }
        let t = now
        stats = track.stats(now: t); autoPaused = track.isAutoPaused(now: t); bySteps = track.isBySteps(now: t)
        measured = stats.distance
        if engine != nil {
            if runLoop == nil { runTick() }                      // sin series alcanza con cada lectura
            if let e = engine, e.track != nil { stats.distance = e.distance; stats.movingTime = stats.totalTime; stats.gain = 0 }
            run = engine
        }
        RouteLive.sync(self)
    }
    // Quieto no llegan lecturas nuevas: igual se guarda y se revisa la auto-pausa.
    // Una ruta de muchas horas pesa más: se guarda cada 5 a 30 segundos. En pausa,
    // solo si algo cambió.
    private func tick() {
        refresh()
        if paused { if savedRevision != track.revision { saveNow() }; return }
        let size = track.pointCount + (guide?.segments.reduce(0) { $0 + $1.count } ?? 0)
        let wait: Double = min(30, max(5, Double(size) / 400))
        if Date().timeIntervalSince(savedAt) > wait - 1 { saveNow() }
    }

    // ---------- Aviso de que te saliste ----------
    private func alert(_ e: RouteFollow.Event) {
        let title: String, body: String
        switch e {
        case .off(let d): title = "Te saliste de la ruta"; body = "Estás a \(Int(d.rounded())) m de la línea."
        case .back: title = "De vuelta en la ruta"; body = remaining.map { "Faltan \(RouteFormat.km($0))." } ?? ""
        }
        let off = offRoute
        CueAudio.shared.playTones(off ? [.init(delay: 0, frequency: 880, length: 0.18), .init(delay: 0.26, frequency: 880, length: 0.18), .init(delay: 0.52, frequency: 660, length: 0.4)]
                                      : [.init(delay: 0, frequency: 660, length: 0.14), .init(delay: 0.18, frequency: 990, length: 0.22)], volume: 1)
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
        if UIApplication.shared.applicationState != .active {
            Notices.shared.schedule(group: "ruta-fuera", [.init(at: Date(), title: title, body: body, sound: false)])
        }
    }

    // ---------- Copia por si iOS cierra la app ----------
    @objc private func saveNow() {
        guard !Demo.fakeRoute, let d = track.draft(now: now, guide: guide, run: engine) else { return }
        savedAt = Date(); savedRevision = track.revision
        writer.async { Disk.write(d, Self.draftFile) }
    }
    // Al cerrar la app a mano: esperar a que quede escrita.
    @objc private func closing() {
        saveNow(); writer.sync {}
        if isOn, !Demo.fakeRoute { RouteLive.endNow() }
    }
    private func clearDraft() { writer.async { Disk.remove(Self.draftFile) } }
    @objc private func wentBack() {
        saveNow()
        if ready, !isOn { gps.stopUpdatingLocation() }             // sin grabar no se usa el GPS de fondo
        if !saving { RouteLive.buttonNotice(self) }
    }
    @objc private func cameFront() {
        checkPermission()
        if ready, !Demo.fakeRoute { gps.startUpdatingLocation() }
        Notices.shared.cancel(group: "ruta"); Notices.shared.cancel(group: "ruta-fuera")
        if isOn { refresh() }
        Task { await RouteStore.shared.catchUp() }
    }

    // ---------- Iphone simulado ----------
    // Media ruta de prueba ya caminada.
    func demo(recording: Bool, guide g: RouteGuide? = nil, run id: String? = nil, track lap: Double? = nil) {
        guard Demo.fakeRoute else { return }
        if recording, id != nil || lap != nil {
            // Una carrera por la mitad: en la tercera rápida, a 3,8 m/s.
            var e = RunEngine(workout: id.flatMap { RunWorkouts.find($0, .null) }, track: lap)
            let secs = id == nil ? 660 : 1072
            track.start(sport: .correr, autoPause: false, now: now - Double(secs) * 1000); isOn = true
            _ = e.start()
            for s in 1...secs {
                let d = Double(s) * 3.8
                _ = e.update(elapsed: Double(s), raw: d)
                if lap != nil, e.sinceMark >= e.lapLength { _ = e.lap(at: Double(s)) }
            }
            engine = e; run = e
            let p = DemoRoutes.colors.segments[0]
            for (i, q) in p.prefix(140).enumerated() {
                feed(GpsReading(lat: q.lat, lon: q.lon, ele: q.ele, acc: 5, altAcc: 4, speed: 3.8, time: now - Double(140 - i) * 1000))
            }
            measured = Double(secs) * 3.8; runCues(true)
            return
        }
        let pts = DemoRoutes.colors.segments[0], n = pts.count / 2
        guide = g; follow = g.map(RouteFollow.init)
        if recording {
            let begin = now - Double(n) * 3000
            track.start(sport: .senderismo, autoPause: false, now: begin); isOn = true
            for (i, p) in pts.prefix(n).enumerated() {
                feed(GpsReading(lat: p.lat, lon: p.lon, ele: p.ele, acc: 5, altAcc: 4, speed: 1.2, time: begin + Double(i) * 3000))
            }
            track.addWaypoint(type: .mirador, name: "Mirador", desc: "Se ve todo el valle", photo: false, now: now)
        } else { feed(GpsReading(lat: pts[0].lat, lon: pts[0].lon, ele: pts[0].ele, acc: 5, altAcc: 4, speed: 0, time: now)); ready = true }
    }
}

// La barra "Ruta en curso", igual a la del entreno. Se ve en todas las
// secciones mientras graba o está en pausa; tocarla vuelve a la grabación.
struct RouteBar: View {
    @ObservedObject private var route = RouteSession.shared
    @ObservedObject private var router = Router.shared
    @Environment(\.pal) private var pal
    var body: some View {
        Button { Haptics.tap(); router.full = .rutas } label: {
            HStack(spacing: 11) {
                Circle().fill(route.paused ? pal.muted : pal.orange).frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(route.sport.label) · \(route.paused ? "Pausado" : "Grabando")").font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.7)
                    Text(RouteFormat.km(route.stats.distance)).font(.caption).foregroundStyle(pal.muted)
                }
                Spacer(minLength: 6)
                RouteClockText().font(.title3.bold().monospacedDigit())
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(pal.muted)
            }
            .padding(.horizontal, 14).frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glass(RoundedRectangle(cornerRadius: 18))
        .accessibilityLabel("Ruta en curso: volver a Rutas")
    }
}

// Reloj de la grabación, parejo: cambia justo cuando cambia el segundo.
struct RouteClockText: View {
    @ObservedObject private var route = RouteSession.shared
    var body: some View {
        if route.paused { Text(RouteFormat.duration(floor(route.elapsed()))) }
        else {
            TimelineView(.periodic(from: Date().addingTimeInterval(-route.elapsed().truncatingRemainder(dividingBy: 1)), by: 1)) { t in
                Text(RouteFormat.duration(floor(route.elapsed(t.date) + 0.05)))
            }
        }
    }
}
