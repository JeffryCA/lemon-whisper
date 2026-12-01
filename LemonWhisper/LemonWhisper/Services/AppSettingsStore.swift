import Foundation

/// Persists user-configurable settings across launches.
enum AppSettingsStore {
    static var defaults = UserDefaults.standard
    private static let selectedLanguageKey = "selectedLanguageCode"
    private static let recordingShortcutKey = "recordingShortcut"
    private static let recordingShortcutsKey = "recordingShortcuts"
    private static let selectedMicrophoneUniqueIDKey = "selectedMicrophoneUniqueID"
    private static let recordingIndicatorEnabledKey = "recordingIndicatorEnabled"
    private static let modelIdleTimeoutKey = "modelIdleTimeout"

    static let vocabularyHintsEnabledKey = "vocabularyHintsEnabled"

    static var vocabularyHintsEnabled: Bool { defaults.bool(forKey: vocabularyHintsEnabledKey) }

    static let livePreviewEnabledKey = "livePreviewEnabled"

    static var livePreviewEnabled: Bool { defaults.bool(forKey: livePreviewEnabledKey) }

    static var selectedLanguageCode: String {
        get { defaults.string(forKey: selectedLanguageKey) ?? "auto" }
        set { defaults.set(newValue, forKey: selectedLanguageKey) }
    }

    static var modelIdleTimeout: ModelIdleTimeout {
        get {
            guard let raw = defaults.string(forKey: modelIdleTimeoutKey),
                  let timeout = ModelIdleTimeout(rawValue: raw) else {
                return .oneMinute
            }
            return timeout
        }
        set { defaults.set(newValue.rawValue, forKey: modelIdleTimeoutKey) }
    }

    static var rewriteShortcuts: [RecordingShortcut] {
        get {
            if let data = defaults.data(forKey: "rewriteShortcuts"),
               let saved = try? JSONDecoder().decode([RecordingShortcut].self, from: data) { return saved }
            let existing = recordingShortcuts + cancelShortcuts
            return existing.contains { $0.conflicts(with: .rewriteDefault) } ? [] : [.rewriteDefault]
        }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: "rewriteShortcuts") }
    }

    static var cancelShortcuts: [RecordingShortcut] {
        get {
            if let data = defaults.data(forKey: "cancelShortcutsV2"),
               let saved = try? JSONDecoder().decode([RecordingShortcut].self, from: data) { return saved }
            let previous = defaults.data(forKey: "cancelRecordingShortcuts").flatMap {
                try? JSONDecoder().decode([RecordingShortcut].self, from: $0)
            } ?? []
            return [RecordingShortcut.DoubleTap.option.shortcut, RecordingShortcut.DoubleTap.control.shortcut] + previous
        }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: "cancelShortcutsV2") }
    }

    static var recordingShortcuts: [RecordingShortcut] {
        get {
            if let data = defaults.data(forKey: recordingShortcutsKey),
               let decoded = try? JSONDecoder().decode([RecordingShortcut].self, from: data),
               !decoded.isEmpty {
                return decoded
            }

            // Migrate the single-shortcut preference used by earlier releases.
            if let data = defaults.data(forKey: recordingShortcutKey),
               let decoded = try? JSONDecoder().decode(RecordingShortcut.self, from: data) {
                return [decoded]
            }

            return [.default]
        }
        set {
            guard let data = try? JSONEncoder().encode(newValue) else { return }
            defaults.set(data, forKey: recordingShortcutsKey)
        }
    }

    static var recordingIndicatorEnabled: Bool {
        get { defaults.bool(forKey: recordingIndicatorEnabledKey) }
        set { defaults.set(newValue, forKey: recordingIndicatorEnabledKey) }
    }

    /// `nil` means "use the system default input device".
    static var selectedMicrophoneUniqueID: String? {
        get { defaults.string(forKey: selectedMicrophoneUniqueIDKey) }
        set { defaults.set(newValue, forKey: selectedMicrophoneUniqueIDKey) }
    }
}
