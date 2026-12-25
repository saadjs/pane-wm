import AppKit
import Observation
import PaneCore
import SwiftUI

/// The UI is a standard system button. Only shortcut capture needs application code.
struct ShortcutControl: View {
    let model: PaneModel
    /// Nil for an app just chosen in settings, which starts recording right away.
    let target: ShortcutTarget?
    let name: String
    @State private var capture = ShortcutCapture()

    var body: some View {
        HStack(spacing: 6) {
            Button(capture.isRecording ? capture.prompt : shortcut?.label ?? "Record") { record() }
            .disabled(model.isRecordingShortcut && !capture.isRecording)
            .help(capture.isRecording ? "Press a shortcut. Escape cancels." : "Record shortcut for \(name)")
            .accessibilityLabel("Shortcut for \(name): \(shortcut?.label ?? "Not assigned")")
            if case .window(let action) = target {
                Button { model.configuration.windowShortcuts[action] = nil } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .disabled(shortcut == nil || model.isRecordingShortcut)
                .help("Clear shortcut for \(name)")
                .accessibilityLabel("Clear shortcut for \(name)")
            }
        }
        .task {
            guard target == nil else { return }
            // The settings window becomes key again shortly after the app chooser closes.
            for _ in 0..<20 where !capture.isRecording {
                record()
                if !capture.isRecording { try? await Task.sleep(for: .milliseconds(50)) }
            }
        }
        .onDisappear { capture.cancel() }
    }

    private var shortcut: Shortcut? { target.flatMap(model.shortcut) }

    private func record() {
        capture.begin(
            keyLabel: model.keyLabel,
            onRecordingChange: { model.isRecordingShortcut = $0 },
            onCapture: {
                if let target { model.assign($0, to: target) } else { model.addPendingApp(with: $0) }
            }
        )
    }
}

@MainActor
@Observable
private final class ShortcutCapture {
    private(set) var isRecording = false
    private(set) var prompt = "Press shortcut…"
    @ObservationIgnored private var eventMonitor: Any?
    @ObservationIgnored private var focusObserver: NSObjectProtocol?
    @ObservationIgnored private var onRecordingChange: ((Bool) -> Void)?
    @ObservationIgnored private var onCapture: ((Shortcut) -> Void)?

    isolated deinit { cancel() }

    func begin(
        keyLabel: @escaping (UInt32) -> String,
        onRecordingChange: @escaping (Bool) -> Void, onCapture: @escaping (Shortcut) -> Void
    ) {
        guard !isRecording, let window = NSApplication.shared.keyWindow else { return }
        self.onRecordingChange = onRecordingChange
        self.onCapture = onCapture
        prompt = "Press shortcut…"
        isRecording = true
        // Unregister Pane's hotkeys so an existing assignment can be recorded again.
        onRecordingChange(true)
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak self, weak window] event in
            guard let self else { return event }
            guard event.type == .keyDown, event.window === window else {
                self.cancel()
                return event
            }
            if event.keyCode == 53 { self.cancel(); return nil }
            if event.isARepeat { return nil }
            let shortcut = Shortcut(keyCode: UInt32(event.keyCode), modifiers: Self.modifiers(event), keyLabel: keyLabel(UInt32(event.keyCode)))
            guard shortcut.isValid else {
                self.prompt = "Include ⌃, ⌥, or ⌘"
                NSSound.beep()
                return nil
            }
            let callback = self.onCapture
            self.cancel()
            callback?(shortcut)
            return nil
        }
        focusObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.cancel() }
        }
    }

    func cancel() {
        guard isRecording else { return }
        if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
        if let focusObserver { NotificationCenter.default.removeObserver(focusObserver) }
        eventMonitor = nil
        focusObserver = nil
        isRecording = false
        onRecordingChange?(false)
        onRecordingChange = nil
        onCapture = nil
    }

    private static func modifiers(_ event: NSEvent) -> UInt32 {
        var result: UInt32 = 0
        let flags = event.modifierFlags
        if flags.contains(.control) { result |= Shortcut.control }
        if flags.contains(.option) { result |= Shortcut.option }
        if flags.contains(.shift) { result |= Shortcut.shift }
        if flags.contains(.command) { result |= Shortcut.command }
        return result
    }
}
