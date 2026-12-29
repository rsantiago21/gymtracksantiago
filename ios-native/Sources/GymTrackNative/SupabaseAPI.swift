// Cliente mínimo de Supabase (sin librerías de afuera): inicio de sesión
// con correo y contraseña, renovar la sesión y leer/escribir tablas por la
// API REST. Usa la misma base y las mismas reglas (RLS) que la web.
import Foundation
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
        if let token = session?.accessToken {
            var req = URLRequest(url: SupabaseConfig.url.appendingPathComponent("auth/v1/logout"))
            req.httpMethod = "POST"
            req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            _ = try? await urlSession.data(for: req)
        }
        setSession(nil)
    }

    func sendPasswordReset(email: String) async throws {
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
        let task = Task { () throws -> AuthSession in
            try await self.tokenRequest(grantType: "refresh_token", body: ["refresh_token": s.refreshToken])
        }
        refreshTask = task
        defer { refreshTask = nil }
        do {
            let fresh = try await task.value
            setSession(fresh)
            return fresh
        } catch let e as APIError {
            // Solo cerrar sesión si Supabase rechazó el token (no por falta de señal).
            if e.message.localizedCaseInsensitiveContains("refresh") || e.message.localizedCaseInsensitiveContains("invalid") {
                setSession(nil)
            }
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

    // Todas las filas de una tabla, por partes de 1000 (el máximo de Supabase).
    func fetchAll<T: Decodable>(_ table: String, order: String, filters: [URLQueryItem] = []) async throws -> [T] {
        var all: [T] = []
        let page = 1000
        while true {
            var items = [URLQueryItem(name: "select", value: "*"), URLQueryItem(name: "order", value: order),
                         URLQueryItem(name: "limit", value: String(page)), URLQueryItem(name: "offset", value: String(all.count))]
            items.append(contentsOf: filters)
            let data = try await request("GET", table, query: items)
            let rows = try decoder.decode([T].self, from: data)
            all.append(contentsOf: rows)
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
        }
        if message.localizedCaseInsensitiveContains("invalid login credentials") {
            message = "Correo o contraseña incorrectos."
        }
        throw APIError(message: message)
    }
}

// MARK: - Llavero (Keychain): la sesión queda guardada de forma segura.

enum Keychain {
    private static let service = "gymtrack.native.session"

    static func saveSession(_ s: AuthSession) {
        guard let data = try? JSONEncoder().encode(s) else { return }
        deleteSession()
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
            kSecValueData as String: data,
        ]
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
