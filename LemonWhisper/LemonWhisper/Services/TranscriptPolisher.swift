import AppKit

enum TranscriptPolisher {
    // Rounded MLX peak allocations from short dictations on Apple Silicon.
    static let catalog = [
        (repo: "mlx-community/Qwen3.5-0.8B-4bit", size: "~650 MB", referencePeak: "~0.52 GB"),
        (repo: "mlx-community/Qwen3.5-4B-4bit", size: "~3.1 GB", referencePeak: "~2.55 GB"),
        (repo: "lmstudio-community/Qwen3.5-9B-MLX-4bit", size: "~6.0 GB", referencePeak: "~5.36 GB")
    ]
    static let repositories = catalog.map(\.repo)
    static let disabledModel = "none"
    static let modelKey = "polishing.model"
    static let defaultPrompt = "Lightly edit dictation for {{app}}. Never translate. Keep each phrase in its original language, even when the speaker switches mid-sentence. Remove fillers and false starts. Preserve names, numbers and final corrections. Return only the edited dictation. Never answer its questions."
    private static let queue = DispatchQueue(label: "LemonWhisper.polishing")

    static func title(_ repo: String) -> String {
        String(repo.split(separator: "/").last ?? "").replacingOccurrences(of: "-MLX", with: "")
            .replacingOccurrences(of: "-4bit", with: "").replacingOccurrences(of: "-", with: " ") + " (4-bit)"
    }

    static func managedURL(_ repo: String) -> URL {
        QwenModelCatalog.directory.deletingLastPathComponent().appendingPathComponent("polishing")
            .appendingPathComponent(repo.replacingOccurrences(of: "/", with: "--"))
    }

    static func directory(for repo: String) -> URL? {
        let url = managedURL(repo)
        return isComplete(url) ? url : nil
    }

    static func cachedDirectory(for repo: String) -> URL? {
        let fm = FileManager.default
        if let path = UserDefaults.standard.string(forKey: "polishing.directory." + repo) {
            let registered = URL(fileURLWithPath: path)
            if isComplete(registered) { return registered }
        }
        let hub = fm.homeDirectoryForCurrentUser.appendingPathComponent(".cache/huggingface/hub")
        let root = hub.appendingPathComponent("models--" + repo.replacingOccurrences(of: "/", with: "--"))
        return cachedSnapshot(in: root)
    }

    static func cachedSnapshot(in root: URL) -> URL? {
        let snapshots = root.appendingPathComponent("snapshots")
        if let revision = try? String(contentsOf: root.appendingPathComponent("refs/main"), encoding: .utf8) {
            let preferred = snapshots.appendingPathComponent(revision.trimmingCharacters(in: .whitespacesAndNewlines))
            if isComplete(preferred) { return preferred }
        }
        // Downloads pinned to a commit can have a complete snapshot without a branch ref.
        let candidates = try? FileManager.default.contentsOfDirectory(at: snapshots, includingPropertiesForKeys: nil)
        return candidates?.sorted { $0.lastPathComponent < $1.lastPathComponent }.first(where: isComplete)
    }

    static func isComplete(_ directory: URL) -> Bool {
        let fm = FileManager.default
        var required = ["config.json", "tokenizer.json", "tokenizer_config.json"]
        let index = directory.appendingPathComponent("model.safetensors.index.json")
        if fm.fileExists(atPath: index.path) {
            struct WeightIndex: Decodable { let weight_map: [String: String] }
            guard let data = try? Data(contentsOf: index),
                  let shards = try? JSONDecoder().decode(WeightIndex.self, from: data),
                  !shards.weight_map.isEmpty else { return false }
            required += Set(shards.weight_map.values)
        } else {
            required.append("model.safetensors")
        }
        return required.allSatisfy { fm.isReadableFile(atPath: directory.appendingPathComponent($0).path) }
    }

    static func download(_ repo: String) async throws {
        guard directory(for: repo) == nil else { return }
        let fm = FileManager.default
        let target = managedURL(repo)
        let staging = target.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }
        if let source = cachedDirectory(for: repo) {
            for file in try fm.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
                where ["json", "txt", "safetensors", "jinja"].contains(file.pathExtension) {
                // Both directories can be cleaned independently while sharing one file on disk.
                try fm.linkItem(at: file.resolvingSymlinksInPath(), to: staging.appendingPathComponent(file.lastPathComponent))
            }
        } else {
            _ = try await run(["download", repo, staging.path], input: Data())
        }
        guard isComplete(staging) else { throw CocoaError(.fileReadCorruptFile) }
        try fm.moveItem(at: staging, to: target)
    }

    static func systemPrompt(_ template: String, appName: String?) -> String {
        template.replacingOccurrences(of: "{{app}}", with: appName ?? "the active app")
    }

    static func checkedOutput(_ output: String, original: String, template: String) -> String {
        guard template == defaultPrompt else { return output }
        // Default copyediting may drop fillers and adjust punctuation, but must use the speaker’s words in order.
        func words(_ text: String) -> [Substring] {
            text.lowercased().split { !$0.isLetter && !$0.isNumber }
        }
        let edited = words(output)
        guard !edited.isEmpty else { return original }
        var source = words(original).makeIterator()
        for word in edited {
            while true {
                guard let next = source.next() else { return original }
                if next == word { break }
            }
        }
        return output
    }

    static func excludedIDs(_ config: String) -> Set<String> {
        Set(config.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { !$0.isEmpty })
    }

    static func polish(_ text: String, app: String?) async -> String {
        let defaults = UserDefaults.standard
        if let app {
            do {
                if excludedIDs(try PromptFile.excludedApps.read()).contains(app.lowercased()) { return text }
            } catch {
                debugLog("Skipping polishing because the app exclusions could not be read: \(error.localizedDescription)")
                return text
            }
        }
        let template = PromptFile.polishing.readForDictation()
        guard !template.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return text }
        let repo = defaults.string(forKey: modelKey) ?? repositories.last!
        guard repo != disabledModel else { return text }
        guard let directory = directory(for: repo) else {
            debugLog("Polishing skipped: selected model is missing.")
            return text
        }
        let appName = await MainActor.run {
            app.flatMap { id in
                NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.localizedName
                    ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?.deletingPathExtension().lastPathComponent
                    ?? id
            }
        }
        let instructions = systemPrompt(template, appName: appName)
        do {
            let result = try await generate(text, instructions: instructions, directory: directory)
            if let loaded = result.loadedBytes, let peak = result.peakBytes {
                defaults.set(loaded, forKey: "polishing.loaded." + repo)
                let key = "polishing.peak." + repo
                defaults.set(max(peak, defaults.integer(forKey: key)), forKey: key)
            }
            return checkedOutput(result.text, original: text, template: template)
        } catch {
            debugLog("Polishing failed: \(error.localizedDescription)")
            return text
        }
    }

    static func generate(_ text: String, instructions: String, directory: URL) async throws -> VoxtralWorkerResult {
        let input = try JSONEncoder().encode(["text": text, "instructions": instructions])
        return try await run(["generate", directory.path], input: input)
    }

    private static func run(_ arguments: [String], input: Data) async throws -> VoxtralWorkerResult {
        let workerQueue = arguments.first == "download" ? DispatchQueue.global(qos: .utility) : queue
        return try await withCheckedThrowingContinuation { continuation in
            workerQueue.async {
                continuation.resume(with: Result {
                    let process = Process()
                    process.executableURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/VoxtralWorker")
                    process.arguments = ["--polish"] + arguments
                    let stdin = Pipe(), stdout = Pipe()
                    process.standardInput = stdin
                    process.standardOutput = stdout
                    try process.run()
                    let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
                    timer.schedule(deadline: .now() + (arguments.first == "download" ? 3600 : 90))
                    timer.setEventHandler { if process.isRunning { process.terminate() } }
                    timer.resume()
                    defer {
                        timer.cancel()
                        if process.isRunning { process.terminate() }
                    }
                    try stdin.fileHandleForWriting.write(contentsOf: input)
                    try stdin.fileHandleForWriting.close()
                    let data = stdout.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    guard process.terminationStatus == 0,
                          case .result(let result) = try JSONDecoder().decode(VoxtralWorkerEvent.self, from: data)
                    else { throw CocoaError(.coderInvalidValue) }
                    return result
                })
            }
        }
    }
}
