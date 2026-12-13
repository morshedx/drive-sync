import Foundation

/// Minimal Google Drive v3 client: folders, resumable uploads, trash.
struct DriveClient: Sendable {
    let auth: GoogleAuth

    private static let api = "https://www.googleapis.com/drive/v3/files"
    private static let upload = "https://www.googleapis.com/upload/drive/v3/files"
    private static let folderType = "application/vnd.google-apps.folder"

    /// False when the folder is gone or in the trash.
    func folderExists(_ id: String) async throws -> Bool {
        do {
            let (data, _) = try await send("GET", "\(Self.api)/\(id)?fields=id,trashed")
            return (Self.json(data)["trashed"] as? Bool) != true
        } catch AppError.http(404, _) {
            return false
        }
    }

    /// Finds a folder at the top of My Drive that this app made earlier (for example, before a reinstall).
    func findTopFolder(name: String) async throws -> String? {
        let safe = name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
        let query = "name = '\(safe)' and mimeType = '\(Self.folderType)' and 'root' in parents and trashed = false"
        let (data, _) = try await send("GET", "\(Self.api)?q=\(Self.escape(query))&fields=\(Self.escape("files(id)"))&pageSize=1")
        let files = Self.json(data)["files"] as? [[String: Any]]
        return files?.first?["id"] as? String
    }

    func accountEmail() async throws -> String? {
        let (data, _) = try await send("GET", "https://www.googleapis.com/drive/v3/about?fields=\(Self.escape("user(emailAddress)"))")
        return (Self.json(data)["user"] as? [String: Any])?["emailAddress"] as? String
    }

    func createFolder(name: String, parent: String?) async throws -> String {
        var meta: [String: Any] = ["name": name, "mimeType": Self.folderType]
        if let parent { meta["parents"] = [parent] }
        let (data, _) = try await send("POST", "\(Self.api)?fields=id", json: meta)
        return try Self.id(data)
    }

    func uploadNew(file: URL, name: String, parent: String) async throws -> String {
        let (_, resp) = try await send(
            "POST", "\(Self.upload)?uploadType=resumable&fields=id",
            json: ["name": name, "parents": [parent]])
        return try await put(file, session: resp)
    }

    func replaceContent(id: String, file: URL) async throws -> String {
        let (_, resp) = try await send("PATCH", "\(Self.upload)/\(id)?uploadType=resumable&fields=id", json: [:])
        return try await put(file, session: resp)
    }

    /// Moves the item to the Drive trash. Google keeps it there for 30 days.
    func trash(_ id: String) async throws {
        do {
            _ = try await send("PATCH", "\(Self.api)/\(id)?fields=id", json: ["trashed": true])
        } catch AppError.http(404, _) {
            // Already gone.
        }
    }

    // MARK: - Transport

    private func put(_ file: URL, session resp: HTTPURLResponse) async throws -> String {
        guard let location = resp.value(forHTTPHeaderField: "Location") else { throw AppError.badResponse }
        let (data, _) = try await send("PUT", location, file: file)
        return try Self.id(data)
    }

    private func send(
        _ method: String, _ url: String, json: [String: Any]? = nil, file: URL? = nil
    ) async throws -> (Data, HTTPURLResponse) {
        var attempt = 0
        while true {
            guard let target = URL(string: url) else { throw AppError.badResponse }
            var req = URLRequest(url: target)
            req.httpMethod = method
            req.setValue("Bearer \(try await auth.accessToken())", forHTTPHeaderField: "Authorization")
            if let json {
                req.httpBody = try JSONSerialization.data(withJSONObject: json)
                req.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
            }
            let (data, raw) = if let file {
                try await URLSession.shared.upload(for: req, fromFile: file)
            } else {
                try await URLSession.shared.data(for: req)
            }
            guard let http = raw as? HTTPURLResponse else { throw AppError.badResponse }
            let code = http.statusCode
            if (200..<300).contains(code) { return (data, http) }

            attempt += 1
            if code == 401 && attempt == 1 {
                await auth.invalidate()
                continue
            }
            let body = String(decoding: data, as: UTF8.self)
            let retry = code == 429 || code >= 500 || (code == 403 && body.contains("ateLimitExceeded"))
            if retry && attempt <= 5 {
                try await Task.sleep(nanoseconds: UInt64(1 << attempt) * 1_000_000_000)
                continue
            }
            throw AppError.http(code, Self.message(data))
        }
    }

    private static func escape(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    private static func json(_ data: Data) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    private static func id(_ data: Data) throws -> String {
        guard let id = json(data)["id"] as? String else { throw AppError.badResponse }
        return id
    }

    private static func message(_ data: Data) -> String {
        if let err = json(data)["error"] as? [String: Any], let msg = err["message"] as? String { return msg }
        return String(String(decoding: data, as: UTF8.self).prefix(200))
    }
}
