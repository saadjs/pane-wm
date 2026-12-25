import AppKit

/// Finds installed apps by the names people use for them.
public struct AppCatalog: Sendable {
    public struct App: Equatable, Sendable {
        public let name: String
        public let bundleIdentifier: String

        public init(name: String, bundleIdentifier: String) {
            self.name = name
            self.bundleIdentifier = bundleIdentifier
        }
    }

    /// The app with a given name or bundle identifier.
    public let find: @Sendable (String) -> App?
    public let all: @Sendable () -> [App]

    public init(find: @escaping @Sendable (String) -> App?, all: @escaping @Sendable () -> [App]) {
        self.find = find
        self.all = all
    }

    /// The app's name, or its bundle identifier if the name is missing or leads to another app.
    public func reference(for bundleIdentifier: String) -> String {
        guard let app = find(bundleIdentifier), find(app.name)?.bundleIdentifier == bundleIdentifier else {
            return bundleIdentifier
        }
        return app.name
    }

    public func missing(_ reference: String) -> String {
        let suggestion = closest(to: reference, in: all().map(\.name)).map { " Did you mean “\($0)”?" } ?? ""
        return "No app named “\(reference)” is installed.\(suggestion)"
    }

    public static let installed = AppCatalog(find: { reference in
        if reference.contains("."), let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: reference) {
            return app(at: url)
        }
        guard !reference.isEmpty, !reference.contains("/") else { return nil }
        // Nearly every name is its bundle's file name, which needs no scan.
        for folder in folders {
            if let app = app(at: folder.appendingPathComponent("\(reference).app")) { return app }
        }
        // A bundle identifier that wasn't found above belongs to an app that isn't installed.
        if reference.split(separator: ".").count > 2, !reference.contains(" ") { return nil }
        return scan { $0.caseInsensitiveCompare(reference) == .orderedSame }.first
    }, all: {
        var seen: Set<String> = []
        return scan { _ in true }.filter { seen.insert($0.bundleIdentifier).inserted }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    })

    private static let folders = [
        "/Applications", NSHomeDirectory() + "/Applications", "/System/Applications",
        "/System/Applications/Utilities", "/Applications/Utilities", "/System/Cryptexes/App/System/Applications",
        "/System/Library/CoreServices", "/System/Library/CoreServices/Applications",
    ].map { URL(filePath: $0, directoryHint: .isDirectory) }

    private static func app(at url: URL) -> App? {
        guard let bundle = Bundle(url: url), let identifier = bundle.bundleIdentifier else { return nil }
        // The name on disk, whichever case the caller used.
        let file = (try? url.resourceValues(forKeys: [.nameKey]))?.name ?? url.lastPathComponent
        return App(name: (file as NSString).deletingPathExtension, bundleIdentifier: identifier)
    }

    /// Looks in the application folders and the folders directly inside them, such as /Applications/Setapp.
    private static func scan(where matches: (String) -> Bool) -> [App] {
        func contents(_ folder: URL) -> [URL] {
            (try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles
            )) ?? []
        }
        func isApp(_ url: URL) -> Bool { url.pathExtension == "app" }
        return folders.flatMap { folder -> [App] in
            let entries = contents(folder)
            let isSystem = folder.path.hasPrefix("/System")
            let nested = isSystem ? [] : entries.filter { !isApp($0) && $0.hasDirectoryPath }.flatMap(contents)
            return (entries + nested).filter(isApp).compactMap { url in
                guard let app = app(at: url) else { return nil }
                if matches(app.name) { return app }
                let info = Bundle(url: url)?.infoDictionary
                let names = ["CFBundleDisplayName", "CFBundleName"].compactMap { info?[$0] as? String }
                return names.contains(where: matches) ? app : nil
            }
        }
    }
}

/// The candidate that is most likely what a mistyped `text` meant.
func closest(to text: String, in candidates: [String]) -> String? {
    let source = Array(text.lowercased())
    func distance(_ candidate: String) -> Int {
        let target = Array(candidate.lowercased())
        var row = Array(0...target.count)
        for (i, character) in source.enumerated() {
            var diagonal = row[0]
            row[0] = i + 1
            for (j, other) in target.enumerated() {
                let substitution = diagonal + (character == other ? 0 : 1)
                diagonal = row[j + 1]
                row[j + 1] = min(substitution, row[j] + 1, diagonal + 1)
            }
        }
        return row[target.count]
    }
    let best = candidates.map { ($0, distance($0)) }.min { $0.1 < $1.1 }
    return best.flatMap { $0.1 <= max(1, source.count / 3) ? $0.0 : nil }
}
