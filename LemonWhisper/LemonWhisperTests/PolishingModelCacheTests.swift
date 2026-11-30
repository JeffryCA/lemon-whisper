import Foundation
import Testing
@testable import LemonWhisper

struct PolishingModelCacheTests {
    @Test func rendersOnlyTheAppPlaceholderInTheSharedPrompt() {
        #expect(TranscriptPolisher.systemPrompt("For {{app}}: {{app}}", appName: "Slack") == "For Slack: Slack")
        #expect(TranscriptPolisher.systemPrompt("Keep my words.", appName: "Mail") == "Keep my words.")
        #expect(TranscriptPolisher.systemPrompt("For {{app}}", appName: nil) == "For the active app")
    }

    @Test func defaultPolishingPreservesMixedLanguageWording() {
        let raw = "Hola, um, can you send el informe mañana?"
        let cleaned = "Hola, can you send el informe mañana?"
        let translated = "Hola, ¿puedes enviar el informe mañana?"
        let prompt = TranscriptPolisher.defaultPrompt
        #expect(TranscriptPolisher.checkedOutput(cleaned, original: raw, template: prompt) == cleaned)
        #expect(TranscriptPolisher.checkedOutput(translated, original: raw, template: prompt) == raw)
        #expect(TranscriptPolisher.checkedOutput(translated, original: raw, template: "Translate.") == translated)
    }

    @Test func discoversCompletePinnedSnapshotWithoutBranchRef() throws {
        let fm = FileManager.default
        let repo = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: repo) }
        let snapshot = repo.appendingPathComponent("snapshots/revision", isDirectory: true)
        try fm.createDirectory(at: snapshot, withIntermediateDirectories: true)
        for file in ["config.json", "tokenizer.json", "tokenizer_config.json"] {
            try Data().write(to: snapshot.appendingPathComponent(file))
        }
        #expect(TranscriptPolisher.cachedSnapshot(in: repo) == nil)
        try Data().write(to: snapshot.appendingPathComponent("model.safetensors"))
        #expect(TranscriptPolisher.cachedSnapshot(in: repo)?.resolvingSymlinksInPath().path == snapshot.resolvingSymlinksInPath().path)
    }
}
