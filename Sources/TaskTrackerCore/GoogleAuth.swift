import CryptoKit
import Darwin
import Foundation

/// OAuth "Desktop app" client, imported from the JSON downloaded from Google Cloud Console.
public struct OAuthClient: Codable, Sendable, Equatable {
    public var clientId: String
    public var clientSecret: String
    public var authURI: String
    public var tokenURI: String

    public static func parse(json data: Data) throws -> OAuthClient {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw TTError.invalidInput("File bukan JSON yang valid.")
        }
        if root["web"] != nil {
            throw TTError.invalidInput("Ini OAuth client tipe Web. Buat client tipe \"Desktop app\" di Google Cloud Console.")
        }
        guard let inst = root["installed"] as? [String: Any],
              let id = inst["client_id"] as? String, !id.isEmpty,
              let secret = inst["client_secret"] as? String else {
            throw TTError.invalidInput("JSON tidak berisi client \"installed\" (Desktop app).")
        }
        return OAuthClient(
            clientId: id,
            clientSecret: secret,
            authURI: inst["auth_uri"] as? String ?? "https://accounts.google.com/o/oauth2/auth",
            tokenURI: inst["token_uri"] as? String ?? "https://oauth2.googleapis.com/token"
        )
    }
}

public enum GoogleScopes {
    public static let all = [
        "https://www.googleapis.com/auth/spreadsheets",
        "https://www.googleapis.com/auth/drive",
    ]
}

public enum PKCE {
    public static func verifier() -> String {
        let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return String((0..<64).map { _ in chars.randomElement()! })
    }

    public static func challenge(for verifier: String) -> String {
        let hash = SHA256.hash(data: Data(verifier.utf8))
        return Data(hash).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// Tiny one-shot HTTP server on 127.0.0.1 to receive the OAuth redirect.
final class LoopbackServer: @unchecked Sendable {
    let fd: Int32
    let port: UInt16

    init() throws {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw TTError.oauth("Tidak bisa membuka socket lokal.") }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0, listen(fd, 4) == 0 else {
            close(fd)
            throw TTError.oauth("Tidak bisa membuka port lokal.")
        }
        var out = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &out) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &len) }
        }
        self.fd = fd
        self.port = UInt16(bigEndian: out.sin_port)
    }

    deinit { close(fd) }

    /// Blocks until a request with `code` or `error` arrives, or the timeout passes.
    func waitForRedirect(timeout: TimeInterval) throws -> [String: String] {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ms = Int32(max(0, min(1000, deadline.timeIntervalSinceNow * 1000)))
            guard poll(&pfd, 1, ms) > 0 else { continue }
            let client = accept(fd, nil, nil)
            guard client >= 0 else { continue }
            defer { close(client) }

            var buf = [UInt8](repeating: 0, count: 8192)
            let n = recv(client, &buf, buf.count, 0)
            guard n > 0 else { continue }
            let request = String(decoding: buf[0..<n], as: UTF8.self)
            let path = request.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
            let items = URLComponents(string: "http://127.0.0.1\(path)")?.queryItems ?? []
            var params: [String: String] = [:]
            for i in items { params[i.name] = i.value ?? "" }

            let done = params["code"] != nil || params["error"] != nil
            let body = done
                ? "<html><body style='font-family:-apple-system;padding:40px'><h2>Task Tracker</h2><p>Login selesai. Kembali ke aplikasi.</p></body></html>"
                : "Not found"
            let response = "HTTP/1.1 \(done ? "200 OK" : "404 Not Found")\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
            _ = response.withCString { send(client, $0, strlen($0), 0) }
            if done { return params }
        }
        throw TTError.oauth("Waktu login habis. Coba lagi.")
    }
}

public actor GoogleAuth {
    public static let shared = GoogleAuth()

    private var accessToken: String?
    private var expiry = Date.distantPast

    public init() {}

    public var hasClient: Bool { Keychain.read(Keychain.clientAccount) != nil }
    public var isConnected: Bool { Keychain.read(Keychain.refreshAccount) != nil }

    public func saveClient(_ client: OAuthClient) throws {
        try Keychain.write(JSONEncoder().encode(client), account: Keychain.clientAccount)
    }

    func client() throws -> OAuthClient {
        guard let data = Keychain.read(Keychain.clientAccount),
              let c = try? JSONDecoder().decode(OAuthClient.self, from: data) else { throw TTError.noClient }
        return c
    }

    /// Removes the login but keeps the OAuth client, so "Hubungkan ulang" works without re-importing.
    public func signOut() {
        Keychain.delete(Keychain.refreshAccount)
        accessToken = nil
        expiry = .distantPast
    }

    public func signIn(openBrowser: @escaping @Sendable (URL) async -> Void) async throws {
        let client = try client()
        let server = try LoopbackServer()
        let redirect = "http://127.0.0.1:\(server.port)"
        let verifier = PKCE.verifier()
        let state = UUID().uuidString

        var comps = URLComponents(string: client.authURI)!
        comps.queryItems = [
            .init(name: "client_id", value: client.clientId),
            .init(name: "redirect_uri", value: redirect),
            .init(name: "response_type", value: "code"),
            .init(name: "scope", value: GoogleScopes.all.joined(separator: " ")),
            .init(name: "code_challenge", value: PKCE.challenge(for: verifier)),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "access_type", value: "offline"),
            .init(name: "prompt", value: "consent"),
            .init(name: "state", value: state),
        ]
        await openBrowser(comps.url!)

        let params = try await withCheckedThrowingContinuation { (cont: CheckedContinuation<[String: String], Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                do { cont.resume(returning: try server.waitForRedirect(timeout: 300)) } catch { cont.resume(throwing: error) }
            }
        }
        if let err = params["error"] { throw TTError.oauth(err) }
        guard params["state"] == state, let code = params["code"] else {
            throw TTError.oauth("Respons login tidak valid.")
        }

        let json = try await tokenRequest(client, [
            "code": code,
            "client_id": client.clientId,
            "client_secret": client.clientSecret,
            "redirect_uri": redirect,
            "grant_type": "authorization_code",
            "code_verifier": verifier,
        ])
        guard let refresh = json["refresh_token"] as? String else {
            throw TTError.oauth("Google tidak mengirim refresh token.")
        }
        try Keychain.write(Data(refresh.utf8), account: Keychain.refreshAccount)
        store(json)
    }

    public func token() async throws -> String {
        if let t = accessToken, expiry > Date().addingTimeInterval(60) { return t }
        let client = try client()
        guard let data = Keychain.read(Keychain.refreshAccount) else { throw TTError.notConnected }
        let json: [String: Any]
        do {
            json = try await tokenRequest(client, [
                "refresh_token": String(decoding: data, as: UTF8.self),
                "client_id": client.clientId,
                "client_secret": client.clientSecret,
                "grant_type": "refresh_token",
            ])
        } catch TTError.oauth(let msg) where msg.contains("invalid_grant") {
            signOut()
            throw TTError.notConnected
        }
        store(json)
        guard let t = accessToken else { throw TTError.oauth("Token kosong.") }
        return t
    }

    private func store(_ json: [String: Any]) {
        accessToken = json["access_token"] as? String
        let secs = (json["expires_in"] as? Double) ?? Double(json["expires_in"] as? Int ?? 3600)
        expiry = Date().addingTimeInterval(secs)
    }

    private func tokenRequest(_ client: OAuthClient, _ form: [String: String]) async throws -> [String: Any] {
        var req = URLRequest(url: URL(string: client.tokenURI)!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        req.httpBody = form.map { k, v in
            "\(k)=\(v.addingPercentEncoding(withAllowedCharacters: allowed) ?? v)"
        }.joined(separator: "&").data(using: .utf8)

        let (data, resp) = try await URLSession.shared.data(for: req)
        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
            let err = json["error"] as? String ?? "unknown"
            let desc = json["error_description"] as? String ?? ""
            throw TTError.oauth("\(err) \(desc)".trimmingCharacters(in: .whitespaces))
        }
        return json
    }
}
