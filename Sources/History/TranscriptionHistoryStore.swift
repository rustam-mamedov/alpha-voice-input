import AppKit
import Combine
import Foundation

struct TranscriptionEntry: Codable, Identifiable, Equatable {
    let id: UUID
    let createdAt: Date
    var updatedAt: Date?
    var text: String
    let languages: [String]
    let sourceApplication: String?
    let sourceBundleIdentifier: String?
    let recordingDuration: TimeInterval?
    private let recordedInputMode: InputMode?
    let originalTranscription: String?
    var polishingFailed: Bool?

    var inputMode: InputMode { recordedInputMode ?? .dictation }

    init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        updatedAt: Date? = nil,
        text: String,
        languages: [String] = [],
        sourceApplication: String? = nil,
        sourceBundleIdentifier: String? = nil,
        recordingDuration: TimeInterval? = nil,
        inputMode: InputMode = .dictation,
        originalTranscription: String? = nil,
        polishingFailed: Bool? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.text = text
        self.languages = languages
        self.sourceApplication = sourceApplication
        self.sourceBundleIdentifier = sourceBundleIdentifier
        self.recordingDuration = recordingDuration
        self.recordedInputMode = inputMode
        self.originalTranscription = originalTranscription
        self.polishingFailed = polishingFailed
    }
}

@MainActor
final class TranscriptionHistoryStore: ObservableObject {
    @Published private(set) var entries: [TranscriptionEntry]
    /// A damaged history file was set aside and is still on disk.
    @Published private(set) var hasUnreadableFiles: Bool

    private let file: JSONFileStore<[TranscriptionEntry]>

    init(fileURL: URL? = nil) {
        let url = fileURL ?? AppIdentity.supportFile("transcriptions.json")
        if fileURL == nil && AppIdentity.supportDirectoryName == "Alpha Voice Input" {
            Self.migrateLegacyHistoryIfNeeded(to: url)
        }
        file = JSONFileStore(fileURL: url)
        entries = (file.load() ?? []).sorted { $0.createdAt > $1.createdAt }
        hasUnreadableFiles = !file.unreadableFiles.isEmpty
    }

    @discardableResult
    func add(
        text: String,
        languages: [String] = [],
        sourceApplication: String? = nil,
        sourceBundleIdentifier: String? = nil,
        recordingDuration: TimeInterval? = nil,
        inputMode: InputMode = .dictation,
        originalTranscription: String? = nil
    ) -> TranscriptionEntry? {
        let cleanText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanText.isEmpty else { return nil }
        let entry = TranscriptionEntry(
            text: cleanText,
            languages: Array(Set(languages)).sorted(),
            sourceApplication: sourceApplication,
            sourceBundleIdentifier: sourceBundleIdentifier,
            recordingDuration: recordingDuration,
            inputMode: inputMode,
            originalTranscription: originalTranscription
        )
        entries.insert(entry, at: 0)
        persist()
        return entry
    }

    func completePromptProcessing(id: UUID, text: String, polishingFailed: Bool) {
        guard let index = entries.firstIndex(where: { $0.id == id }),
            entries[index].inputMode == .promptInput
        else { return }
        // Keep any edit saved while the network request was running.
        if entries[index].updatedAt == nil {
            entries[index].text = text
        }
        entries[index].polishingFailed = polishingFailed
        persist()
    }

    func update(id: UUID, text: String) {
        let cleanText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanText.isEmpty,
            let index = entries.firstIndex(where: { $0.id == id }),
            entries[index].text != cleanText
        else { return }
        entries[index].text = cleanText
        entries[index].updatedAt = Date()
        persist()
    }

    func delete(id: UUID) {
        guard entries.contains(where: { $0.id == id }) else { return }
        entries.removeAll { $0.id == id }
        persist()
    }

    func deleteAll() {
        entries.removeAll()
        file.removeUnreadableFiles()
        hasUnreadableFiles = false
        persist()
    }

    func showUnreadableFilesInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting(file.unreadableFiles)
    }

    private func persist() {
        file.save(entries)
    }

    /// The app was called "OpenAI Voice Input" before version 1.0 and kept its history under that name.
    private static func migrateLegacyHistoryIfNeeded(to newURL: URL) {
        let manager = FileManager.default
        guard !manager.fileExists(atPath: newURL.path) else { return }
        let legacyURL = AppIdentity.applicationSupport
            .appendingPathComponent("OpenAI Voice Input", isDirectory: true)
            .appendingPathComponent("transcriptions.json")
        guard manager.fileExists(atPath: legacyURL.path) else { return }
        do {
            try manager.createDirectory(at: newURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try manager.copyItem(at: legacyURL, to: newURL)
            Log.app.info("Migrated transcription history to Alpha Voice Input")
        } catch {
            Log.app.error("Could not migrate transcription history: \(error.localizedDescription, privacy: .public)")
        }
    }
}
