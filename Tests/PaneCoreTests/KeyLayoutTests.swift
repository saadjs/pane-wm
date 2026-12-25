import Testing
@testable import PaneCore

struct KeyLayoutTests {
    private let dvorak = KeyLayout(characters: [4: "d", 38: "h", 18: "1"])
    private let azerty = KeyLayout(characters: [18: "&", 0: "q", 12: "a", 24: "-", 30: "$"])

    @Test func readsModifiersInAnyOrderAndSpelling() throws {
        let expected = Shortcut(keyCode: 4, modifiers: Shortcut.control | Shortcut.command, keyLabel: "H")
        for text in ["ctrl+cmd+h", "Command + Control + H"] {
            #expect(try Shortcut(text, layout: .us) == expected)
        }
        #expect(expected.text(layout: .us) == "ctrl+cmd+h")
    }

    @Test func rejectsWhatCannotBeAShortcut() {
        for text in ["h", "shift+h", "", "ctrl", "ctrl+", "hyper+h", "ctrl+nope", "ctrl+key400"] {
            #expect(throws: SettingsError.self) { try Shortcut(text, layout: .us) }
        }
    }

    @Test func lettersFollowTheLayout() throws {
        #expect(try Shortcut("ctrl+h", layout: dvorak).keyCode == 38)
        #expect(try Shortcut("ctrl+a", layout: azerty).keyCode == 12)
    }

    @Test func digitsTypedWithShiftKeepTheirPosition() throws {
        #expect(try Shortcut("ctrl+1", layout: azerty).keyCode == 18)
    }

    @Test func everyKeySurvivesARoundTrip() throws {
        for layout in [KeyLayout.us, dvorak, azerty] {
            for code in UInt32(0)...127 {
                let shortcut = Shortcut(keyCode: code, modifiers: Shortcut.control, keyLabel: layout.label(for: code))
                #expect(try Shortcut(shortcut.text(layout: layout), layout: layout) == shortcut)
            }
        }
    }

    @MainActor @Test func theCurrentLayoutKnowsLettersAndDigits() throws {
        for name in ["a", "z", "1", "return"] { #expect(KeyLayout.current.code(named: name) != nil) }
    }
}
