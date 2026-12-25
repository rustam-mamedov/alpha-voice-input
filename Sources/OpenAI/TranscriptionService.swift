import Foundation

struct TranscriptionResult: Decodable, Equatable {
    struct DetectedLanguage: Decodable, Equatable { let code: String }
    let text: String
    let languages: [DetectedLanguage]?
}

final class TranscriptionService: Sendable {
    static let endpoint = URL(string: "https://api.openai.com/v1/audio/transcriptions")!
    static let maxFileSize = 25 * 1_024 * 1_024
    static let model = "gpt-transcribe"

    private let session: URLSession
    private let keyTestSession: URLSession
    private let retryDelays: [Duration]

    /// A recording exists only until it is transcribed, so a short network outage is worth waiting for.
    init(session: URLSession? = nil, retryDelays: [Duration] = [.milliseconds(500), .milliseconds(1_500), .seconds(5)])
    {
        // A slow uplink may need minutes for a long recording. `silenceTimeout` ends a stalled request much sooner.
        self.session = session ?? Self.makeSession(totalTimeout: 600)
        keyTestSession = session ?? Self.makeSession(totalTimeout: 20)
        self.retryDelays = retryDelays
    }

    func transcribe(
        audioURL: URL,
        apiKey: String,
        languageMode: LanguageMode,
        smartCleanup: Bool
    ) async throws -> TranscriptionResult {
        let audio = try Data(contentsOf: audioURL, options: .mappedIfSafe)
        guard audio.count <= Self.maxFileSize else { throw TranscriptionError.fileTooLarge }
        let form = Self.makeForm(
            audio: audio, filename: audioURL.lastPathComponent,
            languageMode: languageMode, smartCleanup: smartCleanup
        )
        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = Self.silenceTimeout(audioSize: audio.count)
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue(form.contentType, forHTTPHeaderField: "Content-Type")
        request.httpBody = form.body

        let data = try await sendWithRetries(request)
        guard let result = try? JSONDecoder().decode(TranscriptionResult.self, from: data) else {
            throw TranscriptionError.invalidResponse
        }
        let text = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw TranscriptionError.emptyResult }
        return TranscriptionResult(text: text, languages: result.languages)
    }

    /// Reads the model's description: it proves the key works without sending audio or spending money.
    func testAPIKey(_ apiKey: String) async throws {
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/models/\(Self.model)")!)
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        _ = try await Self.send(request, using: keyTestSession)
    }

    static func makeForm(
        audio: Data,
        filename: String,
        languageMode: LanguageMode,
        smartCleanup: Bool,
        boundary: String = "Boundary-\(UUID().uuidString)"
    ) -> MultipartForm {
        var form = MultipartForm(boundary: boundary)
        form.addField(name: "model", value: model)
        let cleanup =
            smartCleanup
            ? "Use natural punctuation, spacing, and sentence casing, but do not translate, paraphrase, omit technical terms, or change meaning."
            : "Transcribe literally without translation or paraphrase."
        form.addField(
            name: "prompt",
            value:
                "Personal dictation may switch between Russian and English in one sentence and may contain technical product names. Preserve each spoken language exactly. \(cleanup)"
        )
        if let hint = languageMode.languageHint {
            form.addField(name: "languages[]", value: hint)
        }
        form.addFile(name: "file", filename: filename, mimeType: "audio/mp4", data: audio)
        return form
    }

    private func sendWithRetries(_ request: URLRequest) async throws -> Data {
        for delay in retryDelays {
            do {
                return try await Self.send(request, using: session)
            } catch let error as TranscriptionError where error.isTransient {
                Log.network.warning("Transcription attempt failed; trying again")
                try await Task.sleep(for: delay)
            }
        }
        return try await Self.send(request, using: session)
    }

    private static func send(_ request: URLRequest, using session: URLSession) async throws -> Data {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw TranscriptionError.invalidResponse }
            guard (200..<300).contains(http.statusCode) else {
                throw TranscriptionError(status: http.statusCode, body: data)
            }
            return data
        } catch let error as URLError {
            try Task.checkCancellation()
            throw TranscriptionError(error)
        }
    }

    /// How long the connection may stay silent. The server says nothing while it transcribes, and that takes
    /// longer for a long recording: one minute at least, three for the largest file.
    static func silenceTimeout(audioSize: Int) -> TimeInterval {
        60 + 120 * Double(audioSize) / Double(maxFileSize)
    }

    private static func makeSession(totalTimeout: TimeInterval) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = totalTimeout
        return URLSession(configuration: configuration)
    }
}
