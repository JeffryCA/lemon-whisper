import Foundation

extension LemonWhisperController {
    func startStatusPolling() {
        statusPollingManager.start { [weak self] in
            self?.refreshRuntimeStatus()
        }
    }

    func refreshRuntimeStatus() {
        processMemoryMB = currentProcessMemoryMB(
            including: VoxtralWorkerProcessRegistry.shared.processIdentifiers()
        )
    }

    func setupHotKeys() {
        HotKeyManager.registerHotKeys(
            into: &toggleHotKeyRefs,
            shortcuts: capturingShortcut ? [] : recordingShortcuts, signature: HotKeyManager.toggleSignature
        )
        HotKeyManager.registerHotKeys(
            into: &rewriteHotKeyRefs, shortcuts: capturingShortcut || !supportsVoxtral ? [] : rewriteShortcuts,
            signature: HotKeyManager.rewriteSignature
        )
    }

    func refreshCancelHotKeys() {
        let shortcuts = isRecording && !capturingShortcut ? cancelShortcuts.filter { candidate in
            !recordingShortcuts.contains { $0.conflicts(with: candidate) }
        } : []
        HotKeyManager.registerHotKeys(into: &cancelHotKeyRefs, shortcuts: shortcuts, signature: HotKeyManager.cancelSignature)
    }

    func setupHotKeyObservers() {
        NotificationCenter.default.addObserver(
            forName: .toggleRecordingHotKey,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            debugLog("🔔 Hotkey notification received on main queue")
            Task { @MainActor in
                self.toggleRecording()
            }
        }

        NotificationCenter.default.addObserver(
            forName: .cancelRecordingHotKey,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isRecording else { return }
                debugLog("🔔 Cancel recording notification received on main queue")
                self.cancelRecording()
            }
        }
    }
}
