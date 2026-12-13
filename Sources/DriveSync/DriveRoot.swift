import Foundation

/// The one "Drive Sync" folder at the top of My Drive. Every synced folder goes inside it.
/// All engines share this actor, so the folder is made only once.
actor DriveRoot {
    static let name = "Drive Sync"
    private static let key = "driveRootID"

    private let drive: DriveClient
    private var cached: String?
    private var inflight: Task<String, Error>?

    init(drive: DriveClient) {
        self.drive = drive
    }

    /// The saved ID, for links. It may be stale until the next sync checks it.
    nonisolated static var savedID: String? { UserDefaults.standard.string(forKey: key) }

    nonisolated static func forget() {
        UserDefaults.standard.removeObject(forKey: key)
    }

    /// Returns the folder ID. With `verify`, checks Drive again (use it when a child folder vanished).
    func id(verify: Bool = false) async throws -> String {
        if let cached, !verify { return cached }
        if let inflight { return try await inflight.value }
        let task = Task { try await resolve() }
        inflight = task
        defer { inflight = nil }
        let id = try await task.value
        cached = id
        return id
    }

    func reset() {
        cached = nil
    }

    private func resolve() async throws -> String {
        if let saved = Self.savedID, try await drive.folderExists(saved) { return saved }
        let id: String
        if let found = try await drive.findTopFolder(name: Self.name) {
            id = found
        } else {
            id = try await drive.createFolder(name: Self.name, parent: nil)
        }
        UserDefaults.standard.set(id, forKey: Self.key)
        return id
    }
}
