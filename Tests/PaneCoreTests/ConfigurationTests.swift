import Foundation
import Testing
@testable import PaneCore

struct ConfigurationTests {
    private func shortcut(_ text: String) -> Shortcut { try! Shortcut(text, layout: .us) }
    private func safari(_ text: String) -> AppBinding {
        AppBinding(reference: "Safari", bundleIdentifier: "com.apple.Safari", shortcut: shortcut(text))
    }

    @Test func conflictsUseKeyCodeAndModifiersRatherThanDisplayLabel() throws {
        var configuration = Configuration()
        try configuration.bind(safari("ctrl+1"))
        let sameKey = Shortcut(keyCode: 18, modifiers: Shortcut.control, keyLabel: "Different layout")
        #expect(configuration.owner(of: sameKey) == "Safari")
        #expect(throws: SettingsError.self) { try configuration.bind(.center, to: sameKey) }
        #expect(configuration.windowShortcuts.isEmpty)
    }

    @Test func bindingAgainMovesTheShortcut() throws {
        var configuration = Configuration()
        try configuration.bind(safari("ctrl+1"))
        try configuration.bind(safari("ctrl+2"))
        #expect(configuration.apps == [safari("ctrl+2")])
        try configuration.bind(.center, to: shortcut("ctrl+c"))
        try configuration.bind(.center, to: shortcut("ctrl+d"))
        #expect(configuration.windowShortcuts == [.center: shortcut("ctrl+d")])
    }

    @Test func aFailedBindingKeepsTheOldShortcut() throws {
        var configuration = Configuration()
        try configuration.bind(safari("ctrl+1"))
        try configuration.bind(.center, to: shortcut("ctrl+c"))
        let before = configuration
        #expect(throws: SettingsError.self) { try configuration.bind(safari("ctrl+c")) }
        #expect(throws: SettingsError.self) { try configuration.bind(.center, to: shortcut("ctrl+1")) }
        #expect(configuration == before)
    }

    @Test func unbindingFreesAppsAndActions() throws {
        var configuration = Configuration()
        try configuration.bind(safari("ctrl+1"))
        try configuration.bind(.center, to: shortcut("ctrl+c"))
        #expect(configuration.unbind(shortcut("ctrl+1")) == "Safari")
        #expect(configuration.unbind(shortcut("ctrl+c")) == "Center")
        #expect(configuration.unbind(shortcut("ctrl+c")) == nil)
        #expect(configuration == Configuration())
    }

    @Test func defaultWindowShortcutsCoverEveryActionWithoutClashing() {
        var configuration = Configuration()
        configuration.assignDefaultWindowShortcuts()
        #expect(Set(configuration.windowShortcuts.keys) == Set(WindowAction.allCases))
        #expect(configuration.windowShortcuts.values.allSatisfy { $0.isValid })
        #expect(Set(configuration.windowShortcuts.values.map(\.id)).count == WindowAction.allCases.count)
    }

    @Test func defaultWindowShortcutsKeepExistingAssignments() throws {
        var configuration = Configuration()
        try configuration.bind(safari("ctrl+opt+left"))
        try configuration.bind(.center, to: shortcut("ctrl+cmd+a"))
        configuration.assignDefaultWindowShortcuts()
        // The app keeps ⌃⌥←, so Left half stays unassigned rather than stealing it.
        #expect(configuration.windowShortcuts[.leftHalf] == nil)
        #expect(configuration.windowShortcuts[.center] == shortcut("ctrl+cmd+a"))
        #expect(configuration.windowShortcuts[.rightHalf] != nil)
    }

    @Test func preferencesNormalizeInvalidValues() {
        let preferences = LayoutPreferences(gap: -.infinity, maximizeInset: 99999, resizeStep: -10).normalized
        #expect(preferences.gap == 12)
        #expect(preferences.maximizeInset == 160)
        #expect(preferences.resizeStep == 10)
    }
}
