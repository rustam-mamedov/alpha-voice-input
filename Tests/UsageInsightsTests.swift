import XCTest

@testable import AlphaVoiceInput

final class UsageInsightsTests: XCTestCase {
    func testUsageSnapshotSeparatesHistoricalBackfillFromSuccessRate() {
        let now = Date()
        let historical = UsageSessionRecord(
            startedAt: now,
            mode: .unknown,
            outcome: .success,
            characterCount: 400,
            wordCount: 70,
            isBackfilled: true
        )
        let trackedFailure = UsageSessionRecord(
            startedAt: now,
            mode: .handsFree,
            outcome: .insertionFailed
        )
        let snapshot = UsageInsightsSnapshot(
            sessions: [historical, trackedFailure],
            interactions: []
        )

        XCTAssertEqual(snapshot.successfulDictations, 1)
        XCTAssertEqual(snapshot.instrumentedSessions.count, 1)
        XCTAssertEqual(snapshot.successRate, 0)
        XCTAssertEqual(snapshot.estimatedMinutesSaved, 2)
    }

    func testTimeSavedLeavesOutTheTimeSpentSpeaking() {
        let spoken = UsageSessionRecord(
            startedAt: Date(), mode: .handsFree, outcome: .success, recordingDuration: 30, characterCount: 400
        )
        XCTAssertEqual(UsageInsightsSnapshot(sessions: [spoken], interactions: []).estimatedMinutesSaved, 1.5)
        let slow = UsageSessionRecord(
            startedAt: Date(), mode: .handsFree, outcome: .success, recordingDuration: 300, characterCount: 400
        )
        XCTAssertEqual(UsageInsightsSnapshot(sessions: [slow], interactions: []).estimatedMinutesSaved, 0)
    }

    func testProcessingTimeLeavesOutTheRecordingItself() throws {
        let snapshot = snapshot([
            session(recording: 60, total: 62),
            session(recording: 5, total: 8),
            session(recording: 2, total: 6),
        ])
        XCTAssertEqual(try XCTUnwrap(snapshot.medianProcessingTime), 3, accuracy: 0.001)
    }

    func testObservationsWaitForEnoughAttempts() {
        let few = snapshot(Array(repeating: session(), count: 7))
        XCTAssertEqual(few.observations.map(\.id), ["baseline"])
        XCTAssertTrue(few.observations[0].detail.contains("3 more"))
    }

    func testObservationsNameTheAppWhereInsertionFails() throws {
        let sessions =
            (0..<8).map { session(app: $0.isMultiple(of: 2) ? "Notes" : "Xcode") }
            + Array(repeating: session(outcome: .insertionFailed, app: "Figma"), count: 2)
        let observations = snapshot(sessions).observations
        XCTAssertEqual(observations.map(\.id), ["insertion"])
        XCTAssertTrue(try XCTUnwrap(observations.first).detail.contains("Figma"))
    }

    func testHealthyUsageReportsNoProblems() {
        let sessions = (0..<10).map { session(app: $0.isMultiple(of: 2) ? "Notes" : "Xcode") }
        XCTAssertEqual(snapshot(sessions).observations.map(\.id), ["healthy"])
    }

    func testTopApplicationsCountOnlyInsertedText() {
        let snapshot = snapshot([
            session(app: "Notes"), session(app: "Notes"), session(app: "Mail"),
            session(outcome: .noSpeech, app: "Mail"), session(outcome: .cancelled, app: "Mail"),
        ])
        XCTAssertEqual(snapshot.topApplications.map(\.name), ["Notes", "Mail"])
        XCTAssertEqual(snapshot.topApplications.map(\.count), [2, 1])
    }

    func testReportListsMetricsAndOutcomes() {
        let report = snapshot([session(recording: 5, total: 7, app: "Notes"), session(outcome: .noSpeech)])
            .markdownReport()
        XCTAssertTrue(report.contains("- Success rate: 50%"))
        XCTAssertTrue(report.contains("- Median wait outside recording: 2.0s"))
        XCTAssertTrue(report.contains("- Notes: 1"))
        XCTAssertTrue(report.contains("- No speech: 1"))
    }

    private func snapshot(_ sessions: [UsageSessionRecord]) -> UsageInsightsSnapshot {
        UsageInsightsSnapshot(sessions: sessions, interactions: [])
    }

    private func session(
        outcome: UsageOutcome = .success,
        recording: TimeInterval = 5,
        total: TimeInterval = 6,
        app: String? = nil
    ) -> UsageSessionRecord {
        UsageSessionRecord(
            startedAt: Date(timeIntervalSince1970: 1_800_000_000),
            mode: .pushToTalk,
            outcome: outcome,
            targetApplication: app,
            recordingDuration: recording,
            totalDuration: total
        )
    }
}
