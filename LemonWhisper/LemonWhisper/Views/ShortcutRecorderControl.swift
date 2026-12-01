import SwiftUI
import AppKit

struct KeyboardShortcutsView: View {
    @ObservedObject var controller: LemonWhisperController
    @State private var activeRow: String?
    @Environment(\.appearsActive) private var appearsActive

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                row("Start / stop recording", Binding(get: { controller.recordingShortcuts },
                    set: controller.updateRecordingShortcuts), reserved: controller.cancelShortcuts + controller.rewriteShortcuts)
                Divider()
                row("Cancel recording", $controller.cancelShortcuts,
                    reserved: controller.recordingShortcuts + controller.rewriteShortcuts, allowsEmpty: true, doubleTap: true)
                if controller.supportsVoxtral {
                    Divider()
                    row("Rewrite selection", $controller.rewriteShortcuts,
                        reserved: controller.recordingShortcuts + controller.cancelShortcuts, allowsEmpty: true)
                }
            }
            .padding(.horizontal, 16)
            .lemonSurface(showsBorder: true, showsShadow: true)
            .padding(20)
        }
        .onChange(of: appearsActive) { _, active in if !active { activeRow = nil } }
        .onChange(of: activeRow) { _, row in controller.capturingShortcut = row != nil }
        .onDisappear { controller.capturingShortcut = false }
    }

    private func row(_ title: String, _ shortcuts: Binding<[RecordingShortcut]>, reserved: [RecordingShortcut],
                     allowsEmpty: Bool = false, doubleTap: Bool = false) -> some View {
        HStack(spacing: 16) {
            Text(title).fixedSize()
            Spacer(minLength: 0)
            ShortcutRecorderControl(shortcuts: shortcuts, reserved: reserved, allowsEmpty: allowsEmpty,
                                    doubleTap: doubleTap, title: title, activeRow: $activeRow)
        }
        .padding(.vertical, 10)
    }
}

/// Records, adds, and removes global recording shortcuts. Requires at least one modifier key;
/// Escape cancels the active capture.
struct ShortcutRecorderControl: View {
    @Binding var shortcuts: [RecordingShortcut]

    var reserved: [RecordingShortcut] = []
    var allowsEmpty = false

    var doubleTap = false
    let title: String
    @Binding var activeRow: String?

    @State private var capturingIndex: Int?
    @State private var validationMessage: String?
    @State private var detector = ModifierTapDetector()
    @State private var monitor: Any?

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    shortcutButtons
                }
                .fixedSize(horizontal: true, vertical: false)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 8, alignment: .trailing)], spacing: 6) {
                    shortcutButtons
                }
            }

            if let validationMessage {
                Text(validationMessage)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onChange(of: activeRow) { _, active in
            if active != title { endCapture() }
        }
        .onDisappear { endCapture() }
    }

    @ViewBuilder
    private var shortcutButtons: some View {
        ForEach(Array(shortcuts.enumerated()), id: \.offset) { index, shortcut in
            HStack(spacing: 5) {
                Button(capturingIndex == index ? "Press a key combo…" : shortcut.displayString) {
                    beginCapture(at: index)
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .fixedSize()

                if allowsEmpty || shortcuts.count > 1 {
                    Button {
                        removeShortcut(at: index)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2.weight(.semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Remove \(shortcut.displayString)")
                    .help("Remove shortcut")
                }
            }
        }

        Button {
            beginCapture(at: shortcuts.count)
        } label: {
            if capturingIndex == shortcuts.count {
                Text("Press a key combo…")
            } else {
                Image(systemName: "plus")
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.regular)
        .fixedSize()
        .accessibilityLabel(capturingIndex == shortcuts.count ? "Press a key combination" : "Add shortcut")
        .help(doubleTap ? "Record a key combination or double-tap Option or Control" : "Add shortcut")
    }

    private func beginCapture(at index: Int) {
        endCapture()
        activeRow = title
        capturingIndex = index
        validationMessage = nil
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            if doubleTap, let gesture = detector.consume(event) {
                accept(gesture.shortcut)
                return nil
            }
            guard event.type == .keyDown else { return event }
            handle(event)
            return nil
        }
    }

    private func handle(_ event: NSEvent) {
        guard event.keyCode != 53 else {
            validationMessage = nil
            endCapture()
            return
        } // Escape cancels without changing the shortcut

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.contains(.command) || flags.contains(.control) || flags.contains(.option),
              let character = event.charactersIgnoringModifiers?.lowercased().first else {
            validationMessage = "Use Command, Control, or Option with a key."
            return
        }

        let shortcut = RecordingShortcut(
            keyCode: UInt32(event.keyCode),
            character: String(character),
            usesCommand: flags.contains(.command),
            usesShift: flags.contains(.shift),
            usesOption: flags.contains(.option),
            usesControl: flags.contains(.control)
        )

        accept(shortcut)
    }

    private func accept(_ shortcut: RecordingShortcut) {
        guard let capturingIndex else { return }
        guard !reserved.contains(where: { $0.conflicts(with: shortcut) }) else {
            validationMessage = "Another action already uses that shortcut."
            return
        }
        guard !shortcuts.enumerated().contains(where: { index, existing in
            existing.conflicts(with: shortcut) && index != capturingIndex
        }) else {
            validationMessage = "That shortcut is already configured."
            return
        }

        if capturingIndex < shortcuts.count {
            shortcuts[capturingIndex] = shortcut
        } else {
            shortcuts.append(shortcut)
        }
        validationMessage = nil
        endCapture()
    }

    private func removeShortcut(at index: Int) {
        guard shortcuts.indices.contains(index), allowsEmpty || shortcuts.count > 1 else { return }
        if capturingIndex != nil {
            endCapture()
        }
        shortcuts.remove(at: index)
    }

    private func endCapture() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        detector = ModifierTapDetector()
        monitor = nil
        capturingIndex = nil
        if activeRow == title { activeRow = nil }
    }
}
