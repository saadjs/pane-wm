import Foundation

public struct SettingsError: LocalizedError, Equatable {
    public let problems: [String]
    public var errorDescription: String? { problems.joined(separator: "\n") }

    public init(problems: [String]) { self.problems = problems }
    public init(_ problem: String) { problems = [problem] }

    static func unknown(_ name: String, _ kind: String, in names: [String]) -> Self {
        let hint = closest(to: name, in: names).map { "Did you mean “\($0)”?" }
            ?? "Use one of: \(names.joined(separator: ", "))."
        return Self("“\(name)” is not \(kind). \(hint)")
    }
}

/// Reads and writes settings.json.
public struct SettingsStore: Sendable {
    public let url: URL
    public var layout: KeyLayout
    public let catalog: AppCatalog

    public init(url: URL, layout: KeyLayout, catalog: AppCatalog = .installed) {
        self.url = url
        self.layout = layout
        self.catalog = catalog
    }

    /// The file's contents, or nil when there is no file.
    public func read() throws -> Data? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try Data(contentsOf: url)
    }

    public func load() throws -> Configuration {
        try read().map { try parse($0).configuration } ?? Configuration()
    }

    /// Loads settings, first rewriting a file in the original format. The original is kept beside it.
    public func loadUpgrading() throws -> Configuration {
        guard let data = try read() else { return Configuration() }
        let (configuration, isLegacy) = try parse(data)
        if isLegacy {
            let backup = url.deletingLastPathComponent().appendingPathComponent("settings.v1.json")
            if !FileManager.default.fileExists(atPath: backup.path) { try data.write(to: backup, options: .atomic) }
            try save(configuration)
        }
        return configuration
    }

    @discardableResult
    public func save(_ configuration: Configuration) throws -> Data {
        let data = Data(text(for: configuration).utf8)
        let target = url.resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: target, options: .atomic)
        return data
    }

    // MARK: - Writing

    func text(for configuration: Configuration) -> String {
        func section(_ name: String, _ entries: [(String, String)]) -> String {
            guard !entries.isEmpty else { return "  \(quoted(name)): {}" }
            let lines = entries.map { "    \(quoted($0.0)): \($0.1)" }
            return "  \(quoted(name)): {\n\(lines.joined(separator: ",\n"))\n  }"
        }
        func number(_ value: Double) -> String { value == value.rounded() ? String(Int(value)) : String(value) }
        let layout = configuration.layout.normalized
        return "{\n" + [
            "  \"version\": 2",
            section("apps", configuration.apps.map { ($0.shortcut.text(layout: self.layout), quoted($0.reference)) }
                .sorted { $0.0.localizedStandardCompare($1.0) == .orderedAscending }),
            section("windows", WindowAction.Group.allCases.flatMap(\.actions).compactMap { action in
                configuration.windowShortcuts[action].map { ($0.text(layout: self.layout), quoted(action.rawValue)) }
            }),
            section("layout", LayoutPreferences.numbers.map { ($0.name, number(layout[keyPath: $0.path])) }
                + [("cycleSizes", String(layout.cycleSizes))]),
        ].joined(separator: ",\n") + "\n}\n"
    }

    private func quoted(_ text: String) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return (try? encoder.encode(text)).map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
    }

    // MARK: - Reading

    public func parse(_ data: Data) throws -> (configuration: Configuration, isLegacy: Bool) {
        let json: Any
        do { json = try JSONSerialization.jsonObject(with: data) }
        catch {
            let reason = (error as NSError).userInfo[NSDebugDescriptionErrorKey] as? String
            throw SettingsError("The file is not valid JSON. \(reason ?? error.localizedDescription)")
        }
        guard let root = json as? [String: Any] else { throw SettingsError("The file must contain a JSON object.") }
        let version = root["version"] as? Int
        if version == 1 || (version == nil && (root["windowShortcuts"] != nil || root["apps"] is [Any])) {
            return (try LegacySettings.configuration(from: data, layout: layout, catalog: catalog), true)
        }
        if let version, version > 2 { throw SettingsError("These settings were saved by a newer version of Pane.") }

        var configuration = Configuration()
        var problems = repeatedKeys(in: data).map { "“\($0)” appears twice in the same section." }
        func attempt(_ context: String, _ body: () throws -> Void) {
            do { try body() }
            catch let error as SettingsError { problems += error.problems.map { "\(context): \($0)" } }
            catch { problems.append("\(context): \(error.localizedDescription)") }
        }
        func section(_ name: String) -> [(key: String, value: Any)] {
            guard let value = root[name] else { return [] }
            guard let entries = value as? [String: Any] else {
                problems.append("\(name): This must be an object in braces.")
                return []
            }
            return entries.sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
        }

        if root["version"] != nil, version != 2 { problems.append("version: This must be 2.") }
        let sections = ["version", "apps", "windows", "layout"]
        for name in root.keys.sorted() where !sections.contains(name) {
            problems += SettingsError.unknown(name, "a section", in: sections).problems
        }
        for (key, value) in section("apps") {
            attempt("apps") {
                let shortcut = try Shortcut(key, layout: layout)
                guard let reference = value as? String, !reference.isEmpty else {
                    throw SettingsError("“\(key)” must be followed by an app’s name in quotes.")
                }
                let app = AppBinding(
                    reference: reference, bundleIdentifier: catalog.find(reference)?.bundleIdentifier, shortcut: shortcut
                )
                if configuration.apps.contains(where: { $0.isSameApp(as: app) }) {
                    throw SettingsError("\(reference) has more than one shortcut.")
                }
                try configuration.bind(app)
            }
        }
        for (key, value) in section("windows") {
            attempt("windows") {
                let shortcut = try Shortcut(key, layout: layout)
                let name = value as? String ?? "\(value)"
                guard let action = WindowAction(rawValue: name) else {
                    throw SettingsError.unknown(name, "a window action", in: WindowAction.allCases.map(\.rawValue))
                }
                if configuration.windowShortcuts[action] != nil {
                    throw SettingsError("\(name) has more than one shortcut.")
                }
                try configuration.bind(action, to: shortcut)
            }
        }
        for (key, value) in section("layout") {
            attempt("layout") { try configuration.layout.set(key, to: value) }
        }
        guard problems.isEmpty else { throw SettingsError(problems: problems) }
        return (configuration, false)
    }

    /// JSONSerialization silently keeps one of two equal keys. Expects valid JSON.
    private func repeatedKeys(in data: Data) -> [String] {
        let bytes = [UInt8](data)
        var repeated: [String] = []
        var objects: [Set<String>] = []
        var string = ""
        var index = 0
        while index < bytes.count {
            switch bytes[index] {
            case UInt8(ascii: "\""):
                let start = index + 1
                index = start
                while index < bytes.count, bytes[index] != UInt8(ascii: "\"") { index += bytes[index] == UInt8(ascii: "\\") ? 2 : 1 }
                string = String(decoding: bytes[start..<min(index, bytes.count)], as: UTF8.self)
            case UInt8(ascii: ":"):
                if !objects.isEmpty, !objects[objects.count - 1].insert(string).inserted { repeated.append(string) }
            case UInt8(ascii: "{"): objects.append([])
            case UInt8(ascii: "}"): _ = objects.popLast()
            default: break
            }
            index += 1
        }
        return repeated
    }
}

/// The original format, which stored key codes and bundle identifiers.
private struct LegacySettings: Decodable {
    struct Key: Decodable {
        var keyCode: UInt32
        var modifiers: UInt32
    }
    struct App: Decodable {
        var bundleIdentifier: String
        var shortcut: Key?
    }
    struct Layout: Decodable {
        var gap: Double?
        var maximizeInset: Double?
        var resizeStep: Double?
        var cycleSizes: Bool?
    }
    var apps: [App]?
    var windowShortcuts: [String: Key]?
    var layout: Layout?

    static func configuration(from data: Data, layout: KeyLayout, catalog: AppCatalog) throws -> Configuration {
        let saved: Self
        do { saved = try JSONDecoder().decode(Self.self, from: data) }
        catch { throw SettingsError("These settings from an earlier version of Pane are damaged.") }
        func shortcut(_ key: Key) -> Shortcut {
            Shortcut(keyCode: key.keyCode, modifiers: key.modifiers, keyLabel: layout.label(for: key.keyCode))
        }
        var result = Configuration()
        // Pane never registered a shortcut that was invalid or already taken, so those are left out.
        for app in saved.apps ?? [] {
            guard let key = app.shortcut else { continue }
            try? result.bind(AppBinding(
                reference: catalog.reference(for: app.bundleIdentifier),
                bundleIdentifier: app.bundleIdentifier, shortcut: shortcut(key)
            ))
        }
        for action in WindowAction.allCases {
            if let key = saved.windowShortcuts?[action.rawValue] { try? result.bind(action, to: shortcut(key)) }
        }
        let defaults = LayoutPreferences()
        result.layout = LayoutPreferences(
            gap: saved.layout?.gap ?? defaults.gap,
            maximizeInset: saved.layout?.maximizeInset ?? defaults.maximizeInset,
            resizeStep: saved.layout?.resizeStep ?? defaults.resizeStep,
            cycleSizes: saved.layout?.cycleSizes ?? defaults.cycleSizes
        ).normalized
        return result
    }
}
