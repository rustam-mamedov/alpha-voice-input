import XCTest
@testable import AlphaVoiceInput

final class AudioRecorderTests: XCTestCase {
    func testSilenceAndShortRecordingsAreRejected() {
        XCTAssertFalse(RecordingResult.isMeaningful(duration: 0.2, peakPowerDB: -10))
        XCTAssertFalse(RecordingResult.isMeaningful(duration: 1.0, peakPowerDB: -60))
        XCTAssertTrue(RecordingResult.isMeaningful(duration: 0.8, peakPowerDB: -20))
    }
}
