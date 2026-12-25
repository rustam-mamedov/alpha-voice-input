import Foundation

/// Collects the measurements of one recording while it runs. It counts the text but never keeps it.
struct UsageSession {
    let startedAt = Date()
    let mode: UsageRecordingMode
    let targetApplication: String?
    let targetBundleIdentifier: String?
    let languageMode: String
    let mediaPauseEnabled: Bool

    var smartCleanupEnabled: Bool
    var mediaWasPaused = false
    var recordingDuration: TimeInterval?
    var transcriptionDuration: TimeInterval?
    var insertionDuration: TimeInterval?
    var languages: [String] = []
    var transcriptionID: UUID?
    private var characterCount: Int?
    private var wordCount: Int?

    init(
        mode: UsageRecordingMode, targetApplication: String?, targetBundleIdentifier: String?,
        configuration: DictationConfiguration, mediaPauseEnabled: Bool
    ) {
        self.mode = mode
        self.targetApplication = targetApplication
        self.targetBundleIdentifier = targetBundleIdentifier
        languageMode = configuration.languageMode.rawValue
        smartCleanupEnabled = configuration.smartCleanup
        self.mediaPauseEnabled = mediaPauseEnabled
    }

    mutating func count(_ text: String) {
        characterCount = text.count
        wordCount = UsageAnalyticsStore.wordCount(text)
    }

    func ended(
        as outcome: UsageOutcome, because reason: UsageCancellationReason? = nil, at endedAt: Date = Date()
    ) -> UsageSessionRecord {
        UsageSessionRecord(
            startedAt: startedAt,
            endedAt: endedAt,
            mode: mode,
            outcome: outcome,
            cancellationReason: reason,
            targetApplication: targetApplication,
            targetBundleIdentifier: targetBundleIdentifier,
            recordingDuration: recordingDuration,
            transcriptionDuration: transcriptionDuration,
            insertionDuration: insertionDuration,
            totalDuration: endedAt.timeIntervalSince(startedAt),
            characterCount: characterCount,
            wordCount: wordCount,
            languages: languages,
            languageMode: languageMode,
            smartCleanupEnabled: smartCleanupEnabled,
            mediaPauseEnabled: mediaPauseEnabled,
            mediaWasPaused: mediaWasPaused,
            transcriptionID: transcriptionID
        )
    }
}
