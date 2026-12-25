import XCTest
@testable import AlphaVoiceInput

final class TranscriptionServiceTests: XCTestCase {
    func testAutoDetectDoesNotForceLanguage() {
        var form = TranscriptionService.makeForm(
            fileData: Data([0x01, 0x02]), filename: "test.m4a",
            languageMode: .auto, smartCleanup: false, boundary: "TEST"
        )
        form.finish()
        let body = String(decoding: form.data, as: UTF8.self)
        XCTAssertTrue(body.contains("name=\"model\"\r\n\r\ngpt-transcribe"))
        XCTAssertFalse(body.contains("languages[]"))
        XCTAssertFalse(body.contains("name=\"language\""))
        XCTAssertTrue(body.contains("Preserve each spoken language exactly"))
        XCTAssertTrue(body.contains("without translation or paraphrase"))
    }

    func testForcedLanguagesAreExplicitHints() {
        XCTAssertTrue(body(for: .russian).contains("name=\"languages[]\"\r\n\r\nru"))
        XCTAssertTrue(body(for: .english).contains("name=\"languages[]\"\r\n\r\nen"))
    }

    func testSmartCleanupStillForbidsTranslation() {
        let body = makeBody(mode: .auto, smartCleanup: true)
        XCTAssertTrue(body.contains("natural punctuation"))
        XCTAssertTrue(body.contains("do not translate, paraphrase"))
    }

    func testMultilingualResponseDecodesWithoutChangingText() throws {
        let json = #"{"text":"Добавь новый endpoint в search service.","languages":[{"code":"ru"},{"code":"en"}]}"#
        let result = try JSONDecoder().decode(TranscriptionResult.self, from: Data(json.utf8))
        XCTAssertEqual(result.text, "Добавь новый endpoint в search service.")
        XCTAssertEqual(result.languages?.map(\.code), ["ru", "en"])
    }

    func testMultipartContainsM4AFileMetadataAndClosingBoundary() {
        let body = makeBody(mode: .auto, smartCleanup: false)
        XCTAssertTrue(body.contains("filename=\"voice.m4a\""))
        XCTAssertTrue(body.contains("Content-Type: audio/mp4"))
        XCTAssertTrue(body.hasSuffix("--TEST--\r\n"))
    }

    private func body(for mode: LanguageMode) -> String {
        makeBody(mode: mode, smartCleanup: false)
    }

    private func makeBody(mode: LanguageMode, smartCleanup: Bool) -> String {
        var form = TranscriptionService.makeForm(
            fileData: Data([0x01]), filename: "voice.m4a",
            languageMode: mode, smartCleanup: smartCleanup, boundary: "TEST"
        )
        form.finish()
        return String(decoding: form.data, as: UTF8.self)
    }
}
