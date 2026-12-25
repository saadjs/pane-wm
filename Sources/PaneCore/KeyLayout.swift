import Carbon

/// Translates between physical key codes and the names used in settings, such as `h`, `return` or `f5`.
public struct KeyLayout: Equatable, Sendable {
    private let characters: [UInt32: String]
    private let codes: [String: UInt32]

    /// `characters` maps key codes to what each key types without modifiers.
    public init(characters: [UInt32: String]) {
        self.characters = characters
        var codes: [String: UInt32] = [:]
        for (code, character) in characters.sorted(by: { $0.key < $1.key }) where codes[character] == nil {
            codes[character] = code
        }
        self.codes = codes
    }

    public static let us = KeyLayout(characters: usCharacters)

    /// The active keyboard layout, or the last one that types Latin letters when the active one doesn't.
    @MainActor
    public static var current: KeyLayout {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return .us }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(data) else { return .us }
        let keyboard = UInt32(LMGetKbdType())
        let characters = bytes.withMemoryRebound(to: UCKeyboardLayout.self, capacity: 1) { layout in
            var result: [UInt32: String] = [:]
            for code in UInt32(0)...50 where specialNames[code] == nil {
                var deadKeys: UInt32 = 0
                var length = 0
                var buffer = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(
                    layout, UInt16(code), UInt16(kUCKeyActionDown), 0, keyboard,
                    OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, buffer.count, &length, &buffer
                )
                let text = String(utf16CodeUnits: buffer, count: length).lowercased()
                guard status == noErr, !text.isEmpty,
                      text.unicodeScalars.allSatisfy({ !$0.properties.isWhitespace && $0.value >= 32 }) else { continue }
                result[code] = text
            }
            return result
        }
        return characters.isEmpty ? .us : KeyLayout(characters: characters)
    }

    func code(named name: String) -> UInt32? {
        let name = name.lowercased()
        if let code = Self.specialCodes[name] { return code }
        let character = Self.aliases[name] ?? name
        // A character the layout only types with Shift (digits on AZERTY) means its US position.
        if let code = codes[character] ?? Self.us.codes[character] { return code }
        guard name.hasPrefix("key"), let code = UInt32(name.dropFirst(3)), code <= 127 else { return nil }
        return code
    }

    /// A name that `code(named:)` turns back into the same key.
    func name(for code: UInt32) -> String {
        let name = Self.specialNames[code] ?? characters[code].map { $0 == "+" ? "plus" : $0 }
        return name.flatMap { self.code(named: $0) == code ? $0 : nil } ?? "key\(code)"
    }

    public func label(for code: UInt32) -> String {
        Self.specialKeys.first { $0.code == code }?.label ?? characters[code]?.uppercased() ?? "Key \(code)"
    }

    private static let usCharacters: [UInt32: String] = [
        0: "a", 1: "s", 2: "d", 3: "f", 4: "h", 5: "g", 6: "z", 7: "x", 8: "c", 9: "v", 11: "b", 12: "q",
        13: "w", 14: "e", 15: "r", 16: "y", 17: "t", 18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5",
        24: "=", 25: "9", 26: "7", 27: "-", 28: "8", 29: "0", 30: "]", 31: "o", 32: "u", 33: "[", 34: "i",
        35: "p", 37: "l", 38: "j", 39: "'", 40: "k", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "n", 46: "m",
        47: ".", 50: "`",
    ]

    private static let aliases = [
        "minus": "-", "equal": "=", "equals": "=", "plus": "+", "comma": ",", "period": ".", "slash": "/",
        "backslash": "\\", "semicolon": ";", "quote": "'", "backtick": "`", "leftbracket": "[", "rightbracket": "]",
    ]

    private static let specialKeys: [(code: UInt32, name: String, label: String)] = [
        (36, "return", "↩"), (48, "tab", "⇥"), (49, "space", "Space"), (51, "delete", "⌫"), (53, "escape", "⎋"),
        (117, "forwarddelete", "⌦"), (123, "left", "←"), (124, "right", "→"), (125, "down", "↓"), (126, "up", "↑"),
        (115, "home", "Home"), (119, "end", "End"), (116, "pageup", "PgUp"), (121, "pagedown", "PgDn"),
        (122, "f1", "F1"), (120, "f2", "F2"), (99, "f3", "F3"), (118, "f4", "F4"), (96, "f5", "F5"),
        (97, "f6", "F6"), (98, "f7", "F7"), (100, "f8", "F8"), (101, "f9", "F9"), (109, "f10", "F10"),
        (103, "f11", "F11"), (111, "f12", "F12"), (105, "f13", "F13"), (107, "f14", "F14"), (113, "f15", "F15"),
        (106, "f16", "F16"), (64, "f17", "F17"), (79, "f18", "F18"), (80, "f19", "F19"), (90, "f20", "F20"),
        (76, "keypadenter", "⌅"), (65, "keypaddecimal", "."), (67, "keypadmultiply", "*"), (69, "keypadplus", "+"),
        (75, "keypaddivide", "/"), (78, "keypadminus", "-"), (81, "keypadequal", "="),
        (82, "keypad0", "0"), (83, "keypad1", "1"), (84, "keypad2", "2"), (85, "keypad3", "3"), (86, "keypad4", "4"),
        (87, "keypad5", "5"), (88, "keypad6", "6"), (89, "keypad7", "7"), (91, "keypad8", "8"), (92, "keypad9", "9"),
    ]
    private static let specialNames = Dictionary(uniqueKeysWithValues: specialKeys.map { ($0.code, $0.name) })
    private static let specialCodes = Dictionary(uniqueKeysWithValues: specialKeys.map { ($0.name, $0.code) })
        .merging(["enter": 36, "backspace": 51, "esc": 53]) { name, _ in name }
}

extension Shortcut {
    private static let modifierNames: [String: UInt32] = [
        "ctrl": control, "control": control, "opt": option, "option": option, "alt": option,
        "shift": shift, "cmd": command, "command": command,
    ]

    /// Reads a shortcut such as `ctrl+cmd+h`.
    public init(_ text: String, layout: KeyLayout) throws {
        let parts = text.split(separator: "+", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespaces).lowercased()
        }
        var modifiers: UInt32 = 0
        for part in parts.dropLast() {
            guard let modifier = Self.modifierNames[part] else {
                throw SettingsError("“\(text)” is not a shortcut. Write it like ctrl+cmd+h, using ctrl, opt, shift and cmd.")
            }
            modifiers |= modifier
        }
        guard let name = parts.last, let code = layout.code(named: name) else {
            throw SettingsError("“\(text)” doesn’t end in a key Pane knows, such as h, 1, left, return or f5.")
        }
        self.init(keyCode: code, modifiers: modifiers, keyLabel: layout.label(for: code))
        guard isValid else { throw SettingsError("“\(text)” needs ctrl, opt or cmd.") }
    }

    public func text(layout: KeyLayout) -> String {
        let names = [(Self.control, "ctrl"), (Self.option, "opt"), (Self.shift, "shift"), (Self.command, "cmd")]
        return (names.filter { modifiers & $0.0 != 0 }.map(\.1) + [layout.name(for: keyCode)]).joined(separator: "+")
    }
}
