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
    /// No longer recorded. Kept so that files written by earlier versions can still be read.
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
