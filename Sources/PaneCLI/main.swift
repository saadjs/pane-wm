import AppKit
import PaneCore

#if DEBUG
let command = "pane-dev", application = "sh.saad.pane.dev", folder = "pane-dev"
#else
let command = "pane", application = "sh.saad.pane", folder = "pane"
#endif

let store = SettingsStore(
    url: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/\(folder)/settings.json"),
    layout: .current
)

let usage = """
Usage: \(command) <command>

  bind <shortcut> <app or action>   Assign a shortcut, such as: \(command) bind ctrl+1 Safari
  unbind <shortcut>                 Free a shortcut
  set <setting> <value>             Change a layout setting, such as: \(command) set gap 12
  list                              Show all shortcuts and settings
  apps [text]                       List installed apps, optionally only those containing text
  check [--json]                    Report anything wrong with the settings or shortcuts
  do <action>                       Arrange the focused window now

Shortcuts: ctrl, opt, shift and cmd joined with + to a key: a letter, a digit, a symbol,
  left, right, up, down, return, space, tab, delete, home, end, pageup, pagedown or f1 to f20.
Actions: \(WindowAction.Group.allCases.map { $0.actions.map(\.rawValue).joined(separator: ", ") }.joined(separator: ",\n  "))
Settings: gap (0 to 80), maximizeInset (0 to 160), resizeStep (10 to 200), cycleSizes (true or false)
File: \(store.url.path)
"""

var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: application).isEmpty }

func action(_ name: String) -> WindowAction? {
    WindowAction.allCases.first { $0.rawValue.caseInsensitiveCompare(name) == .orderedSame }
}

func send(_ request: PaneRequest) throws -> [String] {
    guard let problems = request.send(to: application) else {
        throw SettingsError("Pane didn’t answer. If you just updated it, quit and reopen it.")
    }
    return problems
}

/// Saves a change, applies it, and says what isn't working.
func edit(_ change: (inout Configuration) throws -> String) throws {
    var configuration = try store.loadUpgrading()
    let message = try change(&configuration)
    try store.save(configuration)
    print(message)
    guard isRunning else { return print("Pane isn’t running. The change applies when it opens.") }
    for problem in try send(.reload) { print("warning: \(problem)") }
}

func check(json: Bool) throws -> Bool {
    var problems: [String] = []
    let running = isRunning
    do {
        let configuration = try store.load()
        if running {
            problems = try send(.reload)
        } else {
            problems = configuration.apps.filter { $0.bundleIdentifier == nil }.map { store.catalog.missing($0.reference) }
        }
    } catch let error as SettingsError { problems = error.problems }
    if json {
        let report: [String: Any] = [
            "ok": problems.isEmpty, "problems": problems, "running": running, "file": store.url.path,
        ]
        let data = try JSONSerialization.data(
            withJSONObject: report, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        print(String(decoding: data, as: UTF8.self))
    } else {
        problems.forEach { print($0) }
        if problems.isEmpty { print("Settings are fine.") }
        if !running { print("Pane isn’t running, so shortcuts weren’t checked against macOS.") }
    }
    return problems.isEmpty
}

func run(_ arguments: [String]) throws -> Bool {
    let rest = Array(arguments.dropFirst())
    let text = rest.dropFirst().joined(separator: " ")
    switch (arguments.first, rest.count) {
    case ("bind", 2...):
        let shortcut = try Shortcut(rest[0], layout: store.layout)
        if let action = action(text) {
            try edit {
                try $0.bind(action, to: shortcut)
                return "\(shortcut.label) → \(action.title)"
            }
        } else {
            guard let app = store.catalog.find(text) else { throw SettingsError(store.catalog.missing(text)) }
            try edit {
                try $0.bind(AppBinding(
                    reference: store.catalog.reference(for: app.bundleIdentifier),
                    bundleIdentifier: app.bundleIdentifier, shortcut: shortcut
                ))
                return "\(shortcut.label) → \(app.name)"
            }
        }
    case ("unbind", 1):
        let shortcut = try Shortcut(rest[0], layout: store.layout)
        try edit {
            guard let owner = $0.unbind(shortcut) else { throw SettingsError("\(shortcut.label) isn’t assigned.") }
            return "\(shortcut.label) no longer opens or arranges anything (was \(owner))."
        }
    case ("set", 2):
        let value: Any = if let number = Double(rest[1]) { number } else if let flag = Bool(rest[1]) { flag } else { rest[1] }
        try edit {
            try $0.layout.set(rest[0], to: value)
            return "\(rest[0]) = \(rest[1])"
        }
    case ("list", 0):
        let configuration = try store.load()
        func row(_ shortcut: Shortcut, _ name: String) {
            print(shortcut.text(layout: store.layout).padding(toLength: 24, withPad: " ", startingAt: 0) + name)
        }
        for app in configuration.apps { row(app.shortcut, app.reference) }
        for action in WindowAction.Group.allCases.flatMap(\.actions) {
            if let shortcut = configuration.windowShortcuts[action] { row(shortcut, action.rawValue) }
        }
        let layout = configuration.layout
        print("gap = \(layout.gap.formatted()), maximizeInset = \(layout.maximizeInset.formatted()),",
              "resizeStep = \(layout.resizeStep.formatted()), cycleSizes = \(layout.cycleSizes)")
    case ("apps", _):
        let filter = rest.joined(separator: " ")
        for app in store.catalog.all() where filter.isEmpty || app.name.localizedCaseInsensitiveContains(filter) {
            print("\(app.name)\t\(app.bundleIdentifier)")
        }
    case ("check", 0): return try check(json: false)
    case ("check", 1) where rest[0] == "--json": return try check(json: true)
    case ("do", 1):
        guard let action = action(rest[0]) else {
            throw SettingsError("“\(rest[0])” is not a window action. Run “\(command) help” for the list.")
        }
        guard isRunning else { throw SettingsError("Pane isn’t running.") }
        let problems = try send(.perform(action))
        if !problems.isEmpty { throw SettingsError(problems: problems) }
    case ("help", _), ("--help", _), ("-h", _), (nil, _): print(usage)
    default:
        FileHandle.standardError.write(Data((usage + "\n").utf8))
        return false
    }
    return true
}

do { exit(try run(Array(CommandLine.arguments.dropFirst())) ? 0 : 1) }
catch {
    FileHandle.standardError.write(Data("error: \(error.localizedDescription)\n".utf8))
    exit(1)
}
