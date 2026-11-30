import SwiftUI

@MainActor
final class PolishingModelStore: ObservableObject {
    static let shared = PolishingModelStore()
    @Published private(set) var installed = TranscriptPolisher.repositories.filter { TranscriptPolisher.directory(for: $0) != nil }
    @Published private(set) var busy = Set<String>()
    @Published private(set) var error: String?

    func importCachedModels() async {
        for repo in TranscriptPolisher.repositories.reversed() {
            let flag = "polishing.imported." + repo
            guard !UserDefaults.standard.bool(forKey: flag), TranscriptPolisher.cachedDirectory(for: repo) != nil else { continue }
            await download(repo)
            if installed.contains(repo) { UserDefaults.standard.set(true, forKey: flag) }
        }
    }

    func download(_ repo: String) async {
        guard busy.insert(repo).inserted else { return }
        defer { busy.remove(repo) }
        do {
            try await TranscriptPolisher.download(repo)
            refresh()
            let defaults = UserDefaults.standard
            let selected = defaults.string(forKey: TranscriptPolisher.modelKey) ?? TranscriptPolisher.repositories.last!
            if selected != TranscriptPolisher.disabledModel && !installed.contains(selected) {
                defaults.set(repo, forKey: TranscriptPolisher.modelKey)
            }
        } catch { self.error = error.localizedDescription }
    }

    func remove(_ repo: String) {
        do {
            try FileManager.default.removeItem(at: TranscriptPolisher.managedURL(repo))
            UserDefaults.standard.set(true, forKey: "polishing.imported." + repo)
            refresh()
            let defaults = UserDefaults.standard
            if (defaults.string(forKey: TranscriptPolisher.modelKey) ?? TranscriptPolisher.repositories.last!) == repo {
                defaults.set(installed.last ?? TranscriptPolisher.disabledModel, forKey: TranscriptPolisher.modelKey)
            }
        } catch { self.error = error.localizedDescription }
    }

    private func refresh() {
        installed = TranscriptPolisher.repositories.filter { TranscriptPolisher.directory(for: $0) != nil }
        error = nil
    }
}
