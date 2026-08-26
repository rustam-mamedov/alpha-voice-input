import Combine
import Foundation

enum UsageRecordingMode: String, Codable, CaseIterable, Sendable {
    case pushToTalk
    case handsFree
    case unknown

    var title: String {
        switch self {
        case .pushToTalk: return "Push to talk"
        case .handsFree: return "Hands-free"
        case .unknown: return "Unknown"
        }
    }
}

enum UsageOutcome: String, Codable, CaseIterable, Sendable {
    case success
    case cancelled
    case noSpeech
    case setupRequired
    case recordingFailed
    case transcriptionFailed
    case insertionFailed

    var title: String {
        switch self {
        case .success: return "Successful"
        case .cancelled: return "Cancelled"
        case .noSpeech: return "No speech"
        case .setupRequired: return "Setup required"
        case .recordingFailed: return "Recording failed"
        case .transcriptionFailed: return "Transcription failed"
        case .insertionFailed: return "Insertion failed"
        }
    }
}

enum UsageCancellationReason: String, Codable, Sendable {
    case escape
    case shortcutToggle
    case enterDuringStartup
    case startupCancelled
    case applicationTerminated
}

enum UsageInteractionKind: String, Codable, CaseIterable, Sendable {
    case settingsOpened
    case historyOpened
    case historyCopied
    case historyEdited
    case historyDeleted
    case onboardingOpened
    case insightsOpened
    case insightsReportCopied
    case analyticsExported

    var title: String {
        switch self {
        case .settingsOpened: return "Settings opened"
        case .historyOpened: return "History opened"
        case .historyCopied: return "History item copied"
        case .historyEdited: return "History item edited"
        case .historyDeleted: return "History item deleted"
        case .onboardingOpened: return "Getting Started opened"
        case .insightsOpened: return "Usage Insights opened"
        case .insightsReportCopied: return "Insights report copied"
        case .analyticsExported: return "Analytics exported"
        }
    }
}

struct UsageSessionRecord: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let startedAt: Date
    let endedAt: Date
    let mode: UsageRecordingMode
    let outcome: UsageOutcome
    let cancellationReason: UsageCancellationReason?
    let targetApplication: String?
    let targetBundleIdentifier: String?
    let recordingDuration: TimeInterval?
    let transcriptionDuration: TimeInterval?
    let insertionDuration: TimeInterval?
    let totalDuration: TimeInterval?
    let characterCount: Int?
    let wordCount: Int?
    let languages: [String]
    let languageMode: String
    let smartCleanupEnabled: Bool
    let mediaPauseEnabled: Bool
    let mediaWasPaused: Bool
    let transcriptionID: UUID?
    let isBackfilled: Bool

    init(
        id: UUID = UUID(),
        startedAt: Date,
        endedAt: Date = Date(),
        mode: UsageRecordingMode,
        outcome: UsageOutcome,
        cancellationReason: UsageCancellationReason? = nil,
        targetApplication: String? = nil,
        targetBundleIdentifier: String? = nil,
        recordingDuration: TimeInterval? = nil,
        transcriptionDuration: TimeInterval? = nil,
        insertionDuration: TimeInterval? = nil,
        totalDuration: TimeInterval? = nil,
        characterCount: Int? = nil,
        wordCount: Int? = nil,
        languages: [String] = [],
        languageMode: String = "unknown",
        smartCleanupEnabled: Bool = false,
        mediaPauseEnabled: Bool = false,
        mediaWasPaused: Bool = false,
        transcriptionID: UUID? = nil,
        isBackfilled: Bool = false
    ) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.mode = mode
        self.outcome = outcome
        self.cancellationReason = cancellationReason
        self.targetApplication = targetApplication
        self.targetBundleIdentifier = targetBundleIdentifier
        self.recordingDuration = recordingDuration
        self.transcriptionDuration = transcriptionDuration
        self.insertionDuration = insertionDuration
        self.totalDuration = totalDuration
        self.characterCount = characterCount
        self.wordCount = wordCount
        self.languages = Array(Set(languages)).sorted()
        self.languageMode = languageMode
        self.smartCleanupEnabled = smartCleanupEnabled
        self.mediaPauseEnabled = mediaPauseEnabled
        self.mediaWasPaused = mediaWasPaused
        self.transcriptionID = transcriptionID
        self.isBackfilled = isBackfilled
    }
}

struct UsageInteractionEvent: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let occurredAt: Date
    let kind: UsageInteractionKind

    init(id: UUID = UUID(), occurredAt: Date = Date(), kind: UsageInteractionKind) {
        self.id = id
        self.occurredAt = occurredAt
        self.kind = kind
    }
}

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

struct UsageProductRecommendation: Identifiable, Equatable {
    let id: String
    let title: String
    let detail: String
    let systemImage: String
}

struct UsageInsightsSnapshot {
    let sessions: [UsageSessionRecord]
    let interactions: [UsageInteractionEvent]

    var successfulDictations: Int { sessions.filter { $0.outcome == .success }.count }
    var instrumentedSessions: [UsageSessionRecord] { sessions.filter { !$0.isBackfilled } }
    var activeDays: Int {
        Set(sessions.map { Calendar.current.startOfDay(for: $0.startedAt) }).count
    }
    var successRate: Double? {
        guard !instrumentedSessions.isEmpty else { return nil }
        return Double(instrumentedSessions.filter { $0.outcome == .success }.count)
            / Double(instrumentedSessions.count)
    }
    var totalCharacters: Int { sessions.compactMap(\.characterCount).reduce(0, +) }
    var totalWords: Int { sessions.compactMap(\.wordCount).reduce(0, +) }
    var estimatedTypingMinutesSaved: Double { Double(totalCharacters) / 200.0 }
    var medianRecordingDuration: TimeInterval? { Self.median(sessions.compactMap(\.recordingDuration)) }
    var medianTotalLatency: TimeInterval? {
        Self.median(instrumentedSessions.filter { $0.outcome == .success }.compactMap(\.totalDuration))
    }
    var handsFreeShare: Double? {
        let known = instrumentedSessions.filter { $0.mode != .unknown }
        guard !known.isEmpty else { return nil }
        return Double(known.filter { $0.mode == .handsFree }.count) / Double(known.count)
    }
    var topApplications: [(name: String, count: Int)] {
        var counts: [String: Int] = [:]
        for session in sessions {
            guard let application = session.targetApplication else { continue }
            counts[application, default: 0] += 1
        }
        var values: [(name: String, count: Int)] = counts.map { key, value in
            (name: key, count: value)
        }
        values.sort { left, right in
            if left.count == right.count { return left.name < right.name }
            return left.count > right.count
        }
        return Array(values.prefix(5))
    }
    var outcomeCounts: [(outcome: UsageOutcome, count: Int)] {
        var counts: [UsageOutcome: Int] = [:]
        for session in instrumentedSessions {
            counts[session.outcome, default: 0] += 1
        }
        var values: [(outcome: UsageOutcome, count: Int)] = []
        for outcome in UsageOutcome.allCases {
            if let count = counts[outcome], count > 0 {
                values.append((outcome: outcome, count: count))
            }
        }
        return values
    }
    var interactionCounts: [(kind: UsageInteractionKind, count: Int)] {
        var counts: [UsageInteractionKind: Int] = [:]
        for interaction in interactions {
            counts[interaction.kind, default: 0] += 1
        }
        var values: [(kind: UsageInteractionKind, count: Int)] = []
        for kind in UsageInteractionKind.allCases {
            if let count = counts[kind], count > 0 {
                values.append((kind: kind, count: count))
            }
        }
        return values
    }

    var recommendations: [UsageProductRecommendation] {
        let attempts = instrumentedSessions.count
        guard attempts >= 10 else {
            return [UsageProductRecommendation(
                id: "baseline",
                title: "Building your baseline",
                detail: "After \(max(10 - attempts, 0)) more tracked dictations, Alpha can make evidence-based feature suggestions.",
                systemImage: "chart.xyaxis.line"
            )]
        }

        var result: [UsageProductRecommendation] = []
        let noSpeechRate = Double(instrumentedSessions.filter { $0.outcome == .noSpeech }.count) / Double(attempts)
        let insertionFailures = instrumentedSessions.filter { $0.outcome == .insertionFailed }
        let insertionFailureRate = Double(insertionFailures.count) / Double(attempts)

        if noSpeechRate >= 0.12 {
            result.append(UsageProductRecommendation(
                id: "no-speech",
                title: "Make recording startup more forgiving",
                detail: "A noticeable share of sessions ends with no speech. A short pre-roll buffer or clearer live mic feedback may reduce retries.",
                systemImage: "waveform.badge.exclamationmark"
            ))
        }
        if insertionFailureRate >= 0.08 {
            var applicationCounts: [String: Int] = [:]
            for failure in insertionFailures {
                if let application = failure.targetApplication {
                    applicationCounts[application, default: 0] += 1
                }
            }
            let app = applicationCounts.max { $0.value < $1.value }?.key
            result.append(UsageProductRecommendation(
                id: "insertion",
                title: "Strengthen app-specific text insertion",
                detail: app.map { "Most insertion friction appears around \($0). A dedicated adapter is worth testing." }
                    ?? "Insertion failures are frequent enough to justify a more resilient fallback path.",
                systemImage: "text.cursor"
            ))
        }
        if let share = handsFreeShare, share >= 0.35,
           let duration = medianRecordingDuration, duration >= 15 {
            result.append(UsageProductRecommendation(
                id: "hands-free",
                title: "Add intelligent hands-free finishing",
                detail: "Hands-free is used often for longer messages. Optional silence-to-finish or a spoken finish command could remove the final key press.",
                systemImage: "hands.sparkles.fill"
            ))
        }
        if let latency = medianTotalLatency, latency >= 4 {
            let formattedLatency = String(format: "%.1f", latency)
            result.append(UsageProductRecommendation(
                id: "latency",
                title: "Optimize time to inserted text",
                detail: "Median end-to-end latency is \(formattedLatency)s. Streaming upload or earlier processing could make the interaction feel more immediate.",
                systemImage: "speedometer"
            ))
        }
        if let top = topApplications.first,
           successfulDictations > 0,
           Double(top.count) / Double(successfulDictations) >= 0.55 {
            result.append(UsageProductRecommendation(
                id: "top-app",
                title: "Tune the experience for \(top.name)",
                detail: "More than half of successful dictations land there. Context-aware formatting or app-specific actions could create outsized value.",
                systemImage: "app.badge.checkmark"
            ))
        }

        if result.isEmpty {
            result.append(UsageProductRecommendation(
                id: "healthy",
                title: "The core workflow looks healthy",
                detail: "No strong friction signal has emerged yet. Keep collecting data before adding complexity.",
                systemImage: "checkmark.seal.fill"
            ))
        }
        return Array(result.prefix(3))
    }

    private static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        if sorted.count.isMultiple(of: 2) {
            return (sorted[middle - 1] + sorted[middle]) / 2
        }
        return sorted[middle]
    }
}

@MainActor
final class UsageAnalyticsStore: ObservableObject {
    @Published private(set) var sessions: [UsageSessionRecord]
    @Published private(set) var interactions: [UsageInteractionEvent]

    let fileURL: URL
    private let enabledProvider: () -> Bool
    private var didCompleteHistoryBackfill: Bool

    var isEnabled: Bool { enabledProvider() }

    init(fileURL: URL? = nil, isEnabled: @escaping () -> Bool = { true }) {
        self.fileURL = fileURL ?? Self.defaultFileURL
        enabledProvider = isEnabled
        let document = Self.load(from: self.fileURL)
        sessions = document.sessions.sorted { $0.startedAt > $1.startedAt }
        interactions = document.interactions.sorted { $0.occurredAt > $1.occurredAt }
        didCompleteHistoryBackfill = document.didCompleteHistoryBackfill ?? false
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
            privacy: "Contains usage metadata only. No dictated text, audio, API keys, clipboard contents, or file names.",
            sessions: selectedSessions ?? sessions,
            interactions: selectedInteractions ?? interactions
        )
        return try Self.encoder.encode(export)
    }

    func markdownReport(
        sessions selectedSessions: [UsageSessionRecord],
        interactions selectedInteractions: [UsageInteractionEvent]
    ) -> String {
        let snapshot = UsageInsightsSnapshot(sessions: selectedSessions, interactions: selectedInteractions)
        let successRate: String
        if let value = snapshot.successRate {
            successRate = "\(Int((value * 100).rounded()))%"
        } else {
            successRate = "collecting"
        }
        let medianLatency: String
        if let value = snapshot.medianTotalLatency {
            medianLatency = "\(String(format: "%.1f", value))s"
        } else {
            medianLatency = "collecting"
        }
        let apps = snapshot.topApplications.map { "- \($0.name): \($0.count)" }.joined(separator: "\n")
        let outcomes = snapshot.outcomeCounts.map { "- \($0.outcome.title): \($0.count)" }.joined(separator: "\n")
        let interactions = snapshot.interactionCounts.map { "- \($0.kind.title): \($0.count)" }.joined(separator: "\n")
        let recommendations = snapshot.recommendations.map { "- **\($0.title):** \($0.detail)" }.joined(separator: "\n")

        return """
        # Alpha Voice Input — Usage Report

        Generated: \(Date().formatted(date: .abbreviated, time: .shortened))

        Privacy: this report contains no dictated text, audio, API key, clipboard contents, or file names.

        ## Core metrics
        - Successful dictations: \(snapshot.successfulDictations)
        - Active days: \(snapshot.activeDays)
        - Instrumented sessions: \(snapshot.instrumentedSessions.count)
        - Success rate: \(successRate)
        - Words dictated: \(snapshot.totalWords)
        - Estimated typing time saved: \(Int(snapshot.estimatedTypingMinutesSaved.rounded())) min (assumes 200 characters/minute)
        - Median end-to-end latency: \(medianLatency)

        ## Top destination apps
        \(apps.isEmpty ? "- Collecting" : apps)

        ## Outcomes
        \(outcomes.isEmpty ? "- Collecting" : outcomes)

        ## Feature usage
        \(interactions.isEmpty ? "- Collecting" : interactions)

        ## Product hypotheses
        \(recommendations)

        ## Measurement caveat
        Historical transcription entries are backfilled only into volume, destination, language, and length metrics. Success rate and latency use newly instrumented sessions only.
        """
    }

    static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: \.isWhitespace).count
    }

    private func persist() {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let document = UsageAnalyticsDocument(
                sessions: sessions,
                interactions: interactions,
                didCompleteHistoryBackfill: didCompleteHistoryBackfill
            )
            try Self.encoder.encode(document).write(to: fileURL, options: [.atomic])
        } catch {
            Log.app.error("Could not save usage analytics: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static func load(from fileURL: URL) -> UsageAnalyticsDocument {
        guard let data = try? Data(contentsOf: fileURL) else {
            return UsageAnalyticsDocument(
                sessions: [],
                interactions: [],
                didCompleteHistoryBackfill: false
            )
        }
        do {
            return try decoder.decode(UsageAnalyticsDocument.self, from: data)
        } catch {
            Log.app.error("Could not load usage analytics: \(error.localizedDescription, privacy: .public)")
            return UsageAnalyticsDocument(
                sessions: [],
                interactions: [],
                didCompleteHistoryBackfill: false
            )
        }
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    private static var defaultFileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let directory = Bundle.main.object(forInfoDictionaryKey: "AlphaApplicationSupportDirectory") as? String
            ?? "Alpha Voice Input"
        return base
            .appendingPathComponent(directory, isDirectory: true)
            .appendingPathComponent("usage-analytics.json")
    }
}
