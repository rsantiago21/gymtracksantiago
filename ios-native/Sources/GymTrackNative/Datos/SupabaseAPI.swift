// Cliente mínimo de Supabase (sin librerías de afuera): inicio de sesión
// con correo y contraseña, renovar la sesión y leer/escribir tablas por la
// API REST. Usa la misma base y las mismas reglas (RLS) que la web.
import Foundation
import GymTrackCore
import Security

enum SupabaseConfig {
    // Los mismos valores públicos que config.js de la web.
    static let url = URL(string: "https://ctfxvknetueqxwbcqhxk.supabase.co")!
    static let anonKey = "sb_publishable_esBGrxErt8VS8KceznnG2w_9InNiZGI"
    // Para el enlace de "olvidé mi contraseña": abre la web.
    static let webResetURL = "https://gymtracksantiago.vercel.app/reset-password.html"
}

struct AuthSession: Codable, Equatable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
    var userId: String
    var email: String?
}

struct APIError: LocalizedError {
    let message: String
    var status: Int? = nil                 // código HTTP, si vino del servidor
    var errorDescription: String? { message }
}

@MainActor
final class SupabaseAPI {
    static let shared = SupabaseAPI()

    private(set) var session: AuthSession?
    private let urlSession: URLSession
    private var refreshTask: Task<AuthSession, Error>?

    let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()
    let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.keyEncodingStrategy = .convertToSnakeCase
        return e
    }()

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.waitsForConnectivity = false
        urlSession = URLSession(configuration: config)
        session = Keychain.loadSession()
    }

    // MARK: - Sesión

    func signIn(email: String, password: String) async throws -> AuthSession {
        let body = ["email": email, "password": password]
        let s = try await tokenRequest(grantType: "password", body: body)
        setSession(s)
        return s
    }

    func signOut() async {
        // Primero acá: si la red tarda, un inicio de sesión nuevo no se borra.
        let token = session?.accessToken
        setSession(nil)
        if let token {
            var req = URLRequest(url: SupabaseConfig.url.appendingPathComponent("auth/v1/logout"))
            req.httpMethod = "POST"
            req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            _ = try? await urlSession.data(for: req)
        }
    }

    func recover(email: String) async throws {
        var comps = URLComponents(url: SupabaseConfig.url.appendingPathComponent("auth/v1/recover"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "redirect_to", value: SupabaseConfig.webResetURL)]
        var req = URLRequest(url: comps.url!)
        req.httpMethod = "POST"
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["email": email])
        let (data, resp) = try await urlSession.data(for: req)
        try Self.check(resp, data)
    }

    private func setSession(_ s: AuthSession?) {
        session = s
        if let s { Keychain.saveSession(s) } else { Keychain.deleteSession() }
    }

    // Token vigente; lo renueva si vence en menos de un minuto.
    func validAccessToken() async throws -> String {
        guard let s = session else { throw APIError(message: "Sin sesión: volvé a entrar.") }
        if s.expiresAt.timeIntervalSinceNow > 60 { return s.accessToken }
        return try await refresh().accessToken
    }

    private func refresh() async throws -> AuthSession {
        if let task = refreshTask { return try await task.value }
        guard let s = session else { throw APIError(message: "Sin sesión: volvé a entrar.") }
        let task = Task { () throws -> AuthSession in try await self.renew(s) }
        refreshTask = task
        return try await task.value
    }
    // Todo pasa dentro de la tarea: quien la espera ya encuentra puesta la sesión nueva.
    private func renew(_ old: AuthSession) async throws -> AuthSession {
        defer { refreshTask = nil }
        do {
            let fresh = try await tokenRequest(grantType: "refresh_token", body: ["refresh_token": old.refreshToken])
            // Si mientras tanto se cerró la sesión o entró otra cuenta, no se toca.
            guard session?.refreshToken == old.refreshToken else { throw APIError(message: "Sin sesión: volvé a entrar.") }
            setSession(fresh)
            return fresh
        } catch let e as APIError {
            // Solo cerrar sesión si Supabase rechazó el token (no por falta de señal).
            let refused = e.status == 400 || e.status == 401 || e.status == 403
            let token = e.message.localizedCaseInsensitiveContains("refresh") || e.message.localizedCaseInsensitiveContains("invalid")
            if refused, token, session?.refreshToken == old.refreshToken { setSession(nil) }
            throw e
        }
    }

    private struct TokenResponse: Decodable {
        struct User: Decodable { let id: String; let email: String? }
        let accessToken: String
        let refreshToken: String
        let expiresIn: Double?
        let expiresAt: Double?
        let user: User
    }

    private func tokenRequest(grantType: String, body: [String: String]) async throws -> AuthSession {
        var comps = URLComponents(url: SupabaseConfig.url.appendingPathComponent("auth/v1/token"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "grant_type", value: grantType)]
        var req = URLRequest(url: comps.url!)
        req.httpMethod = "POST"
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await urlSession.data(for: req)
        try Self.check(resp, data)
        let t = try decoder.decode(TokenResponse.self, from: data)
        let expires: Date
        if let at = t.expiresAt { expires = Date(timeIntervalSince1970: at) }
        else { expires = Date().addingTimeInterval(t.expiresIn ?? 3600) }
        return AuthSession(accessToken: t.accessToken, refreshToken: t.refreshToken,
                           expiresAt: expires, userId: t.user.id, email: t.user.email)
    }

    // MARK: - Tablas (REST)

    // Una fila rara no bota toda la tabla: se salta.
    private struct Lossy<T: Decodable>: Decodable {
        let value: T?
        init(from d: Decoder) throws { value = try? T(from: d) }
    }

    // Todas las filas de una tabla, por partes de 1000 (el máximo de Supabase).
    func fetchAll<T: Decodable>(_ table: String, order: String, filters: [URLQueryItem] = []) async throws -> [T] {
        var all: [T] = []
        let page = 1000
        var from = 0
        while true {
            var items = [URLQueryItem(name: "select", value: "*"), URLQueryItem(name: "order", value: order),
                         URLQueryItem(name: "limit", value: String(page)), URLQueryItem(name: "offset", value: String(from))]
            items.append(contentsOf: filters)
            let data = try await request("GET", table, query: items)
            let rows = try decoder.decode([Lossy<T>].self, from: data)
            let good = rows.compactMap(\.value)
            // Si no se entiende ninguna, es un error de verdad y no una tabla vacía.
            if good.isEmpty, !rows.isEmpty { _ = try decoder.decode([T].self, from: data) }
            all.append(contentsOf: good)
            from += rows.count
            if rows.count < page { return all }
        }
    }

    func select<T: Decodable>(_ table: String, query: [URLQueryItem]) async throws -> [T] {
        let data = try await request("GET", table, query: query)
        return try decoder.decode([T].self, from: data)
    }

    // Inserta y devuelve las filas creadas.
    func insert<T: Decodable, B: Encodable>(_ table: String, rows: B) async throws -> [T] {
        let body = try encoder.encode(rows)
        let data = try await request("POST", table, query: [URLQueryItem(name: "select", value: "*")],
                                     body: body, prefer: "return=representation")
        return try decoder.decode([T].self, from: data)
    }

    func delete(_ table: String, query: [URLQueryItem]) async throws {
        _ = try await request("DELETE", table, query: query)
    }

    // Cambia las filas que cumplen query (por ejemplo id=eq.5).
    func update<B: Encodable>(_ table: String, set body: B, query: [URLQueryItem]) async throws {
        _ = try await request("PATCH", table, query: query, body: try encoder.encode(body), prefer: "return=minimal")
    }

    // Inserta o reemplaza. onConflict: columnas que identifican la fila ("user_id,measured_at").
    func upsert<B: Encodable>(_ table: String, row: B, onConflict: String? = nil) async throws {
        let q = onConflict.map { [URLQueryItem(name: "on_conflict", value: $0)] } ?? []
        _ = try await request("POST", table, query: q, body: try encoder.encode(row),
                              prefer: "resolution=merge-duplicates,return=minimal")
    }
    func upsertReturning<T: Decodable, B: Encodable>(_ table: String, row: B, onConflict: String? = nil) async throws -> [T] {
        var q = [URLQueryItem(name: "select", value: "*")]
        if let onConflict { q.append(URLQueryItem(name: "on_conflict", value: onConflict)) }
        let data = try await request("POST", table, query: q, body: try encoder.encode(row),
                                     prefer: "resolution=merge-duplicates,return=representation")
        return try decoder.decode([T].self, from: data)
    }
    // Lee filas sin convertir los nombres de las claves (para JSON libres, como los ajustes).
    func selectJSON(_ table: String, query: [URLQueryItem]) async throws -> JSON {
        try JSONDecoder().decode(JSON.self, from: try await request("GET", table, query: query))
    }
    func upsertJSON(_ table: String, row: JSON) async throws {
        _ = try await request("POST", table, query: [], body: try JSONEncoder().encode(row),
                              prefer: "resolution=merge-duplicates,return=minimal")
    }

    // MARK: - Archivos (Storage) y funciones

    private func authorized(_ path: String, method: String) async throws -> URLRequest {
        var req = URLRequest(url: URL(string: SupabaseConfig.url.absoluteString + "/" + path)!)
        req.httpMethod = method
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(try await validAccessToken())", forHTTPHeaderField: "Authorization")
        return req
    }
    func upload(bucket: String, path: String, data: Data, contentType: String) async throws {
        var req = try await authorized("storage/v1/object/\(bucket)/\(path)", method: "POST")
        req.setValue(contentType, forHTTPHeaderField: "Content-Type")
        req.setValue("true", forHTTPHeaderField: "x-upsert")
        req.timeoutInterval = 60
        let (d, r) = try await urlSession.upload(for: req, from: data)
        try Self.check(r, d)
    }
    func download(bucket: String, path: String) async throws -> Data {
        let (d, r) = try await urlSession.data(for: try await authorized("storage/v1/object/\(bucket)/\(path)", method: "GET"))
        try Self.check(r, d)
        return d
    }
    func remove(bucket: String, paths: [String]) async throws {
        var req = try await authorized("storage/v1/object/\(bucket)", method: "DELETE")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(["prefixes": paths])
        let (d, r) = try await urlSession.data(for: req)
        try Self.check(r, d)
    }
    // Llama una función de Supabase (por ejemplo "ai-chat") y devuelve su respuesta.
    func invoke(function: String, body: JSON) async throws -> JSON {
        var req = try await authorized("functions/v1/\(function)", method: "POST")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 60
        req.httpBody = try JSONEncoder().encode(body)
        let (d, r) = try await urlSession.data(for: req)
        try Self.check(r, d)
        return try JSONDecoder().decode(JSON.self, from: d)
    }

    func signUp(email: String, password: String) async throws {
        var req = URLRequest(url: SupabaseConfig.url.appendingPathComponent("auth/v1/signup"))
        req.httpMethod = "POST"
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let name = String(email.split(separator: "@").first ?? "")
        req.httpBody = try JSONEncoder().encode(["email": .string(email), "password": .string(password), "data": ["display_name": .string(name)]] as JSON)
        let (d, r) = try await urlSession.data(for: req)
        try Self.check(r, d)
    }

    @discardableResult
    private func request(_ method: String, _ table: String, query: [URLQueryItem],
                         body: Data? = nil, prefer: String? = nil, retried: Bool = false) async throws -> Data {
        var comps = URLComponents(url: SupabaseConfig.url.appendingPathComponent("rest/v1/\(table)"), resolvingAgainstBaseURL: false)!
        comps.queryItems = query
        // "+" en fechas (zona horaria) tiene que ir codificado.
        comps.percentEncodedQuery = comps.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var req = URLRequest(url: comps.url!)
        req.httpMethod = method
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        let token = try await validAccessToken()
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let prefer { req.setValue(prefer, forHTTPHeaderField: "Prefer") }
        let (data, resp) = try await urlSession.data(for: req)
        if (resp as? HTTPURLResponse)?.statusCode == 401, !retried {
            _ = try await refresh()
            return try await request(method, table, query: query, body: body, prefer: prefer, retried: true)
        }
        try Self.check(resp, data)
        return data
    }

    static func check(_ resp: URLResponse, _ data: Data) throws {
        guard let http = resp as? HTTPURLResponse else { return }
        guard !(200..<300).contains(http.statusCode) else { return }
        var message = "Error \(http.statusCode)"
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let text = (obj["msg"] ?? obj["message"] ?? obj["error_description"] ?? obj["error"]) as? String
            if let text { message = text }
            // Las funciones (coach) mandan aparte el motivo real.
            if let more = obj["detail"] as? String, !more.isEmpty { message += ": " + more }
        }
        if message.localizedCaseInsensitiveContains("invalid login credentials") {
            message = "Correo o contraseña incorrectos."
        }
        throw APIError(message: message, status: http.statusCode)
    }
}

// MARK: - Llavero (Keychain): la sesión queda guardada de forma segura.

enum Keychain {
    private static let service = "gymtrack.native.session"

    static func saveSession(_ s: AuthSession) {
        guard let data = try? JSONEncoder().encode(s) else { return }
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
        ]
        let value: [String: Any] = [
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
            kSecValueData as String: data,
        ]
        // Se cambia en el lugar: borrarla y ponerla otra vez podía dejarla sin guardar.
        if SecItemUpdate(query as CFDictionary, value as CFDictionary) == errSecSuccess { return }
        deleteSession()
        query.merge(value) { $1 }
        SecItemAdd(query as CFDictionary, nil)
    }

    static func loadSession() -> AuthSession? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return try? JSONDecoder().decode(AuthSession.self, from: data)
    }

    static func deleteSession() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
