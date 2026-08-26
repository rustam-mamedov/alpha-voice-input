import Foundation

struct TranscriptionResult: Decodable {
    struct DetectedLanguage: Decodable { let code: String }
    let text: String
    let languages: [DetectedLanguage]?
}

enum TranscriptionError: LocalizedError, Equatable {
    case invalidAPIKey
    case rateLimited
    case fileTooLarge
    case timeout
    case noInternet
    case emptyResult
    case server(status: Int, message: String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .invalidAPIKey: return "Invalid OpenAI API key"
        case .rateLimited: return "OpenAI rate limit reached"
        case .fileTooLarge: return "Recording is larger than 25 MB"
        case .timeout: return "OpenAI request timed out"
        case .noInternet: return "No internet connection"
        case .emptyResult: return "No speech was recognized"
        case .server(_, let message): return message.isEmpty ? "OpenAI request failed" : message
        case .invalidResponse: return "OpenAI returned an invalid response"
        }
    }
}

struct MultipartFormBuilder {
    let boundary: String
    private(set) var data = Data()

    init(boundary: String = "Boundary-\(UUID().uuidString)") {
        self.boundary = boundary
    }

    mutating func addField(name: String, value: String) {
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n")
        append("\(value)\r\n")
    }

    mutating func addFile(name: String, filename: String, mimeType: String, fileData: Data) {
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\r\n")
        append("Content-Type: \(mimeType)\r\n\r\n")
        data.append(fileData)
        append("\r\n")
    }

    mutating func finish() { append("--\(boundary)--\r\n") }

    private mutating func append(_ string: String) { data.append(Data(string.utf8)) }
}

final class TranscriptionService {
    static let endpoint = URL(string: "https://api.openai.com/v1/audio/transcriptions")!
    static let maxFileSize = 25 * 1_024 * 1_024
    static let model = "gpt-transcribe"

    private let session: URLSession

    init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 60
            configuration.timeoutIntervalForResource = 90
            configuration.waitsForConnectivity = true
            self.session = URLSession(configuration: configuration)
        }
    }

    func transcribe(
        audioURL: URL,
        apiKey: String,
        languageMode: LanguageMode,
        smartCleanup: Bool
    ) async throws -> TranscriptionResult {
        let fileData = try Data(contentsOf: audioURL, options: .mappedIfSafe)
        guard fileData.count <= Self.maxFileSize else { throw TranscriptionError.fileTooLarge }

        var form = Self.makeForm(
            fileData: fileData,
            filename: audioURL.lastPathComponent,
            languageMode: languageMode,
            smartCleanup: smartCleanup
        )
        form.finish()

        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/form-data; boundary=\(form.boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = form.data

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw TranscriptionError.invalidResponse }
            try Self.validate(status: http.statusCode, data: data)
            let result: TranscriptionResult
            do {
                result = try JSONDecoder().decode(TranscriptionResult.self, from: data)
            } catch {
                Log.network.error("Could not decode transcription response")
                throw TranscriptionError.invalidResponse
            }
            let text = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { throw TranscriptionError.emptyResult }
            // Do not log text or detected language; dictations are intentionally ephemeral.
            Log.network.info("Transcription completed successfully")
            return TranscriptionResult(text: text, languages: result.languages)
        } catch let error as TranscriptionError {
            throw error
        } catch let error as URLError {
            switch error.code {
            case .timedOut: throw TranscriptionError.timeout
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost:
                throw TranscriptionError.noInternet
            default: throw TranscriptionError.server(status: 0, message: error.localizedDescription)
            }
        }
    }

    func testAPIKey(_ apiKey: String) async throws {
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/models/\(Self.model)")!)
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 20
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw TranscriptionError.invalidResponse }
            try Self.validate(status: http.statusCode, data: data)
        } catch let error as URLError where error.code == .timedOut {
            throw TranscriptionError.timeout
        } catch is URLError {
            throw TranscriptionError.noInternet
        }
    }

    static func makeForm(
        fileData: Data,
        filename: String,
        languageMode: LanguageMode,
        smartCleanup: Bool,
        boundary: String = "Boundary-\(UUID().uuidString)"
    ) -> MultipartFormBuilder {
        var form = MultipartFormBuilder(boundary: boundary)
        form.addField(name: "model", value: model)
        let cleanup = smartCleanup
            ? "Use natural punctuation, spacing, and sentence casing, but do not translate, paraphrase, omit technical terms, or change meaning."
            : "Transcribe literally without translation or paraphrase."
        form.addField(
            name: "prompt",
            value: "Personal dictation may switch between Russian and English in one sentence and may contain technical product names. Preserve each spoken language exactly. \(cleanup)"
        )
        if let hint = languageMode.languageHint {
            form.addField(name: "languages[]", value: hint)
        }
        form.addFile(name: "file", filename: filename, mimeType: "audio/mp4", fileData: fileData)
        return form
    }

    private static func validate(status: Int, data: Data) throws {
        guard !(200..<300).contains(status) else { return }
        if status == 401 || status == 403 { throw TranscriptionError.invalidAPIKey }
        if status == 429 { throw TranscriptionError.rateLimited }
        if status == 413 { throw TranscriptionError.fileTooLarge }
        struct APIErrorEnvelope: Decodable {
            struct APIError: Decodable { let message: String? }
            let error: APIError
        }
        let message = (try? JSONDecoder().decode(APIErrorEnvelope.self, from: data))?.error.message ?? ""
        throw TranscriptionError.server(status: status, message: message)
    }
}
