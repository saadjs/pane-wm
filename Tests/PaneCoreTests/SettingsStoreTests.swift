import Foundation
import Testing
@testable import PaneCore

struct SettingsStoreTests {
    private static let catalog: AppCatalog = {
        let apps = [
            AppCatalog.App(name: "Safari", bundleIdentifier: "com.apple.Safari"),
            AppCatalog.App(name: "Notes", bundleIdentifier: "com.apple.Notes"),
        ]
        return AppCatalog(find: { reference in
            apps.first { $0.name.lowercased() == reference.lowercased() || $0.bundleIdentifier == reference }
        }, all: { apps })
    }()

    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var store: SettingsStore { store(at: directory.appendingPathComponent("settings.json")) }
    private func store(at url: URL) -> SettingsStore { SettingsStore(url: url, layout: .us, catalog: Self.catalog) }

    private func parse(_ json: String) throws -> Configuration { try store.parse(Data(json.utf8)).configuration }
    private func problems(_ json: String) -> [String] {
        do { _ = try parse(json); return [] }
        catch { return (error as? SettingsError)?.problems ?? ["\(error)"] }
    }
    private func write(_ json: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(json.utf8).write(to: store.url)
    }

    @Test func writesAReadableFile() throws {
        var configuration = Configuration()
        for (key, name) in [("ctrl+2", "Notes"), ("ctrl+1", "Safari")] {
            try configuration.bind(AppBinding(
                reference: name, bundleIdentifier: "com.apple.\(name)", shortcut: Shortcut(key, layout: .us)
            ))
        }
        try configuration.bind(.leftHalf, to: Shortcut("ctrl+cmd+h", layout: .us))
        #expect(store.text(for: configuration) == """
        {
          "version": 2,
          "apps": {
            "ctrl+1": "Safari",
            "ctrl+2": "Notes"
          },
          "windows": {
            "ctrl+cmd+h": "leftHalf"
          },
          "layout": {
            "gap": 12,
            "maximizeInset": 32,
            "resizeStep": 40,
            "cycleSizes": true
          }
        }

        """)
    }

    @Test func savedSettingsLoadUnchanged() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        var configuration = Configuration()
        configuration.assignDefaultWindowShortcuts()
        try configuration.bind(AppBinding(
            reference: "Not \"here\"", bundleIdentifier: nil, shortcut: Shortcut("ctrl+\\", layout: .us)
        ))
        configuration.layout = .init(gap: 8.5, maximizeInset: 24, resizeStep: 60, cycleSizes: false)
        try store.save(configuration)
        #expect(try store.load() == configuration)
    }

    @Test func keysMayBeOmitted() throws {
        #expect(try parse("{}") == Configuration())
        #expect(try parse(#"{"layout":{"gap":4}}"#).layout == LayoutPreferences(gap: 4))
        #expect(try store.load() == Configuration())
    }

    @Test func appsMatchByNameOrBundleIdentifier() throws {
        let apps = try parse(#"{"apps":{"ctrl+1":"safari","ctrl+2":"com.apple.Notes"}}"#).apps
        #expect(apps.map(\.bundleIdentifier) == ["com.apple.Safari", "com.apple.Notes"])
    }

    @Test func aMissingAppIsKeptWithoutRejectingTheFile() throws {
        let apps = try parse(#"{"apps":{"ctrl+1":"Safary"}}"#).apps
        #expect(apps.map(\.reference) == ["Safary"])
        #expect(apps[0].bundleIdentifier == nil)
        #expect(Self.catalog.missing("Safary") == "No app named “Safary” is installed. Did you mean “Safari”?")
    }

    @Test func mistakesAreAllReported() {
        let found = problems(#"{"windwos":{},"windows":{"ctrl+h":"leftHlaf","h":"center"},"layout":{"gapp":1,"gap":500,"cycleSizes":1,"resizeStep":true}}"#)
        #expect(found.count == 7)
        #expect(found[0] == "“windwos” is not a section. Did you mean “windows”?")
        #expect(found.contains("windows: “leftHlaf” is not a window action. Did you mean “leftHalf”?"))
        #expect(found.contains("layout: “gapp” is not a layout setting. Did you mean “gap”?"))
        #expect(found.contains("layout: gap must be a number from 0 to 80."))
    }

    @Test func duplicatesAreRejected() {
        #expect(problems(#"{"apps":{"ctrl+1":"Safari","ctrl+1":"Notes"}}"#) == ["“ctrl+1” appears twice in the same section."])
        #expect(problems(#"{"apps":{"ctrl+1":"Safari","control+1":"Notes"}}"#).count == 1)
        #expect(problems(#"{"apps":{"ctrl+1":"Safari"},"windows":{"ctrl+1":"center"}}"#).count == 1)
        #expect(problems(#"{"apps":{"ctrl+1":"Safari","ctrl+2":"com.apple.Safari"}}"#).count == 1)
        #expect(problems(#"{"windows":{"ctrl+1":"center","ctrl+2":"center"}}"#).count == 1)
        #expect(problems(#"{"apps":{"ctrl+\\":"Not: \"a\" {key}","ctrl+2":"Notes"},"windows":{}}"#).isEmpty)
    }

    @Test func wrongShapesAreRejected() {
        for json in ["", "nope", "[]", #"{"apps":3}"#, #"{"apps":{"ctrl+1":3}}"#, #"{"version":"2"}"#, #"{"version":3}"#] {
            #expect(!problems(json).isEmpty, "\(json)")
        }
    }

    @Test func aFileThatCannotBeReadIsLeftUntouched() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        try write("invalid json")
        #expect(throws: SettingsError.self) { try store.loadUpgrading() }
        #expect(try store.read() == Data("invalid json".utf8))
    }

    private let original = """
    {"version":1,
     "apps":[
      {"id":"6F1E0B1C-0000-4000-8000-000000000001","name":"Safari","bundleIdentifier":"com.apple.Safari","shortcut":{"keyCode":18,"keyLabel":"1","modifiers":4096}},
      {"id":"6F1E0B1C-0000-4000-8000-000000000002","name":"Gone","bundleIdentifier":"org.gone","shortcut":{"keyCode":19,"keyLabel":"2","modifiers":4096}},
      {"id":"6F1E0B1C-0000-4000-8000-000000000003","name":"Notes","bundleIdentifier":"com.apple.Notes"}],
     "windowShortcuts":{"leftHalf":{"keyCode":4,"keyLabel":"H","modifiers":4352}},
     "layout":{"gap":0,"maximizeInset":500}}
    """

    @Test func theOriginalFormatIsUpgradedAndBackedUp() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        try write(original)
        let upgraded = try store.loadUpgrading()
        #expect(upgraded.apps.map(\.reference) == ["Safari", "org.gone"])
        #expect(upgraded.windowShortcuts == [.leftHalf: try Shortcut("ctrl+cmd+h", layout: .us)])
        #expect(upgraded.layout == LayoutPreferences(gap: 0, maximizeInset: 160))
        #expect(try Data(contentsOf: directory.appendingPathComponent("settings.v1.json")) == Data(original.utf8))
        let reloaded = try store.parse(#require(try store.read()))
        #expect(!reloaded.isLegacy)
        #expect(reloaded.configuration.windowShortcuts == upgraded.windowShortcuts)
    }

    @Test func loadingAloneDoesNotUpgradeTheFile() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        try write(original)
        #expect(try store.load().apps.count == 2)
        #expect(try store.read() == Data(original.utf8))
    }

    @Test func savingWritesThroughASymlink() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let target = directory.appendingPathComponent("dotfiles/settings.json")
        let link = directory.appendingPathComponent("config/settings.json")
        for url in [target, link] {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        try Data("{}".utf8).write(to: target)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        var configuration = Configuration()
        configuration.layout.gap = 4
        try store(at: link).save(configuration)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == target.path)
        #expect(try store(at: target).load() == configuration)
    }
}
