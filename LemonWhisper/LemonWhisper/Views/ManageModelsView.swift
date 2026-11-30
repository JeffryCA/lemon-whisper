import SwiftUI

struct ManageModelsView: View {
    @ObservedObject var controller: LemonWhisperController
    let availableVoxtralModels: [VoxtralModelOption]

    @ObservedObject private var polishing = PolishingModelStore.shared

    private var languageModels: [LocalModelItem] {
        guard controller.supportsVoxtral else { return [] }
        return TranscriptPolisher.catalog.map { model in
            LocalModelItem(engine: .llm, baseID: model.repo, title: TranscriptPolisher.title(model.repo),
                           downloadSizeLabel: model.size, expectedPeakMemoryLabel: model.referencePeak, description: "")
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
        return (allModels + languageModels.filter { polishing.installed.contains($0.baseID) }).sorted(by: { $0.title < $1.title })
    }

    private var availableModels: [LocalModelItem] {
        let whisper = controller.whisperCatalog.map { model in
            LocalModelItem(
                engine: .whisper,
                baseID: model.id,
                title: model.title,
                downloadSizeLabel: model.downloadSizeLabel,
                expectedPeakMemoryLabel: model.expectedPeakMemoryLabel,
                description: model.family
            )
        }

        let voxtral = availableVoxtralModels.map { model in
            LocalModelItem(
                engine: .voxtral,
                baseID: model.id,
                title: model.title,
                downloadSizeLabel: model.downloadSizeLabel,
                expectedPeakMemoryLabel: model.expectedPeakMemoryLabel,
                description: model.description
            )
        }

        let alternatives = (controller.supportsVoxtral ? whisper + voxtral : whisper)
            .sorted { $0.title < $1.title }
        let all = controller.supportsVoxtral ? [controller.qwenModel] + alternatives : alternatives
        return (languageModels + all).filter { !isDownloaded($0) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ModelSectionCard(title: "Downloaded") {
                    if downloadedModels.isEmpty {
                        EmptySectionText("No local models yet. Download one model below to use the app.")
                    } else {
                        ForEach(downloadedModels) { model in
                            DownloadedModelRow(model: model) {
                                remove(model)
                            }

                            if model.id != downloadedModels.last?.id {
                                Divider()
                            }
                        }
                    }
                }

                if let error = polishing.error { Text(error).foregroundStyle(.red) }

                ModelSectionCard(title: "Available") {
                    if availableModels.isEmpty {
                        EmptySectionText("All listed models are already downloaded")
                    } else {
                        ForEach(availableModels) { model in
                            AvailableModelRow(
                                model: model,
                                progress: downloadProgress(for: model),
                                isBusy: isBusy(model),
                                showsInlineProgress: true
                            ) {
                                download(model)
                            }

                            if model.id != availableModels.last?.id {
                                Divider()
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
        .scrollContentBackground(.hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .lemonWindowBackground()
    }

    private func isDownloaded(_ model: LocalModelItem) -> Bool {
        switch model.engine {
        case .llm:
            polishing.installed.contains(model.baseID)
        case .qwen:
            controller.qwenDownloaded
        case .whisper:
            controller.isWhisperModelDownloaded(model.baseID)
        case .voxtral:
            controller.isVoxtralModelDownloaded(model.baseID)
        }
    }

    private func download(_ model: LocalModelItem) {
        switch model.engine {
        case .llm:
            Task { await polishing.download(model.baseID) }
        case .qwen:
            controller.downloadQwenModel()
        case .whisper:
            controller.downloadWhisperModel(model.baseID)
        case .voxtral:
            controller.downloadVoxtralModel(model.baseID)
        }
    }

    private func remove(_ model: LocalModelItem) {
        switch model.engine {
        case .llm:
            polishing.remove(model.baseID)
        case .qwen:
            controller.removeQwenModel()
        case .whisper:
            controller.removeWhisperModel(model.baseID)
        case .voxtral:
            controller.removeVoxtralModel(model.baseID)
        }
    }

    private func isBusy(_ model: LocalModelItem) -> Bool {
        switch model.engine {
        case .llm:
            polishing.busy.contains(model.baseID)
        case .qwen:
            controller.qwenIsBusy
        case .whisper:
            controller.isWhisperBusy(model.baseID)
        case .voxtral:
            controller.isVoxtralBusy(model.baseID)
        }
    }

    private func downloadProgress(for model: LocalModelItem) -> Double? {
        switch model.engine {
        case .llm:
            nil
        case .qwen:
            controller.qwenDownloadProgress
        case .whisper:
            controller.whisperProgress(model.baseID)
        case .voxtral:
            controller.voxtralProgress(model.baseID)
        }
    }
}

private struct ModelSectionCard<Content: View>: View {
    let title: String
    let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.headline)
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 10)

            VStack(spacing: 0) {
                content
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
        .lemonSurface(showsBorder: true, showsShadow: true)
    }
}

private struct DownloadedModelRow: View {
    let model: LocalModelItem
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ModelName(model: model)

            Spacer()

            Button(role: .destructive, action: onRemove) {
                Image(systemName: "trash")
            }
            .buttonStyle(NeutralIconButtonStyle(foreground: .secondary))
            .accessibilityLabel("Delete " + model.title)
        }
        .padding(.vertical, 10)
    }
}

private struct AvailableModelRow: View {
    let model: LocalModelItem
    let progress: Double?
    let isBusy: Bool
    let showsInlineProgress: Bool
    let onDownload: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                ModelName(model: model)

                Spacer(minLength: 12)

                Button(isBusy ? "Downloading..." : "Download", action: onDownload)
                    .buttonStyle(NeutralActionButtonStyle())
                    .accessibilityLabel("Download " + model.title)
                    .disabled(isBusy)
            }

            if showsInlineProgress, let progress, isBusy {
                ProgressView(value: progress)
                    .progressViewStyle(.linear)
                    .lemonNeutralProgressTint()
            } else if showsInlineProgress, isBusy {
                ProgressView()
                    .progressViewStyle(.linear)
                    .lemonNeutralProgressTint()
            }
        }
        .padding(.vertical, 10)
    }
}

private struct EmptySectionText: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 12)
    }
}


private struct ModelName: View {
    let model: LocalModelItem

    @AppStorage private var loaded: Int
    @AppStorage private var peak: Int

    init(model: LocalModelItem) {
        self.model = model
        _loaded = AppStorage(wrappedValue: 0, "polishing.loaded." + model.baseID)
        _peak = AppStorage(wrappedValue: 0, "polishing.peak." + model.baseID)
    }

    private var metrics: String {
        var parts = ["Download " + model.downloadSizeLabel]
        if loaded > 0 { parts.append("Loaded " + ByteCountFormatter.string(fromByteCount: Int64(loaded), countStyle: .file)) }
        let peakLabel = peak > 0 ? ByteCountFormatter.string(fromByteCount: Int64(peak), countStyle: .file) : model.expectedPeakMemoryLabel
        parts.append("Peak " + peakLabel)
        return parts.joined(separator: "  ·  ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(model.title).fontWeight(.medium)
                Text(model.engine == .llm ? "LLM" : "Transcription")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.secondary.opacity(0.1), in: Capsule())
            }
            Text(metrics).font(.caption).foregroundStyle(.secondary)
                .help(model.engine == .llm ? "Peak MLX allocation from a short reference dictation, or the highest peak recorded on this Mac. Longer inputs can use more memory." : "Model download size and expected peak memory.")
        }
    }
}
