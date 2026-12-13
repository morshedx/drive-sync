import AppKit
import Network
import ServiceManagement

/// Owns the menu bar item, the folder list and one sync engine for each active folder.
@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private struct Runtime {
        let engine: SyncEngine
        let watcher: FolderWatcher
    }

    private enum Overall {
        case notSetUp, upToDate, paused, syncing(Int), attention(Int)
    }

    private static let periodicSync: TimeInterval = 600
    private static let emailKey = "accountEmail"

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var iconMark: MenuBarIcon.Mark?
    private var iconLabel = ""
    private var iconTimer: Timer?
    private var iconFrame = 0
    private let auth = GoogleAuth()
    private lazy var drive = DriveClient(auth: auth)
    private lazy var driveRoot = DriveRoot(drive: drive)
    private let pathMonitor = NWPathMonitor()

    private var folders = FolderStore.load()
    private var runtimes: [UUID: Runtime] = [:]
    private var reports: [UUID: FolderReport] = [:]
    private var hasClient = Keychain.client != nil
    private var signedIn = false
    private var signingIn = false
    private var online = true
    private var timer: Timer?

    // Items of the open menu, so they can change while it stays open.
    private var menuOpen = false
    private var headerView: InfoView?
    private var rowItems: [UUID: NSMenuItem] = [:]
    private var infoViews: [UUID: InfoView] = [:]

    // MARK: - Life cycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        signedIn = auth.isSignedIn
        NSApp.mainMenu = Self.editMenu()

        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu

        timer = Timer.scheduledTimer(withTimeInterval: Self.periodicSync, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.syncAll() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(syncAll), name: NSWorkspace.didWakeNotification, object: nil)
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let up = path.status == .satisfied
            Task { @MainActor in self?.networkChanged(up) }
        }
        pathMonitor.start(queue: .main)

        startAll()
        if signedIn && UserDefaults.standard.string(forKey: Self.emailKey) == nil { fetchEmail() }
        updateIcon()
    }

    private var isReady: Bool { hasClient && signedIn }

    private func startAll() {
        guard isReady else { return }
        for folder in folders where !folder.paused { start(folder) }
    }

    private func stopAll() {
        for id in Array(runtimes.keys) { stop(id) }
    }

    private func start(_ folder: FolderConfig) {
        stop(folder.id)
        guard isReady else { return }
        let id = folder.id
        let engine = SyncEngine(id: id, folder: folder.url, drive: drive, root: driveRoot) { [weak self] report in
            self?.received(report, for: id)
        }
        let watcher = FolderWatcher(path: folder.url.path) {
            Task { await engine.sync() }
        }
        runtimes[id] = Runtime(engine: engine, watcher: watcher)
        Task {
            await engine.publish()
            await engine.sync()
        }
    }

    private func stop(_ id: UUID) {
        guard let runtime = runtimes.removeValue(forKey: id) else { return }
        runtime.watcher.stop()
        Task { await runtime.engine.stop() }
    }

    private func received(_ report: FolderReport, for id: UUID) {
        guard runtimes[id] != nil else { return }
        reports[id] = report
        if case .failed = report.phase, !auth.isSignedIn {
            // The refresh token was revoked: go back to the setup menu.
            signedIn = false
            stopAll()
        }
        updateIcon()
        refreshOpenMenu()
    }

    private func networkChanged(_ up: Bool) {
        defer { online = up }
        if up && !online { syncAll() }
    }

    // MARK: - State

    private var activeReports: [FolderReport] {
        folders.filter { !$0.paused }.compactMap { reports[$0.id] }
    }

    private var overall: Overall {
        guard isReady, !folders.isEmpty else { return .notSetUp }
        let problems = activeReports.filter(\.isProblem).count
        if problems > 0 { return .attention(problems) }
        let busy = activeReports.filter(\.isSyncing).count
        if busy > 0 { return .syncing(busy) }
        if folders.allSatisfy(\.paused) { return .paused }
        return .upToDate
    }

    private func updateIcon() {
        let mark: MenuBarIcon.Mark
        let label: String
        switch overall {
        case .notSetUp: (mark, label) = (.off, "Drive Sync: not set up")
        case .upToDate: (mark, label) = (.check, "Drive Sync: all folders are up to date")
        case .paused: (mark, label) = (.pause, "Drive Sync: all folders are paused")
        case .syncing(let n): (mark, label) = (.upload, "Drive Sync: \(Self.syncingText(n))")
        case .attention(let n): (mark, label) = (.cross, "Drive Sync: \(Self.attentionText(n))")
        }
        iconLabel = label
        statusItem.button?.toolTip = label
        statusItem.button?.setAccessibilityLabel(label)

        // Progress calls this for every file: redraw only when the state changes,
        // so the animation does not restart.
        guard mark != iconMark else { return }
        iconMark = mark
        iconTimer?.invalidate()
        iconTimer = nil
        statusItem.button?.image = MenuBarIcon.image(mark, label: label)

        if mark == .upload && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            iconFrame = 0
            let timer = Timer(timeInterval: Tokens.Motion.frameInterval, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.animateUpload() }
            }
            // Common modes, so the arrow keeps moving while the menu is open.
            RunLoop.main.add(timer, forMode: .common)
            iconTimer = timer
        }
    }

    /// Moves the upload arrow up and down in a smooth loop.
    private func animateUpload() {
        iconFrame = (iconFrame + 1) % Tokens.Motion.framesPerCycle
        let phase = CGFloat(iconFrame) / CGFloat(Tokens.Motion.framesPerCycle) * 2 * .pi
        let lift = -Tokens.Motion.lift * sin(phase)
        statusItem.button?.image = MenuBarIcon.image(.upload, lift: lift, label: iconLabel)
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        rowItems = [:]
        infoViews = [:]
        headerView = nil
        if case .notSetUp = overall {
            buildSetupMenu(menu)
        } else {
            buildMainMenu(menu)
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        if menu == statusItem.menu { menuOpen = true }
    }

    func menuDidClose(_ menu: NSMenu) {
        if menu == statusItem.menu { menuOpen = false }
    }

    private func buildSetupMenu(_ menu: NSMenu) {
        let header = InfoView()
        header.set(
            title: "Set up Drive Sync",
            detail: signingIn ? "Finish signing in in your browser." : "Do these three steps once.")
        menu.addItem(viewItem(header))
        menu.addItem(.separator())
        add(menu, "1. Set Google Client…", #selector(setClient)).state = hasClient ? .on : .off
        let signIn = add(menu, "2. Sign In with Google…", #selector(signIn), enabled: hasClient && !signedIn && !signingIn)
        signIn.state = signedIn ? .on : .off
        add(menu, "3. Add Folder…", #selector(addFolder), enabled: isReady)
        menu.addItem(.separator())
        addLoginItem(menu)
        if signedIn { add(menu, "Sign Out", #selector(signOut)) }
        menu.addItem(.separator())
        add(menu, "Quit Drive Sync", #selector(NSApplication.terminate(_:)), key: "q", target: NSApp)
    }

    private func buildMainMenu(_ menu: NSMenu) {
        let header = InfoView()
        configureHeader(header)
        headerView = header
        menu.addItem(viewItem(header))
        menu.addItem(.separator())
        for folder in folders { menu.addItem(folderItem(folder)) }
        menu.addItem(.separator())
        add(menu, "Add Folder…", #selector(addFolder))
        let syncing: Bool
        if case .syncing = overall { syncing = true } else { syncing = false }
        add(menu, "Sync All Now", #selector(syncAll), key: "s", enabled: !syncing)
        add(menu, "Open Google Drive", #selector(openDriveRoot))
        menu.addItem(.separator())
        let email = UserDefaults.standard.string(forKey: Self.emailKey)
        add(menu, email.map { "Signed in as \($0)" } ?? "Signed in to Google", nil, enabled: false)
        addLoginItem(menu)
        add(menu, "Set Google Client…", #selector(setClient))
        add(menu, "Sign Out", #selector(signOut))
        menu.addItem(.separator())
        add(menu, "Quit Drive Sync", #selector(NSApplication.terminate(_:)), key: "q", target: NSApp)
    }

    private func folderItem(_ folder: FolderConfig) -> NSMenuItem {
        let item = NSMenuItem()
        item.image = NSImage(systemSymbolName: Tokens.Symbol.folder, accessibilityDescription: nil)
        item.attributedTitle = rowTitle(folder)

        let sub = NSMenu()
        sub.autoenablesItems = false
        let info = InfoView()
        configureInfo(info, folder)
        sub.addItem(viewItem(info))
        sub.addItem(.separator())

        let report = reports[folder.id]
        if !folder.paused, report?.phase == .missing {
            add(sub, "Try Again", #selector(syncFolder(_:)), folder: folder)
            add(sub, "Choose New Location…", #selector(relocateFolder(_:)), folder: folder)
        } else {
            add(sub, "Open Folder", #selector(openFolder(_:)), folder: folder)
            add(sub, "Open in Google Drive", #selector(openFolderInDrive(_:)), folder: folder,
                enabled: report?.driveID != nil)
            sub.addItem(.separator())
            add(sub, "Sync Now", #selector(syncFolder(_:)), folder: folder,
                enabled: !folder.paused && report?.isSyncing != true)
            add(sub, folder.paused ? "Resume Syncing" : "Pause Syncing", #selector(togglePause(_:)), folder: folder)
        }
        sub.addItem(.separator())
        add(sub, "Remove Folder…", #selector(removeFolder(_:)), folder: folder)
        item.submenu = sub

        rowItems[folder.id] = item
        infoViews[folder.id] = info
        return item
    }

    private func refreshOpenMenu() {
        guard menuOpen else { return }
        if let headerView { configureHeader(headerView) }
        for folder in folders {
            rowItems[folder.id]?.attributedTitle = rowTitle(folder)
            if let view = infoViews[folder.id] { configureInfo(view, folder) }
        }
    }

    private func configureHeader(_ view: InfoView) {
        let title: String
        switch overall {
        case .syncing(let n): title = Self.syncingText(n)
        case .attention(let n): title = Self.attentionText(n)
        default: title = activeReports.isEmpty ? "All folders are paused" : "All folders are up to date"
        }
        let last = activeReports.compactMap(\.lastSync).max()
        view.set(title: title, detail: last.map { "Last sync \(Self.when($0))" } ?? "Not synced yet")
    }

    /// The short status on the right of a folder row.
    private func rowStatus(_ folder: FolderConfig) -> (text: String, danger: Bool) {
        if folder.paused { return ("Paused", false) }
        guard let report = reports[folder.id] else { return ("Waiting", false) }
        switch report.phase {
        case .idle: return (report.lastSync == nil ? "Not synced yet" : "Up to date", false)
        case .syncing(let done, let total, _): return (total == 0 ? "Checking" : "\(done) of \(total)", false)
        case .failed: return ("Error", true)
        case .missing: return ("Not found", true)
        }
    }

    private func rowTitle(_ folder: FolderConfig) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.tabStops = [NSTextTab(textAlignment: .right, location: Tokens.Size.statusTab)]
        let status = rowStatus(folder)
        let title = NSMutableAttributedString(
            string: folder.name + "\t", attributes: [.font: Tokens.Font.menu, .paragraphStyle: style])
        title.append(NSAttributedString(string: status.text, attributes: [
            .font: Tokens.Font.menu,
            .paragraphStyle: style,
            .foregroundColor: status.danger ? Tokens.Color.danger : Tokens.Color.menuTextSecondary,
        ]))
        return title
    }

    private func configureInfo(_ view: InfoView, _ folder: FolderConfig) {
        let report = reports[folder.id] ?? FolderReport()
        if folder.paused {
            view.set(title: "Paused", detail: folder.displayPath)
            return
        }
        switch report.phase {
        case .idle:
            let items = report.items == 1 ? "1 item" : "\(report.items) items"
            let title = report.lastSync.map { "Up to date, synced \(Self.when($0))" } ?? "Not synced yet"
            view.set(title: title, detail: "\(folder.displayPath), \(items)")
        case .syncing(let done, let total, let current):
            if total == 0 {
                view.set(title: "Checking for changes", detail: folder.displayPath)
            } else {
                view.set(title: "Uploading \(done + 1) of \(total)", detail: current, progress: (done, total))
            }
        case .failed(let message):
            view.set(title: "Sync failed", detail: message, danger: true)
        case .missing:
            view.set(title: "Folder not found", detail: Self.missingText(folder), danger: true)
        }
    }

    // MARK: - Menu helpers

    @discardableResult
    private func add(
        _ menu: NSMenu, _ title: String, _ action: Selector?, key: String = "",
        folder: FolderConfig? = nil, enabled: Bool = true, target: AnyObject? = nil
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = target ?? self
        item.isEnabled = enabled
        item.representedObject = folder?.id
        menu.addItem(item)
        return item
    }

    private func addLoginItem(_ menu: NSMenu) {
        add(menu, "Launch at Login", #selector(toggleLaunchAtLogin)).state =
            SMAppService.mainApp.status == .enabled ? .on : .off
    }

    private func viewItem(_ view: NSView) -> NSMenuItem {
        let item = NSMenuItem()
        item.view = view
        item.isEnabled = false
        return item
    }

    private func folder(from sender: Any?) -> FolderConfig? {
        guard let id = (sender as? NSMenuItem)?.representedObject as? UUID else { return nil }
        return folders.first { $0.id == id }
    }

    // MARK: - Actions

    @objc private func syncAll() {
        for runtime in runtimes.values {
            Task { await runtime.engine.sync() }
        }
    }

    @objc private func syncFolder(_ sender: Any?) {
        guard let folder = folder(from: sender) else { return }
        if let runtime = runtimes[folder.id] {
            Task { await runtime.engine.sync() }
        } else {
            start(folder)
        }
    }

    @objc private func addFolder() {
        guard let url = chooseFolder(prompt: "Add Folder") else { return }
        if let overlap = FolderStore.overlap(of: url.path, in: folders) {
            showOverlap(overlap, new: url)
            return
        }
        let folder = FolderConfig(path: url.path)
        folders.append(folder)
        FolderStore.save(folders)
        start(folder)
        updateIcon()
    }

    @objc private func relocateFolder(_ sender: Any?) {
        guard var folder = folder(from: sender),
              let url = chooseFolder(prompt: "Choose") else { return }
        if let overlap = FolderStore.overlap(of: url.path, in: folders, ignoring: folder.id) {
            showOverlap(overlap, new: url)
            return
        }
        folder.path = url.path
        replace(folder)
        if !folder.paused { start(folder) }
    }

    @objc private func togglePause(_ sender: Any?) {
        guard var folder = folder(from: sender) else { return }
        folder.paused.toggle()
        replace(folder)
        if folder.paused { stop(folder.id) } else { start(folder) }
        updateIcon()
    }

    @objc private func removeFolder(_ sender: Any?) {
        guard let folder = folder(from: sender) else { return }
        let alert = NSAlert()
        alert.messageText = "Stop syncing “\(folder.name)”?"
        alert.informativeText = "Drive Sync stops watching this folder. The copy in Google Drive stays, and nothing on this Mac changes."
        alert.addButton(withTitle: "Stop Syncing")
        alert.addButton(withTitle: "Cancel")
        guard run(alert) == .alertFirstButtonReturn else { return }
        stop(folder.id)
        folders.removeAll { $0.id == folder.id }
        reports[folder.id] = nil
        FolderStore.save(folders)
        SyncEngine.deleteState(for: folder.id)
        updateIcon()
    }

    @objc private func openFolder(_ sender: Any?) {
        guard let folder = folder(from: sender) else { return }
        NSWorkspace.shared.open(folder.url)
    }

    @objc private func openFolderInDrive(_ sender: Any?) {
        guard let folder = folder(from: sender), let id = reports[folder.id]?.driveID else { return }
        openDrive(folderID: id)
    }

    @objc private func openDriveRoot() {
        openDrive(folderID: DriveRoot.savedID)
    }

    private func openDrive(folderID: String?) {
        let link = folderID.map { "https://drive.google.com/drive/folders/\($0)" } ?? "https://drive.google.com/"
        if let url = URL(string: link) { NSWorkspace.shared.open(url) }
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            showError("Launch at Login did not change", error)
        }
    }

    @objc private func setClient() {
        let idField = NSTextField(string: Keychain.get("clientID") ?? "")
        idField.placeholderString = "…apps.googleusercontent.com"
        let secretField = NSSecureTextField(string: Keychain.get("clientSecret") ?? "")
        let fields = NSStackView(views: [
            Self.fieldLabel("Client ID"), idField,
            Self.fieldLabel("Client secret"), secretField,
        ])
        fields.orientation = .vertical
        fields.alignment = .leading
        fields.spacing = Tokens.Space.s1
        fields.setCustomSpacing(Tokens.Space.s3, after: idField)
        for field in [idField, secretField] {
            field.widthAnchor.constraint(equalToConstant: Tokens.Size.alertField).isActive = true
        }
        fields.frame.size = fields.fittingSize

        let alert = NSAlert()
        alert.messageText = "Connect to Google"
        alert.informativeText = "Paste the client ID and secret of a “Desktop app” OAuth client from Google Cloud Console. The README shows how to make one."
        alert.accessoryView = fields
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = idField
        guard run(alert) == .alertFirstButtonReturn else { return }

        let id = idField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = secretField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, !secret.isEmpty else { return }
        if id != Keychain.get("clientID") && signedIn {
            // A token from another client does not work with the new one.
            stopAll()
            Keychain.set("refreshToken", nil)
            signedIn = false
        }
        Keychain.set("clientID", id)
        Keychain.set("clientSecret", secret)
        hasClient = true
        updateIcon()
    }

    @objc private func signIn() {
        guard let client = Keychain.client, !signingIn else { return }
        signingIn = true
        Task {
            defer { signingIn = false }
            do {
                try await auth.signIn(clientID: client.id, secret: client.secret)
                signedIn = true
                await driveRoot.reset()
                fetchEmail()
                startAll()
                updateIcon()
            } catch {
                showError("Sign-in did not finish", error)
            }
        }
    }

    @objc private func signOut() {
        stopAll()
        reports = [:]
        signedIn = false
        UserDefaults.standard.removeObject(forKey: Self.emailKey)
        DriveRoot.forget()
        updateIcon()
        Task {
            await auth.signOut()
            await driveRoot.reset()
        }
    }

    private func fetchEmail() {
        Task {
            if let email = try? await drive.accountEmail() {
                UserDefaults.standard.set(email, forKey: Self.emailKey)
            }
        }
    }

    // MARK: - Dialogs

    private func run(_ alert: NSAlert) -> NSApplication.ModalResponse {
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal()
    }

    private func chooseFolder(prompt: String) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = prompt
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func showOverlap(_ overlap: FolderStore.Overlap, new url: URL) {
        let name = url.lastPathComponent
        let alert = NSAlert()
        switch overlap {
        case .same:
            alert.messageText = "Drive Sync already syncs “\(name)”"
            alert.informativeText = "Each folder can be on the list only once."
        case .inside(let other):
            alert.messageText = "“\(name)” is inside “\(other.name)”"
            alert.informativeText = "Drive Sync already syncs “\(other.name)”, and its files include this folder."
        case .holds(let other):
            alert.messageText = "“\(name)” holds “\(other.name)”"
            alert.informativeText = "Drive Sync already syncs “\(other.name)”. Remove it first, then add “\(name)”."
        }
        _ = run(alert)
    }

    private func showError(_ title: String, _ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        _ = run(alert)
    }

    private func replace(_ folder: FolderConfig) {
        guard let index = folders.firstIndex(where: { $0.id == folder.id }) else { return }
        folders[index] = folder
        FolderStore.save(folders)
    }

    // MARK: - Text

    private static func syncingText(_ n: Int) -> String {
        n == 1 ? "Syncing 1 folder" : "Syncing \(n) folders"
    }

    private static func attentionText(_ n: Int) -> String {
        n == 1 ? "1 folder needs attention" : "\(n) folders need attention"
    }

    private static func missingText(_ folder: FolderConfig) -> String {
        let parts = folder.url.pathComponents
        if parts.count > 2, parts[1] == "Volumes" {
            return "The folder is on the disk “\(parts[2])”, which is not connected. Connect the disk, or choose where the folder is now."
        }
        return "The folder was moved or deleted. Choose where the folder is now, or remove it."
    }

    private static func when(_ date: Date) -> String {
        let time = DateFormatter.localizedString(from: date, dateStyle: .none, timeStyle: .short)
        if Calendar.current.isDateInToday(date) { return "today at \(time)" }
        if Calendar.current.isDateInYesterday(date) { return "yesterday at \(time)" }
        return DateFormatter.localizedString(from: date, dateStyle: .medium, timeStyle: .short)
    }

    private static func fieldLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = Tokens.Font.small
        label.textColor = Tokens.Color.menuTextSecondary
        return label
    }

    /// Accessory apps have no visible menu bar, but the Edit menu makes ⌘C and ⌘V work in alerts.
    private static func editMenu() -> NSMenu {
        let main = NSMenu()
        let editItem = NSMenuItem()
        main.addItem(editItem)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        return main
    }
}
