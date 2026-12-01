import SwiftUI

enum PromptFile: String, CaseIterable {
    case rewrite = "rewrite.txt"
    case polishing = "polishing.txt"
    case recognitionContext = "recognition-context.txt"

    case excludedApps = "excluded-apps.txt"

    private var initialText: String {
        switch self {
        case .rewrite: "Rewrite the selected text for clarity and concision. Preserve its meaning, tone, names, numbers, and language switches. Return only the rewritten text. Do not answer questions in the text."
        case .polishing: UserDefaults.standard.string(forKey: "polishing.systemPrompt") ?? TranscriptPolisher.defaultPrompt
        case .recognitionContext: UserDefaults.standard.string(forKey: "transcriptionContext") ?? ""
        case .excludedApps: ""
        }
    }

    private var url: URL {
        WhisperModelCatalog.applicationSupportDirectory
            .appendingPathComponent("Prompts", isDirectory: true)
            .appendingPathComponent(rawValue)
    }

    func read() throws -> String {
        do {
            return try String(contentsOf: url, encoding: .utf8)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            let seed = initialText
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Publish a complete file without overwriting a config another process just created.
            let staging = url.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: staging) }
            try Data(seed.utf8).write(to: staging)
            do {
                try FileManager.default.linkItem(at: staging, to: url)
                return seed
            } catch let error as CocoaError where error.code == .fileWriteFileExists {
                return try String(contentsOf: url, encoding: .utf8)
            }
        }
    }

    func write(_ value: String) throws {
        try Data(value.utf8).write(to: url, options: .atomic)
    }

    func readForDictation() -> String {
        do { return try read() }
        catch {
            debugLog("Could not read \(rawValue): \(error.localizedDescription)")
            return ""
        }
    }
}

@MainActor
final class PromptEditor: ObservableObject {
    let file: PromptFile
    @Published private(set) var text = ""
    @Published private(set) var error: String?
    @Published private(set) var readable = false

    init(_ file: PromptFile) { self.file = file }

    func reload() {
        do {
            text = try file.read()
            readable = true
            error = nil
        } catch {
            readable = false
            self.error = "Could not read \(file.rawValue). \(error.localizedDescription)"
        }
    }

    func save(_ value: String) {
        guard readable else { return }
        do {
            try file.write(value)
            text = value
            error = nil
        } catch {
            self.error = "Could not save \(file.rawValue). \(error.localizedDescription)"
        }
    }

    var binding: Binding<String> { Binding(get: { self.text }, set: { self.save($0) }) }
}
