import Foundation

/// What the menu shows for one folder.
struct FolderReport {
    enum Phase: Equatable {
        case idle
        case syncing(done: Int, total: Int, current: String?)
        case failed(String)
        case missing
    }

    var phase: Phase = .idle
    var lastSync: Date?
    var items = 0
    var driveID: String?

    var isSyncing: Bool { if case .syncing = phase { return true } else { return false } }
    var isProblem: Bool {
        switch phase {
        case .failed, .missing: return true
        default: return false
        }
    }
}

/// One-way mirror of one local folder into its own folder inside "Drive Sync" on Drive.
/// Local adds and edits are uploaded. Local deletes move the Drive copy to the Drive trash.
actor SyncEngine {
    struct Entry: Codable {
        var id: String
        var isDir: Bool
        var size: Int64
        var mtime: Double
    }

    struct State: Codable {
        var rootID: String?
        var entries: [String: Entry] = [:]
        var lastSync: Date?
    }

    private struct LocalItem {
        let url: URL
        let isDir: Bool
        let size: Int64
        let mtime: Double
    }

    typealias Reporter = @MainActor @Sendable (FolderReport) -> Void

    let folder: URL
    private let drive: DriveClient
    private let root: DriveRoot
    private let report: Reporter
    private let stateURL: URL
    private var current: FolderReport
    private var running = false
    private var pending = false
    private var stopped = false

    init(id: UUID, folder: URL, drive: DriveClient, root: DriveRoot, report: @escaping Reporter) {
        self.folder = folder.resolvingSymlinksInPath()
        self.drive = drive
        self.root = root
        self.report = report
        stateURL = Self.stateURL(for: id)
        let state = Self.load(stateURL)
        current = FolderReport(lastSync: state.lastSync, items: state.entries.count, driveID: state.rootID)
    }

    /// Removes the saved sync state of a folder. The files on Drive stay.
    nonisolated static func deleteState(for id: UUID) {
        try? FileManager.default.removeItem(at: stateURL(for: id))
    }

    func publish() async {
        await report(current)
    }

    func stop() {
        stopped = true
    }

    /// Runs a sync. A call during a run queues one more run after it.
    func sync() async {
        guard !stopped else { return }
        if running { pending = true; return }
        running = true
        repeat {
            pending = false
            await runOnce()
        } while pending && !stopped
        running = false
    }

    private func runOnce() async {
        var state = Self.load(stateURL)
        await set(.syncing(done: 0, total: 0, current: nil))
        var failures: [String] = []
        do {
            // 1. Read the local tree first. If the folder is missing, stop: nothing is trashed by mistake.
            let local = try scan()

            // 2. Make sure this folder's Drive copy exists. If it was deleted, upload everything again.
            let rootOK: Bool
            if let id = state.rootID { rootOK = try await drive.folderExists(id) } else { rootOK = false }
            if !rootOK {
                let parent = try await root.id(verify: state.rootID != nil)
                state = State()
                state.rootID = try await drive.createFolder(name: folder.lastPathComponent, parent: parent)
                save(state)
            }
            guard let rootID = state.rootID else { throw AppError.badResponse }
            current.driveID = rootID

            // 3. Removed (or file <-> folder swapped): trash only the top-most item of each removed tree.
            let gone = Set(state.entries.compactMap { key, entry in local[key]?.isDir == entry.isDir ? nil : key })
            var keep = Set<String>()
            for key in gone.sorted() where !hasAncestor(key, in: gone) {
                if stopped { return }
                do {
                    try await drive.trash(state.entries[key]!.id)
                } catch let error where isItemLevel(error) {
                    failures.append("\(key): \(error.localizedDescription)")
                    keep.insert(key)
                }
            }
            for key in gone where !keep.contains(key) { state.entries[key] = nil }
            if !gone.isEmpty { save(state) }

            // 4. New and changed items. Sorted, so a parent folder comes before its children.
            let todo = local.keys.sorted().filter { key in
                guard let entry = state.entries[key], let item = local[key] else { return true }
                return !item.isDir && (entry.size != item.size || entry.mtime != item.mtime)
            }
            for (index, key) in todo.enumerated() {
                if stopped { return }
                guard let item = local[key] else { continue }
                let name = (key as NSString).lastPathComponent
                await set(.syncing(done: index, total: todo.count, current: name))
                let parentKey = parent(of: key)
                guard let parentID = parentKey.isEmpty ? rootID : state.entries[parentKey]?.id else { continue }
                do {
                    let id: String
                    if item.isDir {
                        id = try await drive.createFolder(name: name, parent: parentID)
                    } else if let old = state.entries[key] {
                        do {
                            id = try await drive.replaceContent(id: old.id, file: item.url)
                        } catch AppError.http(404, _) {
                            id = try await drive.uploadNew(file: item.url, name: name, parent: parentID)
                        }
                    } else {
                        id = try await drive.uploadNew(file: item.url, name: name, parent: parentID)
                    }
                    state.entries[key] = Entry(id: id, isDir: item.isDir, size: item.size, mtime: item.mtime)
                } catch let error where isItemLevel(error) {
                    failures.append("\(key): \(error.localizedDescription)")
                }
                if index % 20 == 19 { save(state) }
            }

            state.lastSync = Date()
            save(state)
            current.lastSync = state.lastSync
            current.items = local.count
            if failures.isEmpty {
                await set(.idle)
            } else {
                await set(.failed("\(failures.count) item(s) did not sync. \(failures[0])"))
            }
        } catch AppError.folderMissing {
            save(state)
            await set(.missing)
        } catch {
            save(state)
            await set(.failed(error.localizedDescription))
        }
    }

    private func set(_ phase: FolderReport.Phase) async {
        current.phase = phase
        if !stopped { await report(current) }
    }

    // MARK: - Local tree

    private func scan() throws -> [String: LocalItem] {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDir), isDir.boolValue else {
            throw AppError.folderMissing(folder.path)
        }
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]
        guard let walker = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles], errorHandler: { _, _ in true })
        else { throw AppError.folderMissing(folder.path) }

        let prefix = folder.path.hasSuffix("/") ? folder.path : folder.path + "/"
        var out: [String: LocalItem] = [:]
        for case let url as URL in walker {
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isSymbolicLink != true,
                  url.path.hasPrefix(prefix) else { continue }
            let rel = String(url.path.dropFirst(prefix.count))
            if rel.isEmpty || url.lastPathComponent == "Icon\r" { continue }
            out[rel] = LocalItem(
                url: url,
                isDir: values.isDirectory ?? false,
                size: Int64(values.fileSize ?? 0),
                mtime: values.contentModificationDate?.timeIntervalSince1970 ?? 0)
        }
        return out
    }

    private func parent(of key: String) -> String {
        guard let slash = key.lastIndex(of: "/") else { return "" }
        return String(key[..<slash])
    }

    private func hasAncestor(_ key: String, in set: Set<String>) -> Bool {
        var p = parent(of: key)
        while !p.isEmpty {
            if set.contains(p) { return true }
            p = parent(of: p)
        }
        return false
    }

    // MARK: - State file

    private static func stateURL(for id: UUID) -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DriveSync", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("state-\(id.uuidString).json")
    }

    private static func load(_ url: URL) -> State {
        guard let data = try? Data(contentsOf: url),
              let state = try? JSONDecoder().decode(State.self, from: data) else { return State() }
        return state
    }

    private func save(_ state: State) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: stateURL, options: .atomic)
    }
}
