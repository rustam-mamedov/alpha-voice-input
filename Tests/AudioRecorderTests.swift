import XCTest

@testable import AlphaVoiceInput

final class AudioRecorderTests: XCTestCase {
    func testSilenceAndShortRecordingsAreRejected() {
        XCTAssertFalse(RecordingResult.isMeaningful(duration: 0.2, peakPowerDB: -10))
        XCTAssertFalse(RecordingResult.isMeaningful(duration: 1.0, peakPowerDB: -60))
        XCTAssertTrue(RecordingResult.isMeaningful(duration: 0.8, peakPowerDB: -20))
    }

    @MainActor
    func testLeftoverRecordingsAreDeleted() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        AudioRecorder.removeLeftovers(in: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data([0x01]).write(to: directory.appendingPathComponent("recording.m4a"))
        AudioRecorder.removeLeftovers(in: directory)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }
}
