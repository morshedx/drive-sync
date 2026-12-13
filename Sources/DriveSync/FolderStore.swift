import Foundation

/// One local folder that the user added.
/// The `id` stays the same when the folder moves, so its Drive copy and sync state stay linked.
struct FolderConfig: Codable, Identifiable, Equatable {
    var id = UUID()
    var path: String
    var paused = false

    var url: URL { URL(fileURLWithPath: path) }
    var name: String { url.lastPathComponent }
    var displayPath: String { (path as NSString).abbreviatingWithTildeInPath }
}

enum FolderStore {
    private static let key = "folders"

    static func load() -> [FolderConfig] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let folders = try? JSONDecoder().decode([FolderConfig].self, from: data) else { return [] }
        return folders
    }

    static func save(_ folders: [FolderConfig]) {
        guard let data = try? JSONEncoder().encode(folders) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    enum Overlap {
        case same(FolderConfig)
        case inside(FolderConfig)
        case holds(FolderConfig)
    }

    /// A folder must not be inside, or hold, a folder that is already on the list:
    /// that would upload the same files twice.
    static func overlap(of path: String, in folders: [FolderConfig], ignoring id: UUID? = nil) -> Overlap? {
        let new = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        for folder in folders where folder.id != id {
            let old = folder.url.resolvingSymlinksInPath().path
            if new == old { return .same(folder) }
            if new.hasPrefix(old + "/") { return .inside(folder) }
            if old.hasPrefix(new + "/") { return .holds(folder) }
        }
        return nil
    }
}
