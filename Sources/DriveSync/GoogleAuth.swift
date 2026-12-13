import AppKit
import CryptoKit
import Foundation
import Network

/// OAuth 2.0 for installed apps: browser sign-in, loopback redirect, PKCE.
actor GoogleAuth {
    static let scope = "https://www.googleapis.com/auth/drive.file"
    private static let tokenURL = URL(string: "https://oauth2.googleapis.com/token")!

    private var cached: String?
    private var expiry = Date.distantPast

    nonisolated var isSignedIn: Bool { Keychain.get("refreshToken") != nil }

    func signIn(clientID: String, secret: String) async throws {
        let receiver = try LoopbackReceiver()
        let port = try await receiver.start()
        let redirect = "http://127.0.0.1:\(port)"
        let verifier = Self.randomString(48)
        let challenge = Self.base64url(Data(SHA256.hash(data: Data(verifier.utf8))))
        let state = Self.randomString(16)

        var url = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        url.queryItems = [
            .init(name: "client_id", value: clientID),
            .init(name: "redirect_uri", value: redirect),
            .init(name: "response_type", value: "code"),
            .init(name: "scope", value: Self.scope),
            .init(name: "code_challenge", value: challenge),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "access_type", value: "offline"),
            .init(name: "prompt", value: "consent"),
            .init(name: "state", value: state),
        ]
        let authURL = url.url!
        await MainActor.run { _ = NSWorkspace.shared.open(authURL) }

        let reply = try await receiver.waitForRedirect()
        let query = Dictionary((reply.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        if let err = query["error"] { throw AppError.signIn(err) }
        guard query["state"] == state, let code = query["code"] else { throw AppError.signIn("bad redirect") }

        let token = try await Self.tokenRequest([
            "code": code,
            "client_id": clientID,
            "client_secret": secret,
            "redirect_uri": redirect,
            "grant_type": "authorization_code",
            "code_verifier": verifier,
        ])
        guard let refresh = token.refresh_token else { throw AppError.signIn("no refresh token") }
        Keychain.set("refreshToken", refresh)
        cached = token.access_token
        expiry = Date().addingTimeInterval(token.expires_in)
    }

    func accessToken() async throws -> String {
        if let cached, expiry > Date().addingTimeInterval(60) { return cached }
        guard let refresh = Keychain.get("refreshToken") else { throw AppError.notSignedIn }
        guard let client = Keychain.client else { throw AppError.noClient }
        do {
            let token = try await Self.tokenRequest([
                "client_id": client.id,
                "client_secret": client.secret,
                "refresh_token": refresh,
                "grant_type": "refresh_token",
            ])
            cached = token.access_token
            expiry = Date().addingTimeInterval(token.expires_in)
            return token.access_token
        } catch AppError.http(let code, let body) where code == 400 && body.contains("invalid_grant") {
            // Token was revoked or expired: force a new sign-in.
            Keychain.set("refreshToken", nil)
            throw AppError.notSignedIn
        }
    }

    func invalidate() {
        cached = nil
    }

    func signOut() async {
        if let refresh = Keychain.get("refreshToken"),
           let url = URL(string: "https://oauth2.googleapis.com/revoke?token=\(Self.formEscape(refresh))") {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            _ = try? await URLSession.shared.data(for: req)
        }
        Keychain.set("refreshToken", nil)
        cached = nil
    }

    // MARK: - Helpers

    private struct TokenResponse: Decodable {
        let access_token: String
        let expires_in: Double
        let refresh_token: String?
    }

    private static func tokenRequest(_ params: [String: String]) async throws -> TokenResponse {
        var req = URLRequest(url: tokenURL)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data(params.map { "\($0.key)=\(formEscape($0.value))" }.joined(separator: "&").utf8)
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw AppError.badResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw AppError.http(http.statusCode, String(decoding: data, as: UTF8.self))
        }
        return try JSONDecoder().decode(TokenResponse.self, from: data)
    }

    private static func formEscape(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    private static func randomString(_ bytes: Int) -> String {
        var buf = [UInt8](repeating: 0, count: bytes)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes, &buf)
        return base64url(Data(buf))
    }

    private static func base64url(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// One-shot HTTP listener on 127.0.0.1 that catches the OAuth redirect.
private final class LoopbackReceiver: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "drivesync.oauth")
    // All three are touched only on `queue`, or before the listener starts.
    private var ready: CheckedContinuation<UInt16, Error>?
    private var waiter: CheckedContinuation<URLComponents, Error>?
    private var result: Result<URLComponents, Error>?

    init() throws {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: params)
    }

    func start() async throws -> UInt16 {
        try await withCheckedThrowingContinuation { cont in
            ready = cont
            listener.stateUpdateHandler = { [weak self] state in
                guard let self, let ready = self.ready else { return }
                switch state {
                case .ready:
                    self.ready = nil
                    ready.resume(returning: self.listener.port?.rawValue ?? 0)
                case .failed(let err):
                    self.ready = nil
                    ready.resume(throwing: err)
                default:
                    break
                }
            }
            listener.newConnectionHandler = { [weak self] conn in self?.handle(conn) }
            listener.start(queue: queue)
            // Give up after 5 minutes.
            queue.asyncAfter(deadline: .now() + 300) { [weak self] in
                self?.deliver(.failure(AppError.signIn("timed out")))
            }
        }
    }

    func waitForRedirect() async throws -> URLComponents {
        try await withCheckedThrowingContinuation { cont in
            queue.async {
                if let result = self.result { cont.resume(with: result) } else { self.waiter = cont }
            }
        }
    }

    private func handle(_ conn: NWConnection) {
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
            guard let self,
                  let data, let text = String(data: data, encoding: .utf8),
                  let line = text.components(separatedBy: "\r\n").first else { conn.cancel(); return }
            let parts = line.split(separator: " ")
            guard parts.count >= 2,
                  let comps = URLComponents(string: "http://127.0.0.1" + parts[1]),
                  comps.queryItems?.contains(where: { $0.name == "code" || $0.name == "error" }) == true
            else {
                Self.respond(conn, status: "404 Not Found", body: "")
                return
            }
            Self.respond(conn, status: "200 OK", body: """
                <!doctype html><meta charset="utf-8"><title>Drive Sync</title>
                <main><h1>Drive Sync</h1><p>Sign-in done. You can close this tab.</p></main>
                """)
            self.deliver(.success(comps))
        }
    }

    private func deliver(_ r: Result<URLComponents, Error>) {
        guard result == nil else { return }
        result = r
        listener.cancel()
        waiter?.resume(with: r)
        waiter = nil
    }

    private static func respond(_ conn: NWConnection, status: String, body: String) {
        let bytes = Data(body.utf8)
        let head = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(bytes.count)\r\nConnection: close\r\n\r\n"
        conn.send(content: Data(head.utf8) + bytes, completion: .contentProcessed { _ in conn.cancel() })
    }
}
