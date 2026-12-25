import AppKit
import Carbon
import Observation
import os
import PaneCore
import ServiceManagement
import UniformTypeIdentifiers

@MainActor
@Observable
final class PaneModel {
    var configuration: Configuration {
        didSet {
            if !isReloading, settingsLoadError == nil {
                do { appliedData = try store.save(configuration) }
                catch { alert = "Couldn’t save settings: \(error.localizedDescription)" }
            }
            // Dragging a layout slider shouldn't re-register every hotkey on each tick.
            if configuration.apps != oldValue.apps || configuration.windowShortcuts != oldValue.windowShortcuts {
                updateHotKeys()
            }
        }
    }
    var isTrusted = Accessibility.isTrusted
    var shortcutErrors: [ShortcutTarget: String] = [:]
    var alert: String?
    var lastError: String?
    var settingsLoadError: String?
    /// An app chosen in settings that is waiting for its shortcut.
    var pendingApp: AppCatalog.App?
    var loginStatus = SMAppService.mainApp.status
    var isRecordingShortcut = false {
        didSet { updateHotKeys() }
    }

    private static let bundleIdentifier = Bundle.main.bundleIdentifier ?? "sh.saad.pane"
    private static let log = Logger(subsystem: bundleIdentifier, category: "actions")
    @ObservationIgnored private var store: SettingsStore
    /// The file contents already in effect, so Pane's own saves don't cause a reload.
    @ObservationIgnored private var appliedData: Data?
    var settingsURL: URL { store.url }
    @ObservationIgnored private var watcher: FileWatcher?
    @ObservationIgnored private var isReloading = false
    @ObservationIgnored private let hotKeys = HotKeyManager()
    @ObservationIgnored private let windows = WindowManager()
    @ObservationIgnored private let applications = ApplicationManager()
    @ObservationIgnored private var launching: Set<UInt32> = []
    @ObservationIgnored var showSettings: (() -> Void)?

    init() {
        let directory = Self.bundleIdentifier.hasSuffix(".dev") ? "pane-dev" : "pane"
        let store = SettingsStore(
            url: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/\(directory)/settings.json"),
            layout: .current
        )
        self.store = store
        do {
            configuration = try store.loadUpgrading()
            appliedData = try store.read()
        } catch {
            configuration = Configuration()
            settingsLoadError = Self.loadError(error)
        }
        watchSettings()
        hotKeys.onTrigger = { [weak self] target in self?.perform(target) }
        updateHotKeys()
        PaneRequest.listen(as: Self.bundleIdentifier) { [weak self] request in self?.answer(request) ?? [] }
        // Key names in settings follow the keyboard layout.
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.keyboardLayoutChanged() }
        }
        // macOS posts this whenever any app's Accessibility permission changes, so no polling is needed.
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.accessibilityChanged() }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshSystemStatus()
                self?.retryShortcuts()
            }
        }
    }

    func refreshSystemStatus() {
        let trusted = Accessibility.isTrusted
        if trusted != isTrusted { isTrusted = trusted }
        let login = SMAppService.mainApp.status
        if login != loginStatus { loginStatus = login }
    }

    private func accessibilityChanged() {
        Task {
            // The notification can arrive just before the new state is readable.
            try? await Task.sleep(for: .milliseconds(500))
            refreshSystemStatus()
            if !isTrusted, await Accessibility.isTrustedInFreshProcess() { relaunch() }
        }
    }

    /// Replaces this process with a new one that sees the current permission.
    private func relaunch() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.arguments = ["--settings"]
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, _ in
            Task { @MainActor in NSApplication.shared.terminate(nil) }
        }
    }

    /// Adds Pane to the Accessibility list (first time, macOS also prompts) and opens that list.
    func requestAccessibility() {
        refreshSystemStatus()
        guard !isTrusted else { return }
        Accessibility.requestAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch { alert = "Couldn’t update launch at login: \(error.localizedDescription)" }
        refreshSystemStatus()
    }

    func assignDefaultWindowShortcuts() {
        var updated = configuration
        updated.assignDefaultWindowShortcuts()
        configuration = updated
    }

    /// Asks for an app, which then waits in settings for its shortcut.
    func addApplication() {
        let panel = NSOpenPanel()
        panel.title = "Choose an application"
        panel.prompt = "Choose"
        panel.allowedContentTypes = [.applicationBundle]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.directoryURL = URL(filePath: "/Applications", directoryHint: .isDirectory)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let identifier = Bundle(url: url)?.bundleIdentifier else {
            alert = "This application has no bundle identifier."
            return
        }
        guard identifier != Self.bundleIdentifier else {
            alert = "Choose an application other than Pane."
            return
        }
        if let existing = configuration.apps.first(where: { $0.bundleIdentifier == identifier }) {
            alert = "\(existing.reference) already has the shortcut \(existing.shortcut.label)."
            return
        }
        pendingApp = AppCatalog.App(name: url.deletingPathExtension().lastPathComponent, bundleIdentifier: identifier)
    }

    func addPendingApp(with shortcut: Shortcut) {
        guard let app = pendingApp else { return }
        let binding = AppBinding(
            reference: store.catalog.reference(for: app.bundleIdentifier),
            bundleIdentifier: app.bundleIdentifier, shortcut: shortcut
        )
        if edit({ try $0.bind(binding) }) { pendingApp = nil }
    }

    func shortcut(for target: ShortcutTarget) -> Shortcut? {
        switch target {
        case .app(let id): configuration.apps.first { $0.id == id }?.shortcut
        case .window(let action): configuration.windowShortcuts[action]
        }
    }

    func assign(_ shortcut: Shortcut, to target: ShortcutTarget) {
        edit {
            switch target {
            case .app(let id):
                guard var app = $0.apps.first(where: { $0.id == id }) else { return }
                app.shortcut = shortcut
                try $0.bind(app)
            case .window(let action): try $0.bind(action, to: shortcut)
            }
        }
    }

    func keyLabel(for code: UInt32) -> String { store.layout.label(for: code) }

    @discardableResult
    private func edit(_ change: (inout Configuration) throws -> Void) -> Bool {
        var updated = configuration
        do { try change(&updated) }
        catch {
            alert = error.localizedDescription
            return false
        }
        configuration = updated
        return true
    }

    func revealSettings() {
        if !FileManager.default.fileExists(atPath: store.url.path) {
            do { try store.save(configuration) }
            catch { alert = "Couldn’t save settings: \(error.localizedDescription)" }
        }
        NSWorkspace.shared.activateFileViewerSelecting([store.url])
    }

    private static func loadError(_ error: any Error) -> String {
        "Couldn’t read settings: \(error.localizedDescription) Your existing file has been preserved."
    }

    private func watchSettings() {
        let files: Set = [store.url, store.url.resolvingSymlinksInPath()]
        guard watcher?.files != files else { return }
        watcher = FileWatcher(files: files) { [weak self] in
            MainActor.assumeIsolated { self?.reloadSettings() }
        }
    }

    private func reloadSettings(force: Bool = false) {
        watchSettings()
        do {
            guard let data = try store.read() else {
                appliedData = nil
                if settingsLoadError != nil { settingsLoadError = nil }
                return
            }
            guard force || data != appliedData else { return }
            let loaded = try store.loadUpgrading()
            appliedData = try store.read()
            if settingsLoadError != nil { settingsLoadError = nil }
            guard loaded != configuration else { return }
            isReloading = true
            defer { isReloading = false }
            configuration = loaded
        } catch {
            appliedData = nil
            settingsLoadError = Self.loadError(error)
        }
    }

    private func keyboardLayoutChanged() {
        let layout = KeyLayout.current
        guard layout != store.layout else { return }
        store.layout = layout
        reloadSettings(force: true)
    }

    private func answer(_ request: PaneRequest) -> [String] {
        switch request {
        case .reload:
            // Reread even unchanged settings: an app they name may have been installed since.
            reloadSettings(force: true)
            if let settingsLoadError { return [settingsLoadError] }
            updateHotKeys()
            refreshSystemStatus()
            let missing = configuration.apps.filter { $0.bundleIdentifier == nil }
            let conflicts = shortcutErrors.map { target, error in
                // Looking for a similar name scans every installed app, so only do it when asked.
                let app = missing.first { target == .app($0.id) }
                return "\(shortcut(for: target)?.label ?? "Shortcut"): \(app.map { store.catalog.missing($0.reference) } ?? error)"
            }.sorted()
            return conflicts + (isTrusted ? [] : ["Pane needs Accessibility access. Open Pane’s settings to allow it."])
        case .perform(let action):
            do {
                try perform(action)
                return []
            } catch { return [error.localizedDescription] }
        }
    }

    func importSettings() {
        let panel = NSOpenPanel()
        panel.title = "Import Settings"
        panel.message = "Importing replaces your current apps, shortcuts and layout."
        panel.prompt = "Import"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { configuration = try SettingsStore(url: url, layout: store.layout).load() }
        catch { alert = "Couldn’t import settings: \(error.localizedDescription)" }
    }

    func exportSettings() {
        let panel = NSSavePanel()
        panel.title = "Export Settings"
        panel.prompt = "Export"
        panel.nameFieldStringValue = "Pane Settings.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try SettingsStore(url: url, layout: store.layout).save(configuration) }
        catch { alert = "Couldn’t export settings: \(error.localizedDescription)" }
    }

    /// Re-registers so conflicts that came or went (another app quit, a macOS shortcut toggled) show up.
    func retryShortcuts() { updateHotKeys() }

    private func updateHotKeys() {
        guard !isRecordingShortcut else {
            hotKeys.unregister()
            return
        }
        var bindings: [(ShortcutTarget, Shortcut)] = configuration.apps.map { (.app($0.id), $0.shortcut) }
        bindings += WindowAction.allCases.compactMap { action in
            configuration.windowShortcuts[action].map { (.window(action), $0) }
        }
        var errors = hotKeys.register(bindings)
        for app in configuration.apps where app.bundleIdentifier == nil {
            errors[.app(app.id)] = "This app isn’t installed."
        }
        shortcutErrors = errors
    }

    private func perform(_ target: ShortcutTarget) {
        let clock = ContinuousClock()
        let start = clock.now
        defer { Self.log.debug("perform took \(String(describing: clock.now - start), privacy: .public)") }
        switch target {
        case .window(let action):
            do { try perform(action) }
            catch WindowControlError.notTrusted { showSettings?() }
            catch { report(error) }
        case .app(let id):
            guard let app = configuration.apps.first(where: { $0.id == id }), !launching.contains(id) else { return }
            // An app that was missing when settings loaded may have been installed since.
            guard let identifier = app.bundleIdentifier ?? store.catalog.find(app.reference)?.bundleIdentifier else {
                report(WindowControlError.message(store.catalog.missing(app.reference)))
                return
            }
            launching.insert(id)
            Task {
                defer { launching.remove(id) }
                do {
                    try await applications.activate(identifier, name: app.reference)
                    lastError = nil
                } catch { report(error) }
            }
        }
    }

    private func perform(_ action: WindowAction) throws {
        do {
            try windows.perform(action, preferences: configuration.layout)
            lastError = nil
        } catch WindowControlError.notTrusted {
            isTrusted = false
            throw WindowControlError.notTrusted
        }
    }

    private func report(_ error: any Error) {
        lastError = error.localizedDescription
        Self.log.error("\(error.localizedDescription, privacy: .public)")
        NSSound.beep()
    }
}
