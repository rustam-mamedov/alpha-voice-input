import Foundation

/// One plain-language pattern found in the local metrics.
struct UsageObservation: Identifiable, Equatable {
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
    /// Typing the same text at 200 characters a minute, minus the time spent speaking. A rough scale,
    /// not a measurement.
    var estimatedMinutesSaved: Double {
        let recorded = sessions.filter { $0.characterCount != nil }.compactMap(\.recordingDuration).reduce(0, +)
        return max(0, Double(totalCharacters) / 200 - recorded / 60)
    }
    var medianRecordingDuration: TimeInterval? { Self.median(sessions.compactMap(\.recordingDuration)) }
    /// Median time a successful dictation keeps the user waiting: everything from the shortcut to the
    /// inserted text except the recording itself.
    var medianProcessingTime: TimeInterval? {
        Self.median(
            instrumentedSessions.compactMap { session in
                guard session.outcome == .success,
                    let total = session.totalDuration,
                    let recording = session.recordingDuration
                else { return nil }
                return max(0, total - recording)
            })
    }
    var handsFreeShare: Double? {
        let known = instrumentedSessions.filter { $0.mode != .unknown }
        guard !known.isEmpty else { return nil }
        return Double(known.filter { $0.mode == .handsFree }.count) / Double(known.count)
    }
    var topApplications: [(name: String, count: Int)] {
        Array(Self.applicationCounts(in: sessions.filter { $0.outcome == .success }).prefix(5))
    }
    var outcomeCounts: [(outcome: UsageOutcome, count: Int)] {
        UsageOutcome.allCases.compactMap { outcome in
            let count = instrumentedSessions.filter { $0.outcome == outcome }.count
            return count > 0 ? (outcome, count) : nil
        }
    }
    var interactionCounts: [(kind: UsageInteractionKind, count: Int)] {
        UsageInteractionKind.allCases.compactMap { kind in
            let count = interactions.filter { $0.kind == kind }.count
            return count > 0 ? (kind, count) : nil
        }
    }

    /// Up to three patterns worth the user's attention, most important first.
    var observations: [UsageObservation] {
        let attempts = instrumentedSessions.count
        guard attempts >= Self.minimumAttemptsForObservations else {
            return [
                UsageObservation(
                    id: "baseline",
                    title: "Building your baseline",
                    detail:
                        "Patterns appear here after \(Self.minimumAttemptsForObservations - attempts) more tracked recordings.",
                    systemImage: "chart.xyaxis.line"
                )
            ]
        }

        func share(of outcome: UsageOutcome) -> Double {
            Double(instrumentedSessions.filter { $0.outcome == outcome }.count) / Double(attempts)
        }

        var result: [UsageObservation] = []
        if share(of: .noSpeech) >= 0.12 {
            result.append(
                UsageObservation(
                    id: "no-speech",
                    title: "Many recordings contain no speech",
                    detail:
                        "Check the input device in System Settings › Sound, and start speaking once the overlay says Listening.",
                    systemImage: "waveform.badge.exclamationmark"
                ))
        }
        if share(of: .insertionFailed) >= 0.08 {
            let failedApplications = Self.applicationCounts(
                in: instrumentedSessions.filter { $0.outcome == .insertionFailed }
            )
            let place = failedApplications.first.map { "Most of it was meant for \($0.name). " } ?? ""
            result.append(
                UsageObservation(
                    id: "insertion",
                    title: "Some text did not reach its app",
                    detail: place + "You can still copy it from Transcription History.",
                    systemImage: "text.cursor"
                ))
        }
        if let processingTime = medianProcessingTime, processingTime >= 4 {
            result.append(
                UsageObservation(
                    id: "processing-time",
                    title:
                        "Half of your dictations wait over \(String(format: "%.0f", processingTime.rounded(.down))) seconds",
                    detail: "Long recordings, a slow connection and Prompt input all add to the wait.",
                    systemImage: "speedometer"
                ))
        }
        if let share = handsFreeShare, share >= 0.35,
            let duration = medianRecordingDuration, duration >= 15
        {
            result.append(
                UsageObservation(
                    id: "hands-free",
                    title: "You use hands-free for longer messages",
                    detail: "Tap Control while listening to switch the recording between Dictation and Prompt input.",
                    systemImage: "hands.sparkles.fill"
                ))
        }
        if let top = topApplications.first,
            Double(top.count) / Double(successfulDictations) >= 0.55
        {
            result.append(
                UsageObservation(
                    id: "top-app",
                    title: "Most of your text goes to \(top.name)",
                    detail: "\(top.count) of \(successfulDictations) successful dictations were inserted there.",
                    systemImage: "app.badge.checkmark"
                ))
        }

        if result.isEmpty {
            result.append(
                UsageObservation(
                    id: "healthy",
                    title: "Nothing stands out",
                    detail: "Failures, silent recordings and waiting time are all low.",
                    systemImage: "checkmark.seal.fill"
                ))
        }
        return Array(result.prefix(3))
    }

    private static let minimumAttemptsForObservations = 10

    private static func applicationCounts(in sessions: [UsageSessionRecord]) -> [(name: String, count: Int)] {
        Dictionary(grouping: sessions.compactMap(\.targetApplication)) { $0 }
            .map { (name: $0.key, count: $0.value.count) }
            .sorted { $0.count == $1.count ? $0.name < $1.name : $0.count > $1.count }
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

extension UsageInsightsSnapshot {
    /// A shareable summary. Like the snapshot, it is built from metadata and has no access to dictated text.
    func markdownReport() -> String {
        func list(_ lines: [String]) -> String {
            lines.isEmpty ? "- Collecting" : lines.map { "- \($0)" }.joined(separator: "\n")
        }
        let successRate = successRate.map { "\(Int(($0 * 100).rounded()))%" } ?? "collecting"
        let processingTime = medianProcessingTime.map { "\(String(format: "%.1f", $0))s" } ?? "collecting"

        return """
            # Alpha Voice Input: usage report

            Generated: \(Date().formatted(date: .abbreviated, time: .shortened))

            This report contains no dictated text, audio, API key, clipboard contents or file names.

            ## Core metrics
            - Successful dictations: \(successfulDictations)
            - Active days: \(activeDays)
            - Tracked attempts: \(instrumentedSessions.count)
            - Success rate: \(successRate)
            - Words dictated: \(totalWords)
            - Estimated time saved: \(Int(estimatedMinutesSaved.rounded())) min (typing at 200 characters a minute, minus speaking)
            - Median wait outside recording: \(processingTime)

            ## Top destination apps
            \(list(topApplications.map { "\($0.name): \($0.count)" }))

            ## Outcomes
            \(list(outcomeCounts.map { "\($0.outcome.title): \($0.count)" }))

            ## Feature usage
            \(list(interactionCounts.map { "\($0.kind.title): \($0.count)" }))

            ## Observations
            \(list(observations.map { "**\($0.title):** \($0.detail)" }))

            ## How to read this
            Entries imported from an existing transcription history count only towards volume, destination and length. \
            Success rate and waiting time use tracked attempts only.
            """
    }
}
