import SwiftUI

struct RewriteSettingsView: View {
    static let modelKey = "rewrite.model"
    @AppStorage(Self.modelKey) private var model = ""
    @ObservedObject private var models = PolishingModelStore.shared
    @StateObject private var prompt = PromptEditor(.rewrite)
    @Environment(\.appearsActive) private var active

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Rewrite model", selection: $model) {
                Text("Automatic").tag("")
                ForEach(models.installed, id: \.self) { Text(TranscriptPolisher.title($0)).tag($0) }
                if !model.isEmpty && !models.installed.contains(model) {
                    Text("\(TranscriptPolisher.title(model)) (missing)").tag(model)
                }
            }
            Text("Rewrite prompt").font(.headline)
            TextEditor(text: prompt.binding)
                .font(.body).padding(8).scrollContentBackground(.hidden)
                .background(.background, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(LemonChrome.border))
                .accessibilityLabel("Rewrite prompt").disabled(!prompt.readable)
            if let error = prompt.error { Text(error).foregroundStyle(.red) }
        }.padding(20)
        .onAppear { prompt.reload() }
        .onChange(of: active) { _, active in if active { prompt.reload() } }
    }
}
