import XCTest

@testable import AlphaVoiceInput

final class TranscriptionServiceTests: XCTestCase {
    private var audioURL: URL!

    override func setUpWithError() throws {
        audioURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).m4a")
        try Data([0x01, 0x02]).write(to: audioURL)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: audioURL)
        StubURLProtocol.handler = nil
    }

    func testAutomaticLanguageSendsNoHint() {
        let body = formBody(languageMode: .auto)
        XCTAssertTrue(body.contains("name=\"model\"\r\n\r\ngpt-transcribe"))
        XCTAssertFalse(body.contains("name=\"language"))
        XCTAssertTrue(body.contains("Preserve each spoken language exactly"))
        XCTAssertTrue(body.contains("without translation or paraphrase"))
    }

    func testChosenLanguageIsSentAsHint() {
        XCTAssertTrue(formBody(languageMode: .russian).contains("name=\"languages[]\"\r\n\r\nru"))
        XCTAssertTrue(formBody(languageMode: .english).contains("name=\"languages[]\"\r\n\r\nen"))
    }

    func testCleanupStillForbidsTranslation() {
        let body = formBody(languageMode: .auto, smartCleanup: true)
        XCTAssertTrue(body.contains("natural punctuation"))
        XCTAssertTrue(body.contains("do not translate, paraphrase"))
    }

    func testFormContainsAudioFileAndClosingBoundary() {
        let body = formBody(languageMode: .auto)
        XCTAssertTrue(body.contains("filename=\"voice.m4a\"\r\nContent-Type: audio/mp4\r\n\r\n"))
        XCTAssertTrue(body.hasSuffix("--TEST--\r\n"))
    }

    func testMixedLanguageTranscriptionKeepsItsText() async throws {
        let service = service { request in
            XCTAssertEqual(request.url, TranscriptionService.endpoint)
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-key")
            return (200, Data(#"{"text":" Добавь новый endpoint. ","languages":[{"code":"ru"},{"code":"en"}]}"#.utf8))
        }
        let result = try await transcribe(with: service)
        XCTAssertEqual(result.text, "Добавь новый endpoint.")
        XCTAssertEqual(result.languages?.map(\.code), ["ru", "en"])
    }

    func testConnectionAndServerFailuresAreRetried() async throws {
        var attempts = 0
        let service = service { _ in
            attempts += 1
            switch attempts {
            case 1: throw URLError(.networkConnectionLost)
            case 2: return (503, Data())
            default: return (200, Data(#"{"text":"Third time lucky"}"#.utf8))
            }
        }
        let result = try await transcribe(with: service)
        XCTAssertEqual(result.text, "Third time lucky")
        XCTAssertEqual(attempts, 3)
    }

    func testLongRecordingsGetMoreTimeToBeProcessed() {
        XCTAssertEqual(TranscriptionService.silenceTimeout(audioSize: 0), 60)
        XCTAssertEqual(TranscriptionService.silenceTimeout(audioSize: TranscriptionService.maxFileSize), 180)
    }

    func testRetriesEndWithTheLastFailure() async {
        var attempts = 0
        let service = service { _ in
            attempts += 1
            return (500, Data(#"{"error":{"message":"Server had an error"}}"#.utf8))
        }
        await assertError(.server(status: 500, message: "Server had an error")) {
            try await self.transcribe(with: service)
        }
        XCTAssertEqual(attempts, 3)
    }

    func testFailuresThatRetryingCannotFixAreReportedAtOnce() async {
        let cases: [(status: Int, body: String, expected: TranscriptionError)] = [
            (401, "{}", .invalidAPIKey),
            (403, "{}", .accessDenied),
            (413, "{}", .fileTooLarge),
            (429, #"{"error":{"code":"rate_limit_exceeded"}}"#, .rateLimited),
            (429, #"{"error":{"type":"insufficient_quota"}}"#, .outOfCredit),
            (429, #"{"error":{"code":"credit_balance_exhausted"}}"#, .outOfCredit),
            (400, #"{"error":{"message":"Unsupported file"}}"#, .server(status: 400, message: "Unsupported file")),
            (200, "not json", .invalidResponse),
            (200, #"{"text":" \n"}"#, .emptyResult),
        ]
        for item in cases {
            var attempts = 0
            let service = service { _ in
                attempts += 1
                return (item.status, Data(item.body.utf8))
            }
            await assertError(item.expected) { try await self.transcribe(with: service) }
            XCTAssertEqual(attempts, 1, "\(item.expected)")
        }
    }

    func testKeyTestReadsOnlyTheModelAndReportsWhyItFailed() async throws {
        try await service { request in
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.url?.path, "/v1/models/gpt-transcribe")
            return (200, Data("{}".utf8))
        }.testAPIKey("test-key")

        await assertError(.invalidAPIKey) { try await self.service { _ in (401, Data()) }.testAPIKey("bad") }
        await assertError(.timeout) { try await self.service { _ in throw URLError(.timedOut) }.testAPIKey("key") }
        await assertError(.noInternet) {
            try await self.service { _ in throw URLError(.notConnectedToInternet) }.testAPIKey("key")
        }
    }

    private func service(handler: @escaping StubURLProtocol.Handler) -> TranscriptionService {
        TranscriptionService(session: StubURLProtocol.session(handler: handler), retryDelays: [.zero, .zero])
    }

    private func transcribe(with service: TranscriptionService) async throws -> TranscriptionResult {
        try await service.transcribe(audioURL: audioURL, apiKey: "test-key", languageMode: .auto, smartCleanup: false)
    }

    private func assertError(
        _ expected: TranscriptionError,
        line: UInt = #line,
        _ operation: () async throws -> some Any
    ) async {
        do {
            _ = try await operation()
            XCTFail("Expected \(expected)", line: line)
        } catch {
            XCTAssertEqual(error as? TranscriptionError, expected, line: line)
        }
    }

    private func formBody(languageMode: LanguageMode, smartCleanup: Bool = false) -> String {
        let form = TranscriptionService.makeForm(
            audio: Data([0x01]), filename: "voice.m4a",
            languageMode: languageMode, smartCleanup: smartCleanup, boundary: "TEST"
        )
        return String(decoding: form.body, as: UTF8.self)
    }
}
