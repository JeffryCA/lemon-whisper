import Foundation
import HuggingFace
import MLXHuggingFace
import MLX
import MLXLLM
import MLXLMCommon
import Tokenizers

enum PolishingWorker {
    static func run(writer: ProtocolWriter) async throws {
        let args = Array(CommandLine.arguments.dropFirst(2))
        guard args.count == (args.first == "download" ? 3 : 2) else { throw CocoaError(.validationMissingMandatoryProperty) }
        var loadedBytes: Int?
        var peakBytes: Int?
        let output: String
        if args[0] == "download" {
            guard let repo = Repo.ID(rawValue: args[1]) else { throw CocoaError(.fileReadInvalidFileName) }
            let directory = URL(fileURLWithPath: args[2], isDirectory: true)
            let client = HubClient(cache: nil)
            let entries = try await client.listFiles(in: repo, recursive: false)
            for entry in entries where entry.type == .file {
                let filename = entry.path
                guard filename == (filename as NSString).lastPathComponent,
                      ["json", "safetensors", "jinja", "txt"].contains((filename as NSString).pathExtension)
                else { continue }
                _ = try await client.downloadFile(entry, from: repo, to: directory.appendingPathComponent(filename))
            }
            output = directory.path
        } else {
            struct Input: Decodable { let text: String; let instructions: String }
            let input = try JSONDecoder().decode(Input.self, from: FileHandle.standardInput.readDataToEndOfFile())
            let model = try await LLMModelFactory.shared.loadContainer(from: URL(fileURLWithPath: args[1]), using: #huggingFaceTokenizerLoader())
            loadedBytes = Memory.activeMemory
            let session = ChatSession(model, instructions: input.instructions,
                                      generateParameters: .init(maxTokens: min(8192, max(128, input.text.utf8.count + 64)), temperature: 0),
                                      additionalContext: ["enable_thinking": false])
            var text = ""
            var complete = false
            for try await event in session.streamDetails(to: input.text) {
                if case .chunk(let chunk) = event { text += chunk }
                if case .info(let info) = event { complete = info.stopReason == .stop }
            }
            peakBytes = Memory.peakMemory
            output = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard complete, !output.isEmpty else { throw CocoaError(.coderInvalidValue) }
        }
        writer.send(.result(.init(requestID: UUID(), text: output, loadedBytes: loadedBytes, peakBytes: peakBytes)))
    }
}
