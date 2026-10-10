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

    let fileURL: URL

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? Self.defaultFileURL
        if fileURL == nil && Self.shouldMigrateLegacyHistory {
            Self.migrateLegacyHistoryIfNeeded(to: self.fileURL)
        }
        entries = Self.load(from: self.fileURL)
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
              entries[index].inputMode == .promptInput else { return }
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
              entries[index].text != cleanText else { return }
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
        guard !entries.isEmpty else { return }
        entries.removeAll()
        persist()
    }

    private func persist() {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try encoder.encode(entries).write(to: fileURL, options: [.atomic])
            Log.app.info("Transcription history saved; count=\(self.entries.count, privacy: .public)")
        } catch {
            Log.app.error("Could not save transcription history: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static func load(from fileURL: URL) -> [TranscriptionEntry] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode([TranscriptionEntry].self, from: data)
                .sorted { $0.createdAt > $1.createdAt }
        } catch {
            Log.app.error("Could not load transcription history: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    private static var defaultFileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base
            .appendingPathComponent(applicationSupportDirectoryName, isDirectory: true)
            .appendingPathComponent("transcriptions.json")
    }

    private static var applicationSupportDirectoryName: String {
        Bundle.main.object(forInfoDictionaryKey: "AlphaApplicationSupportDirectory") as? String
            ?? "Alpha Voice Input"
    }

    private static var shouldMigrateLegacyHistory: Bool {
        applicationSupportDirectoryName == "Alpha Voice Input"
    }

    private static func migrateLegacyHistoryIfNeeded(to newURL: URL) {
        let manager = FileManager.default
        guard !manager.fileExists(atPath: newURL.path) else { return }
        let base = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let legacyURL = base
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
