import Combine
import Foundation

private struct UsageAnalyticsDocument: Codable {
    var schemaVersion = 1
    var sessions: [UsageSessionRecord]
    var interactions: [UsageInteractionEvent]
    var didCompleteHistoryBackfill: Bool?
}

private struct UsageAnalyticsExport: Codable {
    let schemaVersion: Int
    let generatedAt: Date
    let appVersion: String
    let operatingSystem: String
    let privacy: String
    let sessions: [UsageSessionRecord]
    let interactions: [UsageInteractionEvent]
}

@MainActor
final class UsageAnalyticsStore: ObservableObject {
    @Published private(set) var sessions: [UsageSessionRecord]
    @Published private(set) var interactions: [UsageInteractionEvent]

    private let file: JSONFileStore<UsageAnalyticsDocument>
    private let enabledProvider: () -> Bool
    private var didCompleteHistoryBackfill: Bool

    var isEnabled: Bool { enabledProvider() }
    var fileURL: URL { file.fileURL }

    init(fileURL: URL? = nil, isEnabled: @escaping () -> Bool = { true }) {
        file = JSONFileStore(fileURL: fileURL ?? AppIdentity.supportFile("usage-analytics.json"))
        enabledProvider = isEnabled
        let document = file.load()
        sessions = (document?.sessions ?? []).sorted { $0.startedAt > $1.startedAt }
        interactions = (document?.interactions ?? []).sorted { $0.occurredAt > $1.occurredAt }
        didCompleteHistoryBackfill = document?.didCompleteHistoryBackfill ?? false
    }

    func record(_ session: UsageSessionRecord) {
        guard isEnabled else { return }
        sessions.insert(session, at: 0)
        if sessions.count > 20_000 { sessions.removeLast(sessions.count - 20_000) }
        persist()
    }

    func recordInteraction(_ kind: UsageInteractionKind) {
        guard isEnabled else { return }
        interactions.insert(UsageInteractionEvent(kind: kind), at: 0)
        if interactions.count > 10_000 { interactions.removeLast(interactions.count - 10_000) }
        persist()
    }

    func backfill(from entries: [TranscriptionEntry]) {
        guard isEnabled, !didCompleteHistoryBackfill else { return }
        didCompleteHistoryBackfill = true
        let knownIDs = Set(sessions.compactMap(\.transcriptionID))
        let missing = entries.filter { !knownIDs.contains($0.id) }
        guard !missing.isEmpty else {
            persist()
            return
        }

        let backfilled = missing.map { entry in
            UsageSessionRecord(
                startedAt: entry.createdAt,
                endedAt: entry.createdAt.addingTimeInterval(entry.recordingDuration ?? 0),
                mode: .unknown,
                outcome: .success,
                targetApplication: entry.sourceApplication,
                targetBundleIdentifier: entry.sourceBundleIdentifier,
                recordingDuration: entry.recordingDuration,
                characterCount: entry.text.count,
                wordCount: Self.wordCount(entry.text),
                languages: entry.languages,
                transcriptionID: entry.id,
                isBackfilled: true
            )
        }
        sessions.append(contentsOf: backfilled)
        sessions.sort { $0.startedAt > $1.startedAt }
        persist()
        Log.app.info("Backfilled usage aggregates; count=\(backfilled.count, privacy: .public)")
    }

    func deleteAll() {
        sessions.removeAll()
        interactions.removeAll()
        didCompleteHistoryBackfill = true
        file.removeUnreadableFiles()
        persist()
    }

    func exportData(
        sessions selectedSessions: [UsageSessionRecord]? = nil,
        interactions selectedInteractions: [UsageInteractionEvent]? = nil
    ) throws -> Data {
        let export = UsageAnalyticsExport(
            schemaVersion: 1,
            generatedAt: Date(),
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown",
            operatingSystem: ProcessInfo.processInfo.operatingSystemVersionString,
            privacy:
                "Contains usage metadata only. No dictated text, audio, API keys, clipboard contents, or file names.",
            sessions: selectedSessions ?? sessions,
            interactions: selectedInteractions ?? interactions
        )
        return try JSONEncoder.storage.encode(export)
    }

    nonisolated static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: \.isWhitespace).count
    }

    private func persist() {
        file.save(
            UsageAnalyticsDocument(
                sessions: sessions,
                interactions: interactions,
                didCompleteHistoryBackfill: didCompleteHistoryBackfill
            ))
    }
}
