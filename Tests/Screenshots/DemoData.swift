import AppKit

@testable import AlphaVoiceInput

/// Invented content for the pictures in the README. Nothing here comes from a real dictation.
@MainActor
struct DemoData {
    let history: TranscriptionHistoryStore
    let analytics: UsageAnalyticsStore

    init(directory: URL) throws {
        let historyFile = directory.appendingPathComponent("transcriptions.json")
        try JSONEncoder.storage.encode(Self.entries()).write(to: historyFile)
        history = TranscriptionHistoryStore(fileURL: historyFile)

        analytics = UsageAnalyticsStore(fileURL: directory.appendingPathComponent("usage-analytics.json"))
        for session in Self.sessions() { analytics.record(session) }
        for interaction in [UsageInteractionKind.historyOpened, .historyCopied, .insightsOpened] {
            analytics.recordInteraction(interaction)
        }
    }

    private struct App {
        let name: String
        let bundleIdentifier: String
        let share: Double
    }

    private static let apps = [
        App(name: "Xcode", bundleIdentifier: "com.apple.dt.Xcode", share: 0.31),
        App(name: "Terminal", bundleIdentifier: "com.apple.Terminal", share: 0.27),
        App(name: "Safari", bundleIdentifier: "com.apple.Safari", share: 0.18),
        App(name: "Mail", bundleIdentifier: "com.apple.mail", share: 0.14),
        App(name: "Notes", bundleIdentifier: "com.apple.Notes", share: 0.10),
    ]

    private static func entries() -> [TranscriptionEntry] {
        func entry(
            _ minutesAgo: Double, _ app: Int, _ duration: TimeInterval, _ text: String, original: String? = nil
        ) -> TranscriptionEntry {
            TranscriptionEntry(
                createdAt: Date().addingTimeInterval(-minutesAgo * 60),
                text: text,
                languages: ["en"],
                sourceApplication: apps[app].name,
                sourceBundleIdentifier: apps[app].bundleIdentifier,
                recordingDuration: duration,
                inputMode: original == nil ? .dictation : .promptInput,
                originalTranscription: original,
                polishingFailed: original == nil ? nil : false
            )
        }
        return [
            entry(
                4, 1, 21.4,
                """
                Add retry with exponential backoff to the webhook sender.

                - Retry only on timeouts and 5xx responses, at most five times.
                - Keep the idempotency key the same for every attempt.
                - Add a test that simulates two failures followed by a success.

                Do not change the public API of `WebhookClient`.
                """,
                original: """
                    okay so in the webhook sender I want retries, like exponential backoff, but only for timeouts \
                    and five hundreds, max five tries, and keep the same idempotency key every time. Add a test \
                    where it fails twice and then works. And don't touch the public API of WebhookClient.
                    """
            ),
            entry(
                19, 0, 9.8,
                "The cache key must include the locale, otherwise the first request after a deploy decides the "
                    + "language for everyone."
            ),
            entry(
                47, 3, 16.2,
                "Hi Maya, the migration finished last night without errors. I'll keep the old table until Friday "
                    + "in case we need to compare numbers, then drop it."
            ),
            entry(
                96, 2, 7.1,
                "Can we split this pull request? The rename is easy to approve, the new scheduler needs more time."
            ),
            entry(
                178, 4, 12.6,
                "Ideas for the talk: start with the outage, show the graph, then explain why the queue was never "
                    + "the problem."
            ),
            entry(
                1_510, 1, 14.9,
                "Find every place where we parse dates by hand and replace it with the shared formatter. List the "
                    + "files you changed.",
                original: "find all the places where we parse dates manually and use the shared formatter instead, "
                    + "and then list which files you changed"
            ),
            entry(
                1_640, 0, 5.3,
                "This guard looks redundant, but it protects us from a second callback after cancellation."
            ),
            entry(
                2_905, 3, 18.7,
                "Thanks for the detailed report. I can reproduce it on macOS 14 with an external keyboard. A fix "
                    + "will be in the next build."
            ),
        ]
    }

    /// Four weeks of sessions from a fixed random sequence, so every run looks alike.
    private static func sessions() -> [UsageSessionRecord] {
        var random = SeededGenerator(state: 11)
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        var sessions: [UsageSessionRecord] = []

        for daysAgo in (1...27).reversed() {
            let day = calendar.date(byAdding: .day, value: -daysAgo, to: today)!
            let count =
                calendar.isDateInWeekend(day)
                ? Int.random(in: 0...1, using: &random)
                : Int.random(in: 7...16, using: &random)
            for _ in 0..<count {
                let start = day.addingTimeInterval(.random(in: 9 * 3_600...19 * 3_600, using: &random))
                sessions.append(session(startedAt: start, using: &random))
            }
        }
        return sessions.sorted { $0.startedAt < $1.startedAt }
    }

    private static func session(startedAt: Date, using random: inout SeededGenerator) -> UsageSessionRecord {
        var pick = Double.random(in: 0..<1, using: &random)
        let app =
            apps.first {
                pick -= $0.share
                return pick < 0
            } ?? apps[0]
        let recording = Double.random(in: 3...24, using: &random)
        let transcription = 0.6 + recording * 0.03 + .random(in: 0...0.5, using: &random)
        let words = Int(recording * .random(in: 2.0...2.6, using: &random))
        let roll = Double.random(in: 0..<1, using: &random)
        let outcome: UsageOutcome = roll < 0.05 ? .cancelled : roll < 0.065 ? .noSpeech : .success
        let succeeded = outcome == .success
        return UsageSessionRecord(
            startedAt: startedAt,
            endedAt: startedAt.addingTimeInterval(recording + transcription),
            mode: Double.random(in: 0..<1, using: &random) < 0.62 ? .handsFree : .pushToTalk,
            outcome: outcome,
            cancellationReason: outcome == .cancelled ? .escape : nil,
            targetApplication: app.name,
            targetBundleIdentifier: app.bundleIdentifier,
            recordingDuration: recording,
            transcriptionDuration: succeeded ? transcription : nil,
            insertionDuration: succeeded ? 0.05 : nil,
            totalDuration: succeeded ? recording + transcription + 0.05 : nil,
            characterCount: succeeded ? words * 6 : nil,
            wordCount: succeeded ? words : nil,
            languages: succeeded ? ["en"] : [],
            languageMode: "auto"
        )
    }
}

/// SplitMix64: small, repeatable and good enough for demo data.
private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
