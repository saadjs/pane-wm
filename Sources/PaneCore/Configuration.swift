import Foundation

public enum WindowAction: String, CaseIterable, Identifiable, Sendable {
    case maximize, leftHalf, rightHalf, topHalf, bottomHalf
    case center, almostMaximize, smaller, bigger
    case nextDisplay, previousDisplay
    case topLeft, topRight, bottomLeft, bottomRight
    case leftThird, centerThird, rightThird, leftTwoThirds, rightTwoThirds

    public var id: Self { self }

    public enum Group: String, CaseIterable, Identifiable, Sendable {
        case halves = "Halves", quarters = "Quarters", thirds = "Thirds", size = "Size", displays = "Displays"

        public var id: Self { self }
        public var actions: [WindowAction] { WindowAction.allCases.filter { $0.group == self } }
    }

    public var group: Group {
        switch self {
        case .leftHalf, .rightHalf, .topHalf, .bottomHalf: .halves
        case .topLeft, .topRight, .bottomLeft, .bottomRight: .quarters
        case .leftThird, .centerThird, .rightThird, .leftTwoThirds, .rightTwoThirds: .thirds
        case .maximize, .almostMaximize, .center, .smaller, .bigger: .size
        case .nextDisplay, .previousDisplay: .displays
        }
    }

    /// The direction to move through the displays, for actions that send a window to another one.
    public var displayStep: Int? {
        switch self {
        case .nextDisplay: 1
        case .previousDisplay: -1
        default: nil
        }
    }

    public var title: String {
        switch self {
        case .maximize: "Maximize"
        case .leftHalf: "Left half"
        case .rightHalf: "Right half"
        case .topHalf: "Top half"
        case .bottomHalf: "Bottom half"
        case .center: "Center"
        case .almostMaximize: "Almost maximize"
        case .smaller: "Make smaller"
        case .bigger: "Make bigger"
        case .nextDisplay: "Next display"
        case .previousDisplay: "Previous display"
        case .topLeft: "Top left"
        case .topRight: "Top right"
        case .bottomLeft: "Bottom left"
        case .bottomRight: "Bottom right"
        case .leftThird: "Left third"
        case .centerThird: "Center third"
        case .rightThird: "Right third"
        case .leftTwoThirds: "Left two thirds"
        case .rightTwoThirds: "Right two thirds"
        }
    }

    public var symbol: String {
        switch self {
        case .maximize: "arrow.up.left.and.arrow.down.right"
        case .leftHalf: "rectangle.lefthalf.filled"
        case .rightHalf: "rectangle.righthalf.filled"
        case .topHalf: "rectangle.tophalf.filled"
        case .bottomHalf: "rectangle.bottomhalf.filled"
        case .center: "scope"
        case .almostMaximize: "rectangle.inset.filled"
        case .smaller: "arrow.down.right.and.arrow.up.left"
        case .bigger: "arrow.up.left.and.arrow.down.right"
        case .nextDisplay: "arrow.right.square"
        case .previousDisplay: "arrow.left.square"
        case .topLeft: "rectangle.inset.topleft.filled"
        case .topRight: "rectangle.inset.topright.filled"
        case .bottomLeft: "rectangle.inset.bottomleft.filled"
        case .bottomRight: "rectangle.inset.bottomright.filled"
        case .leftThird: "rectangle.leftthird.inset.filled"
        case .centerThird: "rectangle.center.inset.filled"
        case .rightThird: "rectangle.rightthird.inset.filled"
        case .leftTwoThirds: "rectangle.lefthalf.inset.filled"
        case .rightTwoThirds: "rectangle.righthalf.inset.filled"
        }
    }
}

public struct Shortcut: Equatable, Hashable, Sendable {
    public var keyCode: UInt32
    public var modifiers: UInt32
    public var keyLabel: String

    // HIToolbox modifier bits. Keeping these values here avoids a UI dependency.
    public static let command: UInt32 = 1 << 8
    public static let shift: UInt32 = 1 << 9
    public static let option: UInt32 = 1 << 11
    public static let control: UInt32 = 1 << 12
    public static let supportedModifiers = command | shift | option | control

    public init(keyCode: UInt32, modifiers: UInt32, keyLabel: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyLabel = keyLabel
    }

    public var isValid: Bool {
        keyCode <= 127 && modifiers & (Self.command | Self.option | Self.control) != 0
            && modifiers & ~Self.supportedModifiers == 0
    }

    /// Identifies the key combination, whatever its label.
    public var id: UInt32 { modifiers << 8 | keyCode }

    public func matches(_ other: Self) -> Bool { id == other.id }

    /// Rectangle-style defaults: Control + Option with arrows, Return, C, minus and equals, U I J K
    /// for quarters and D F G E T for thirds, plus Command with the horizontal arrows to change display.
    public static let windowDefaults: [(WindowAction, Shortcut)] = {
        let base = control | option
        return [
            (.leftHalf, Shortcut(keyCode: 123, modifiers: base, keyLabel: "←")),
            (.rightHalf, Shortcut(keyCode: 124, modifiers: base, keyLabel: "→")),
            (.topHalf, Shortcut(keyCode: 126, modifiers: base, keyLabel: "↑")),
            (.bottomHalf, Shortcut(keyCode: 125, modifiers: base, keyLabel: "↓")),
            (.maximize, Shortcut(keyCode: 36, modifiers: base, keyLabel: "↩")),
            (.almostMaximize, Shortcut(keyCode: 36, modifiers: base | shift, keyLabel: "↩")),
            (.center, Shortcut(keyCode: 8, modifiers: base, keyLabel: "C")),
            (.smaller, Shortcut(keyCode: 27, modifiers: base, keyLabel: "-")),
            (.bigger, Shortcut(keyCode: 24, modifiers: base, keyLabel: "=")),
            (.nextDisplay, Shortcut(keyCode: 124, modifiers: base | command, keyLabel: "→")),
            (.previousDisplay, Shortcut(keyCode: 123, modifiers: base | command, keyLabel: "←")),
            (.topLeft, Shortcut(keyCode: 32, modifiers: base, keyLabel: "U")),
            (.topRight, Shortcut(keyCode: 34, modifiers: base, keyLabel: "I")),
            (.bottomLeft, Shortcut(keyCode: 38, modifiers: base, keyLabel: "J")),
            (.bottomRight, Shortcut(keyCode: 40, modifiers: base, keyLabel: "K")),
            (.leftThird, Shortcut(keyCode: 2, modifiers: base, keyLabel: "D")),
            (.centerThird, Shortcut(keyCode: 3, modifiers: base, keyLabel: "F")),
            (.rightThird, Shortcut(keyCode: 5, modifiers: base, keyLabel: "G")),
            (.leftTwoThirds, Shortcut(keyCode: 14, modifiers: base, keyLabel: "E")),
            (.rightTwoThirds, Shortcut(keyCode: 17, modifiers: base, keyLabel: "T")),
        ]
    }()

    public var label: String {
        var result = ""
        if modifiers & Self.control != 0 { result += "⌃" }
        if modifiers & Self.option != 0 { result += "⌥" }
        if modifiers & Self.shift != 0 { result += "⇧" }
        if modifiers & Self.command != 0 { result += "⌘" }
        return result + keyLabel
    }
}

public struct AppBinding: Identifiable, Equatable, Sendable {
    /// The app as written in settings: its name or its bundle identifier.
    public var reference: String
    /// Nil while no installed app matches the reference.
    public var bundleIdentifier: String?
    public var shortcut: Shortcut

    public var id: UInt32 { shortcut.id }

    public init(reference: String, bundleIdentifier: String?, shortcut: Shortcut) {
        self.reference = reference
        self.bundleIdentifier = bundleIdentifier
        self.shortcut = shortcut
    }

    func isSameApp(as other: Self) -> Bool {
        if let bundleIdentifier, let theirs = other.bundleIdentifier { return bundleIdentifier == theirs }
        return reference.caseInsensitiveCompare(other.reference) == .orderedSame
    }
}

public struct LayoutPreferences: Equatable, Sendable {
    public static let gapRange = 0.0...80, maximizeInsetRange = 0.0...160, resizeStepRange = 10.0...200

    public var gap: Double
    public var maximizeInset: Double
    public var resizeStep: Double
    /// Pressing a half's shortcut again steps through two thirds and one third.
    public var cycleSizes: Bool

    public init(gap: Double = 12, maximizeInset: Double = 32, resizeStep: Double = 40, cycleSizes: Bool = true) {
        self.gap = gap
        self.maximizeInset = maximizeInset
        self.resizeStep = resizeStep
        self.cycleSizes = cycleSizes
    }

    public var normalized: Self {
        func clamp(_ value: Double, _ range: ClosedRange<Double>, _ fallback: Double) -> Double {
            value.isFinite ? min(max(value, range.lowerBound), range.upperBound) : fallback
        }
        return Self(
            gap: clamp(gap, Self.gapRange, 12),
            maximizeInset: clamp(maximizeInset, Self.maximizeInsetRange, 32),
            resizeStep: clamp(resizeStep, Self.resizeStepRange, 40),
            cycleSizes: cycleSizes
        )
    }

    static let numbers: [(name: String, path: WritableKeyPath<Self, Double> & Sendable, range: ClosedRange<Double>)] = [
        ("gap", \.gap, gapRange),
        ("maximizeInset", \.maximizeInset, maximizeInsetRange),
        ("resizeStep", \.resizeStep, resizeStepRange),
    ]
    public static let names = numbers.map(\.name) + ["cycleSizes"]

    /// Changes a preference by its name in the settings file. `value` is a JSON number or boolean.
    public mutating func set(_ name: String, to value: Any) throws {
        let isBoolean = CFGetTypeID(value as CFTypeRef) == CFBooleanGetTypeID()
        if let (_, path, range) = Self.numbers.first(where: { $0.name == name }) {
            guard !isBoolean, let number = value as? Double, range.contains(number) else {
                throw SettingsError("\(name) must be a number from \(Int(range.lowerBound)) to \(Int(range.upperBound)).")
            }
            self[keyPath: path] = number
        } else if name == "cycleSizes" {
            guard isBoolean, let flag = value as? Bool else { throw SettingsError("cycleSizes must be true or false.") }
            cycleSizes = flag
        } else {
            throw SettingsError.unknown(name, "a layout setting", in: Self.names)
        }
    }
}

public struct Configuration: Equatable, Sendable {
    public var apps: [AppBinding] = []
    public var windowShortcuts: [WindowAction: Shortcut] = [:]
    public var layout = LayoutPreferences()

    public init() {}

    /// Fills unassigned window actions with their defaults, skipping shortcuts already used elsewhere.
    public mutating func assignDefaultWindowShortcuts() {
        for (action, shortcut) in Shortcut.windowDefaults
        where windowShortcuts[action] == nil && owner(of: shortcut) == nil {
            windowShortcuts[action] = shortcut
        }
    }

    /// Gives an app its shortcut, replacing any other shortcut the app had.
    public mutating func bind(_ app: AppBinding) throws {
        var updated = self
        updated.apps.removeAll { $0.isSameApp(as: app) }
        try updated.requireFree(app.shortcut)
        // Keep the app's place in the list.
        updated.apps.insert(app, at: min(apps.firstIndex { $0.isSameApp(as: app) } ?? apps.count, updated.apps.count))
        self = updated
    }

    public mutating func bind(_ action: WindowAction, to shortcut: Shortcut) throws {
        var updated = self
        updated.windowShortcuts[action] = nil
        try updated.requireFree(shortcut)
        windowShortcuts[action] = shortcut
    }

    /// Frees a shortcut and returns what it was assigned to.
    @discardableResult
    public mutating func unbind(_ shortcut: Shortcut) -> String? {
        let owner = owner(of: shortcut)
        apps.removeAll { $0.shortcut.matches(shortcut) }
        windowShortcuts = windowShortcuts.filter { !$0.value.matches(shortcut) }
        return owner
    }

    public func owner(of shortcut: Shortcut) -> String? {
        apps.first { $0.shortcut.matches(shortcut) }?.reference
            ?? WindowAction.allCases.first { windowShortcuts[$0]?.matches(shortcut) == true }?.title
    }

    private func requireFree(_ shortcut: Shortcut) throws {
        guard shortcut.isValid else { throw SettingsError("Include Control, Option, or Command in your shortcut.") }
        if let owner = owner(of: shortcut) {
            throw SettingsError("\(shortcut.label) is already assigned to \(owner). Choose another shortcut or remove that one first.")
        }
    }
}
