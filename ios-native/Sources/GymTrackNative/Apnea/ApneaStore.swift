// Datos de apnea en pantalla. Se guardan en settings["apnea"] (igual que la
// web) y en un archivo del teléfono. Al leer se juntan las dos copias por id:
// si otra copia vieja de la web pisa la cuenta, lo de este teléfono no se pierde.
import Combine
import Foundation
import GymTrackCore

@MainActor
final class ApneaStore: ObservableObject {
    static let shared = ApneaStore()
    @Published private(set) var data = ApneaData()
    @Published private(set) var current: ApneaRecord?      // el récord que usan las tablas
    @Published private(set) var best: ApneaRecord?
    var entry: ApneaPage?                                  // qué abrir al entrar a Apnea

    private var phone: JSON = .null                        // copia del teléfono
    private var seen: JSON?                                // última copia leída de la cuenta
    private var user: String?
    private var watch: AnyCancellable?

    private init() {
        reload()
        watch = Store.shared.$version.dropFirst().sink { [weak self] _ in self?.reload() }
    }
    private var file: String { "apnea-\(user ?? "local").json" }

    private func reload() {
        let store = Store.shared, account = store.settings["apnea"]
        if store.userId != user {
            user = store.userId
            seen = nil
            phone = user == nil || Demo.on ? .null : Disk.read(JSON.self, file) ?? .null
        }
        guard account != seen else { return }
        seen = account
        if Demo.on && account.isNull { show(ProcessInfo.processInfo.environment["GYMTRACK_APNEA"] == "vacia" ? ApneaData() : ApneaData.demo()); return }
        // La cuenta va segunda: en los ajustes de las tablas vale lo último que se vio ahí.
        let merged = ApneaData.merge(account: phone, phone: account)
        show(merged)
        guard user != nil, !Demo.on else { return }
        keep(merged.json)
        // Falta algo en la cuenta que este teléfono sí tiene: devolverlo.
        func ids(_ j: JSON) -> Set<String> { Set(((j["records"].array ?? []) + (j["sessions"].array ?? [])).compactMap { $0["id"].string }) }
        if store.lastSync != nil, !ids(merged.json).isSubset(of: ids(account)) {
            Task { @MainActor [weak self] in
                guard let self, self.user == store.userId else { return }
                store.setSettings { $0["apnea"] = self.data.json }
            }
        }
    }
    private func show(_ d: ApneaData) { data = d; current = d.currentRecord(); best = d.bestRecord }
    private func keep(_ j: JSON) {
        guard j != phone, !Demo.on, user != nil else { return }
        phone = j
        Disk.write(j, file)
    }

    // Todo cambio pasa por acá: primero al teléfono, después a la cuenta.
    func update(_ change: (inout ApneaData) -> Void) {
        var d = data
        change(&d)
        guard d != data else { return }
        keep(d.json)
        show(d)
        Store.shared.setSettings { $0["apnea"] = d.json }
    }
    func setDays(_ days: [String]) {
        update { $0.plan = ApneaPlan(days: days, at: (Date().timeIntervalSince1970 * 1000).rounded(.down)) }
    }
    func rounds(_ type: ApneaType) -> [ApneaRound] {
        current.map { Apnea.table(type, record: $0.sec, prefs: data.prefs) } ?? []
    }

    // Abre Apnea en una página (por ejemplo, la vista previa de la tabla de hoy).
    func open(_ page: ApneaPage? = nil) {
        entry = page
        Router.shared.full = .apnea
    }
}
