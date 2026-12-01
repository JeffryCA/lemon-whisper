import SwiftUI
import Carbon

@MainActor
final class LemonWhisperController: ObservableObject {
    weak var rewriteBubble: RewriteBubbleState?
    @Published var isRecording = false { didSet { refreshCancelHotKeys() } }
    @Published var selectedLanguageCode = AppSettingsStore.selectedLanguageCode {
        didSet { AppSettingsStore.selectedLanguageCode = selectedLanguageCode }
    }
    @Published var selectedBackend = TranscriptionBackend.defaultForCurrentMac
    @Published var isPreparingVoxtral = false
    @Published var qwenDownloaded = QwenModelCatalog.isDownloaded
    @Published var qwenIsBusy = false
    @Published var qwenDownloadProgress: Double?
    @Published var qwenStatus: String?
    @Published var setupState: SetupState = .bootstrapping
    @Published var processMemoryMB: Int = 0

    @Published var selectedWhisperModelID: String = WhisperModelCatalog.selectedModelID()
    @Published var selectedVoxtralModelID: String = ""
    @Published var downloadedWhisperModels: [WhisperModelOption] = []
    @Published var downloadedVoxtralModels: [VoxtralModelOption] = []

    @Published var whisperStatus: String?
    @Published var voxtralStatus: String?
    @Published var whisperDownloadProgress: [String: Double] = [:]
    @Published var voxtralDownloadProgress: [String: Double] = [:]

    @Published var selectedMicrophoneID: String? = AppSettingsStore.selectedMicrophoneUniqueID
    @Published var availableMicrophones: [MicrophoneDevice] = MicrophoneManager.availableDevices()
    @Published var recordingShortcuts: [RecordingShortcut] = AppSettingsStore.recordingShortcuts
    @Published var recordingIndicatorEnabled: Bool = AppSettingsStore.recordingIndicatorEnabled
    @Published var modelIdleTimeout: ModelIdleTimeout = AppSettingsStore.modelIdleTimeout

    var whisperOperationsInFlight: Set<String> = []
    var voxtralOperationsInFlight: Set<String> = []

    let recorder = AudioRecorder()
    var targetBundleIdentifier: String?
    var targetProcessID: pid_t?
    var recordingStartedAt: Date?
    var lastRecordingDuration: TimeInterval?
    var recordingBackend: TranscriptionBackend?
    var recordingLanguage: String?
    var recordingDictionary = TranscriptionDictionary()
    var recordingContext: String?
    var livePreviewID: UUID?
    var liveWriteTask: Task<Bool, Never>?
    var liveProgress = LiveDictationProgress()
    var liveInsertion: LiveDictationInsertion?
    var scheduledRecordingStop: DispatchWorkItem?
    var modelWarmupTask: Task<Void, Never>?
    var modelWarmupBackend: TranscriptionBackend?
    var modelIdleUnloadTimers: [TranscriptionBackend: Timer] = [:]
    var modelUnloadTasks: [TranscriptionBackend: Task<Void, Never>] = [:]
    var activeTranscriptionCounts: [TranscriptionBackend: Int] = [:]
    @Published var cancelShortcuts = AppSettingsStore.cancelShortcuts {
        didSet {
            AppSettingsStore.cancelShortcuts = cancelShortcuts
            refreshCancelHotKeys()
        }
    }
    @Published var rewriteShortcuts = AppSettingsStore.rewriteShortcuts {
        didSet {
            AppSettingsStore.rewriteShortcuts = rewriteShortcuts
            setupHotKeys()
        }
    }
    var capturingShortcut = false {
        didSet { setupHotKeys(); refreshCancelHotKeys() }
    }
    var rewriteHotKeyRefs: [EventHotKeyRef] = []
    var cancelHotKeyRefs: [EventHotKeyRef] = []
    var toggleHotKeyRefs: [EventHotKeyRef] = []

    let selectedBackendDefaultsKey = "selectedTranscriptionBackend"
    let previewInitialSetup: Bool
    let permissionManager = PermissionManager()
    let statusPollingManager = StatusPollingManager()

    let languageOptions: [LanguageOption] = [
        LanguageOption(id: "auto", title: "Auto Detect"),
        LanguageOption(id: "en", title: "English"),
        LanguageOption(id: "es", title: "Spanish"),
        LanguageOption(id: "de", title: "German"),
        LanguageOption(id: "fr", title: "French"),
        LanguageOption(id: "it", title: "Italian"),
        LanguageOption(id: "pt", title: "Portuguese"),
        LanguageOption(id: "nl", title: "Dutch"),
        LanguageOption(id: "ru", title: "Russian"),
        LanguageOption(id: "ja", title: "Japanese"),
        LanguageOption(id: "ko", title: "Korean"),
        LanguageOption(id: "zh", title: "Chinese")
    ]

    init(launchArguments: Set<String> = Set(CommandLine.arguments)) {
        self.previewInitialSetup = launchArguments.contains("--codex-preview-initial-setup")

        debugLog("🚀 LemonWhisper launch. bundle=\(Bundle.main.bundleIdentifier ?? "unknown") preview=\(previewInitialSetup)")
        permissionManager.logMicrophonePermissionState()
        permissionManager.requestAccessibilityPermission()
        permissionManager.requestMicrophonePermissionIfNeeded()
        setupHotKeys()
        setupHotKeyObservers()
        startStatusPolling()

        Task { @MainActor in
            if previewInitialSetup {
                selectedBackend = .defaultForCurrentMac
                selectedVoxtralModelID = VoxtralService.defaultModelID
                voxtralStatus = "Previewing first-run setup."
                setupState = .awaitingModelSelection(supportsVoxtral: supportsVoxtral)
                return
            }

            WhisperModelCatalog.cleanupInterruptedDownloads()
            await VoxtralService.shared.cleanupInterruptedDownloads()
            await initializeModelsAndBackend()
        }
    }
}
