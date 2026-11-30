import SwiftUI
import UniformTypeIdentifiers

struct PolishingSettingsView: View {
    @StateObject private var prompt = PromptEditor(.polishing)
    @StateObject private var exclusions = PromptEditor(.excludedApps)
    @Environment(\.appearsActive) private var appearsActive

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LLMPicker()
            HStack {
                Text("System prompt").font(.headline)
                Spacer()
                Button("Restore default") { prompt.save(TranscriptPolisher.defaultPrompt) }
                    .disabled(!prompt.readable || prompt.text == TranscriptPolisher.defaultPrompt)
            }
            TextEditor(text: prompt.binding)
                .disabled(!prompt.readable)
                .accessibilityLabel("System prompt")
                .font(.body)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(.background, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.secondary.opacity(0.25)))
            if let error = prompt.error { Text(error).foregroundStyle(.red) }
            Text("{{app}} is replaced with the destination app’s name.")
                .font(.callout).foregroundStyle(.secondary)
            Divider()
            HStack {
                Text("Excluded apps").font(.headline)
                Spacer()
                Button("Add app…", action: chooseApps).disabled(!exclusions.readable)
            }
            let ids = TranscriptPolisher.excludedIDs(exclusions.text)
            if !ids.isEmpty {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(ids.sorted(), id: \.self) { id in
                            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
                            let name = url?.deletingPathExtension().lastPathComponent ?? id
                            HStack {
                                if let url {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                        .resizable().frame(width: 18, height: 18)
                                }
                                Text(name).help(id)
                                Spacer()
                                Button { updateExclusions(removing: id) } label: {
                                    Image(systemName: "minus.circle")
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Remove \(name) from excluded apps")
                            }
                        }
                    }
                }
                .frame(height: CGFloat(min(ids.count, 4)) * 26)
            }
            if let error = exclusions.error { Text(error).foregroundStyle(.red) }
        }.padding(20)
        .onAppear { reload() }
        .onChange(of: appearsActive) { _, active in if active { reload() } }
    }
    private func reload() {
        prompt.reload()
        exclusions.reload()
    }

    private func chooseApps() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowsMultipleSelection = true
        panel.prompt = "Exclude"
        guard panel.runModal() == .OK else { return }
        updateExclusions(adding: panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier?.lowercased() })
    }

    private func updateExclusions(adding: [String] = [], removing: String? = nil) {
        exclusions.reload()
        guard exclusions.readable else { return }
        var ids = TranscriptPolisher.excludedIDs(exclusions.text)
        ids.formUnion(adding)
        if let removing { ids.remove(removing) }
        exclusions.save(ids.sorted().joined(separator: "\n"))
    }

}

struct LLMPicker: View {
    @ObservedObject private var models = PolishingModelStore.shared
    @AppStorage(TranscriptPolisher.modelKey) private var selected = TranscriptPolisher.repositories.last!

    var body: some View {
        Picker("LLM", selection: Binding(
            get: { models.installed.contains(selected) ? selected : TranscriptPolisher.disabledModel },
            set: { selected = $0 }
        )) {
            Text("None").tag(TranscriptPolisher.disabledModel)
            ForEach(models.installed, id: \.self) { repo in
                Text(TranscriptPolisher.title(repo)).tag(repo)
            }
        }
    }
}
