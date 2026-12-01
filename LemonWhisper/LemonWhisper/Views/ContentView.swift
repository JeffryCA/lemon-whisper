import SwiftUI

struct ContentView: View {
    @ObservedObject var controller: LemonWhisperController
    @ObservedObject var historyStore: TranscriptionHistoryStore
    @ObservedObject var navigationState: AppNavigationState


    @State private var availableVoxtralModels: [VoxtralModelOption] = []
    @State private var selectedModelKey: String = ""

    var body: some View {
        VStack(spacing: 0) {
            currentContent

            Divider()

            Text(statusLine)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
        }
        .lemonWindowBackground()
        .frame(
            minWidth: minimumContentWidth,
            idealWidth: idealContentWidth
        )
        .fixedSize(horizontal: false, vertical: navigationState.currentRoute == nil)
        .task {
            await loadModels()
            syncSelectedModelKey()
            controller.refreshAvailableMicrophones()
        }
        .onChange(of: controller.qwenDownloaded) { _, _ in syncSelectedModelKey() }
        .onChange(of: controller.selectedBackend) { _, _ in syncSelectedModelKey() }
        .onChange(of: controller.selectedWhisperModelID) { _, _ in syncSelectedModelKey() }
        .onChange(of: controller.selectedVoxtralModelID) { _, _ in syncSelectedModelKey() }
        .onChange(of: controller.downloadedWhisperModels.map(\.id)) { _, _ in syncSelectedModelKey() }
        .onChange(of: controller.downloadedVoxtralModels.map(\.id)) { _, _ in syncSelectedModelKey() }
        .onChange(of: navigationState.currentRoute) { _, newRoute in
            AppWindowController.shared.updateWindowSize(for: newRoute)
        }
    }

    private var downloadedModels: [LocalModelItem] {
        let whisper = controller.downloadedWhisperModels.map { model in
            LocalModelItem(
                engine: .whisper,
                baseID: model.id,
                title: model.title,
                downloadSizeLabel: model.downloadSizeLabel,
                expectedPeakMemoryLabel: model.expectedPeakMemoryLabel,
                description: model.family
            )
        }

        let voxtral = controller.downloadedVoxtralModels.map { model in
            LocalModelItem(
                engine: .voxtral,
                baseID: model.id,
                title: model.title,
                downloadSizeLabel: model.downloadSizeLabel,
                expectedPeakMemoryLabel: model.expectedPeakMemoryLabel,
                description: model.description
            )
        }

        let allModels = controller.supportsVoxtral ? (whisper + voxtral + (controller.qwenDownloaded ? [controller.qwenModel] : [])) : whisper
        return allModels.sorted(by: { $0.title < $1.title })
    }

    private var statusLine: String {
        controller.statusLineText
    }

    private func loadModels() async {
        availableVoxtralModels = await controller.voxtralCatalog
    }

    private func syncSelectedModelKey() {
        if let current = currentSelectedDownloadedModelKey() {
            selectedModelKey = current
            return
        }
        if let fallback = downloadedModels.first {
            selectedModelKey = fallback.id
            return
        }
        selectedModelKey = ""
    }

    private func currentSelectedDownloadedModelKey() -> String? {
        switch controller.selectedBackend {
        case .qwen:
            let key = controller.qwenModel.id
            return downloadedModels.contains(where: { $0.id == key }) ? key : nil
        case .whisper:
            let key = "\(ModelEngine.whisper.rawValue):\(controller.selectedWhisperModelID)"
            return downloadedModels.contains(where: { $0.id == key }) ? key : nil
        case .voxtral:
            let key = "\(ModelEngine.voxtral.rawValue):\(controller.selectedVoxtralModelID)"
            return downloadedModels.contains(where: { $0.id == key }) ? key : nil
        }
    }

    private var microphoneSelectionBinding: Binding<String?> {
        Binding(
            get: { controller.selectedMicrophoneID },
            set: { controller.selectMicrophone($0) }
        )
    }

    private func applyModelSelection(key: String) {
        guard let model = downloadedModels.first(where: { $0.id == key }) else { return }
        switch model.engine {
        case .llm: return
        case .qwen:
            controller.selectQwenAndActivate()
        case .whisper:
            controller.selectDownloadedWhisperModelAndActivate(model.baseID)
        case .voxtral:
            controller.selectDownloadedVoxtralModelAndActivate(model.baseID)
        }
    }

    @ViewBuilder
    private var currentContent: some View {
        switch navigationState.currentRoute {
        case .manageModels:
            DetailContainer(
                title: "Manage local models",
                onBack: navigationState.goHome
            ) {
                ManageModelsView(
                    controller: controller,
                    availableVoxtralModels: availableVoxtralModels
                )
            }
        case .shortcuts:
            DetailContainer(title: "Keyboard shortcuts", onBack: navigationState.goHome) {
                KeyboardShortcutsView(controller: controller)
            }
        case .rewrite:
            DetailContainer(title: "Rewrite", onBack: navigationState.goHome) { RewriteSettingsView() }
        case .polishing:
            DetailContainer(title: "Transcript polishing", onBack: navigationState.goHome) {
                PolishingSettingsView()
            }
        case .dictationSettings:
            DetailContainer(title: "Dictation settings", onBack: navigationState.goHome) {
                DictationSettingsView(controller: controller)
            }
        case .transcriptions:
            DetailContainer(
                title: "Transcriptions",
                onBack: navigationState.goHome,
                trailingContent: {
                    HistoryExportButton(store: historyStore)
                }
            ) {
                TranscriptionHistoryView(store: historyStore)
            }
        case .none:
            homeContent
        }
    }

    private var homeContent: some View {
        VStack(spacing: 0) {
            if controller.showsSetupCard {
                SetupStatusCard(
                    title: controller.setupCardTitle,
                    message: controller.setupCardMessage,
                    progress: controller.setupCardProgress,
                    showsProgress: controller.setupCardShowsProgress
                ) {
                    navigationState.show(.manageModels)
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 12)
            }

            HomeSettingsCard {
                HomeValueRow(title: "Language") {
                    Picker("", selection: $controller.selectedLanguageCode) {
                        ForEach(controller.languageOptions) { option in
                            Text(option.title).tag(option.id)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 220, alignment: .trailing)
                }

                Divider()

                HomeValueRow(title: "Microphone") {
                    Picker("", selection: microphoneSelectionBinding) {
                        Text("System Default").tag(Optional<String>.none)
                        ForEach(controller.availableMicrophones) { device in
                            Text(device.name).tag(Optional(device.id))
                        }
                    }
                    .labelsHidden()
                    .frame(width: 220, alignment: .trailing)
                }

                Divider()

                HomeValueRow(title: "Transcription model") {
                    Picker("", selection: $selectedModelKey) {
                        if downloadedModels.isEmpty {
                            Text("No downloaded models").tag("")
                        } else {
                            ForEach(downloadedModels) { model in
                                Text(model.title).tag(model.id)
                            }
                        }
                    }
                    .labelsHidden()
                    .frame(width: 220, alignment: .trailing)
                    .disabled(downloadedModels.isEmpty)
                    .onChange(of: selectedModelKey) { _, newValue in
                        guard !newValue.isEmpty, newValue != currentSelectedDownloadedModelKey() else { return }
                        applyModelSelection(key: newValue)
                    }
                }

                if controller.supportsVoxtral {
                    HomeValueRow(title: "LLM") {
                        LLMPicker()
                            .labelsHidden()
                            .frame(width: 220, alignment: .trailing)
                    }
                }

            }
            .padding(.horizontal, 20)
            .padding(.top, controller.showsSetupCard ? 0 : 16)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                navigationButton("Manage local models", icon: "internaldrive", route: .manageModels)
                navigationButton("Dictation settings", icon: "slider.horizontal.3", route: .dictationSettings)
                if controller.supportsVoxtral {
                    navigationButton("Rewrite", icon: "pencil.line", route: .rewrite)
                    navigationButton("Transcript polishing", icon: "textformat", route: .polishing)
                }
                navigationButton("Keyboard shortcuts", icon: "keyboard", route: .shortcuts)
                navigationButton("Transcriptions", icon: "clock", route: .transcriptions)
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .lemonWindowBackground()
    }

    private func navigationButton(_ title: String, icon: String, route: AppRoute) -> some View {
        Button { navigationState.show(route) } label: {
            HStack(spacing: 8) {
                Image(systemName: icon).frame(width: 18).foregroundStyle(.secondary)
                Text(title)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .lemonSurface(showsBorder: true, showsShadow: false)
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private var minimumContentWidth: CGFloat {
        switch navigationState.currentRoute {
        case .manageModels, .dictationSettings, .polishing, .rewrite, .shortcuts:
            return 640
        case .transcriptions:
            return 720
        case .none:
            return 480
        }
    }

    private var idealContentWidth: CGFloat {
        switch navigationState.currentRoute {
        case .manageModels, .dictationSettings, .polishing, .rewrite, .shortcuts:
            return 720
        case .transcriptions:
            return 760
        case .none:
            return 520
        }
    }
}

private struct DetailContainer<Content: View, TrailingContent: View>: View {
    let title: String
    let subtitle: String?
    let onBack: () -> Void
    let trailingContent: TrailingContent
    let content: Content

    init(
        title: String,
        subtitle: String? = nil,
        onBack: @escaping () -> Void,
        @ViewBuilder trailingContent: () -> TrailingContent,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.onBack = onBack
        self.trailingContent = trailingContent()
        self.content = content()
    }

    init(title: String, subtitle: String? = nil, onBack: @escaping () -> Void, @ViewBuilder content: () -> Content)
    where TrailingContent == EmptyView {
        self.init(title: title, subtitle: subtitle, onBack: onBack, trailingContent: { EmptyView() }, content: content)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 0) {
                Button {
                    onBack()
                } label: {
                    Label("Back", systemImage: "chevron.left")
                        .foregroundStyle(.secondary)
                        .padding(.leading, 20)
                        .padding(.trailing, 14)
                        .padding(.vertical, 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.title3.weight(.semibold))
                    if let subtitle {
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                trailingContent
            }
            .padding(.trailing, 20)
            .padding(.vertical, 3)
            .lemonBarBackground()

            Divider()

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct HomeSettingsCard<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            content
        }
        .lemonSurface(showsBorder: true, showsShadow: true)
    }
}

private struct SetupStatusCard: View {
    let title: String
    let message: String
    let progress: Double?
    let showsProgress: Bool
    let onManageModels: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.title3.weight(.semibold))

            Text(message)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if showsProgress {
                if let progress {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                        .lemonNeutralProgressTint()
                } else {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .lemonNeutralProgressTint()
                }
            }

            if !showsProgress {
                Button("Download a model", action: onManageModels)
                    .buttonStyle(NeutralActionButtonStyle())
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lemonSurface(showsBorder: true, showsShadow: true)
    }
}

private struct HomeValueRow<Accessory: View>: View {
    let title: String
    var topPadding: CGFloat = 9
    var bottomPadding: CGFloat = 9
    let accessory: Accessory

    init(
        title: String,
        topPadding: CGFloat = 9,
        bottomPadding: CGFloat = 9,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.title = title
        self.topPadding = topPadding
        self.bottomPadding = bottomPadding
        self.accessory = accessory()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            Text(title)
                .foregroundStyle(.primary)

            Spacer(minLength: 12)

            accessory
        }
        .padding(.horizontal, 16)
        .padding(.top, topPadding)
        .padding(.bottom, bottomPadding)
    }
}
