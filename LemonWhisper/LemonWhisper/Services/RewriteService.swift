import SwiftUI
import os

@MainActor
final class RewriteService: NSObject {
    private let controller: LemonWhisperController
    init(controller: LemonWhisperController) { self.controller = controller }
    private var rewriting = false

    @objc func rewriteSelection() {
        guard !rewriting, !controller.isRecording,
              let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() else { return }
        rewriting = true
        RunLoop.main.perform { [self] in
            MainActor.assumeIsolated { performRewrite(in: app) }
        }
    }

    private func performRewrite(in app: NSRunningApplication) {
        defer { rewriting = false }
        guard app.isActive else { return }
        let insertion = TranscriptionManager.shared.beginLiveDictation(processID: app.processIdentifier)
        let text = insertion?.originalSelection ?? copiedSelection(in: app)
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { NSSound.beep(); return }
        do {
            guard let result = try rewrite(text), result != text else { return }
            for _ in 0..<20 where !app.isActive {
                RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.025))
            }
            guard app.isActive else { return }
            if let insertion {
                Task { @MainActor in
                    if insertion.fieldChange == .unchanged { _ = await insertion.update(result) }
                }
            } else if copiedSelection(in: app) == text, app.isActive {
                let board = NSPasteboard.general
                let saved = snapshot(board)
                board.clearContents()
                guard board.setString(result, forType: .string) else { restore(saved, to: board); return }
                let revision = board.changeCount
                command(9, in: app) // Paste
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    if board.changeCount == revision { self.restore(saved, to: board) }
                }
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = error.localizedDescription
            alert.runModal()
        }
    }

    // Editors with custom text surfaces may only expose their selection through Copy.
    private func copiedSelection(in app: NSRunningApplication) -> String? {
        guard app.isActive else { return nil }
        let board = NSPasteboard.general
        let saved = snapshot(board)
        let revision = board.changeCount
        command(8, in: app) // Copy
        for _ in 0..<30 where board.changeCount == revision {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.01))
        }
        guard board.changeCount != revision else { return nil }
        defer { restore(saved, to: board) }
        if let data = board.data(forType: .init("vscode-editor-data")),
           let metadata = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           metadata["isFromEmptySelection"] as? Bool == true { return nil }
        return app.isActive ? board.string(forType: .string) : nil
    }

    private func command(_ key: CGKeyCode, in app: NSRunningApplication) {
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: down)
            event?.flags = .maskCommand
            event?.postToPid(app.processIdentifier)
        }
    }

    private func snapshot(_ board: NSPasteboard) -> [NSPasteboardItem] {
        (board.pasteboardItems ?? []).map { original in
            let item = NSPasteboardItem()
            for type in original.types {
                if let data = original.data(forType: type) { item.setData(data, forType: type) }
            }
            return item
        }
    }

    private func restore(_ items: [NSPasteboardItem], to board: NSPasteboard) {
        board.clearContents()
        if !items.isEmpty { board.writeObjects(items) }
    }

    private func rewrite(_ text: String) throws -> String? {
        let selected = UserDefaults.standard.string(forKey: TranscriptPolisher.modelKey)
        let override = UserDefaults.standard.string(forKey: RewriteSettingsView.modelKey) ?? ""
        let candidates = !override.isEmpty ? [override] : selected.flatMap { $0 == TranscriptPolisher.disabledModel ? nil : [$0] }
            ?? Array(TranscriptPolisher.repositories.reversed())
        guard let directory = candidates.lazy.compactMap(TranscriptPolisher.directory(for:)).first else {
            throw NSError(domain: "Rewrite", code: 1, userInfo: [NSLocalizedDescriptionKey: "Choose a downloaded LLM in Lemon Whisper."])
        }
        let previousApp = NSWorkspace.shared.frontmostApplication
        defer {
            if NSApp.isActive, previousApp?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                previousApp?.activate()
            }
        }
        do {
            let saved = try PromptFile.rewrite.read()
            let state = RewriteBubbleState()
            let panel = showBubble(state)
            controller.rewriteBubble = state
            defer {
                if controller.isRecording { controller.cancelRecording() }
                state.cancelled = true
                controller.rewriteBubble = nil
                panel.orderOut(nil)
            }
            let timeout = Timer(timeInterval: 480, repeats: false) { _ in NSApp.abortModal() }
            RunLoop.main.add(timeout, forMode: .modalPanel)
            NSApp.runModal(for: panel)
            timeout.invalidate()
            guard state.submitted, !state.cancelled else { return nil }
            let instruction = state.instruction.trimmingCharacters(in: .whitespacesAndNewlines)
            let prompt = instruction.isEmpty ? saved : saved + "\nFor this selection: " + instruction
            state.phase = .rewriting
            guard !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw NSError(domain: "Rewrite", code: 2, userInfo: [NSLocalizedDescriptionKey: "Add a rewrite instruction."])
            }
            // Keep the app responsive while the shared model worker completes.
            let response = OSAllocatedUnfairLock<Result<String, Error>?>(initialState: nil)
            Task.detached {
                do {
                    let result = try await TranscriptPolisher.generate(text, instructions: prompt, directory: directory)
                    response.withLock { $0 = .success(result.text) }
                } catch {
                    response.withLock { $0 = .failure(error) }
                }
            }
            let deadline = ContinuousClock.now + .seconds(95)
            while !state.cancelled, response.withLock({ $0 == nil }), ContinuousClock.now < deadline {
                RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
            }
            guard !state.cancelled else { return nil }
            guard let result = response.withLock({ $0 }) else { throw CocoaError(.userCancelled) }
            return try result.get()
        }
    }

    private func showBubble(_ state: RewriteBubbleState) -> RewritePanel {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        let frame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 800, height: 600)
        let width = min(400, frame.width)
        let rect = NSRect(x: min(max(frame.minX, mouse.x - width / 2), frame.maxX - width),
                          y: min(max(frame.minY, mouse.y - 65), frame.maxY - 56), width: width, height: 56)
        let panel = RewritePanel(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
        panel.title = "Rewrite"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: RewriteBubble(state: state, controller: controller))
        panel.onCancel = { [weak panel] in
            state.cancelled = true
            if NSApp.modalWindow === panel { NSApp.abortModal() }
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.becomesKeyOnlyIfNeeded = false
        panel.makeKeyAndOrderFront(nil)
        return panel
    }
}
