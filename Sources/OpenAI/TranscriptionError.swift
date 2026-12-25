import Foundation

enum TranscriptionError: LocalizedError, Equatable {
    case invalidAPIKey
    case accessDenied
    case rateLimited
    case outOfCredit
    case fileTooLarge
    case timeout
    case noInternet
    case emptyResult
    case server(status: Int, message: String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .invalidAPIKey: "Invalid OpenAI API key"
        case .accessDenied: "OpenAI denied access for this key or region"
        case .rateLimited: "OpenAI rate limit reached"
        case .outOfCredit: "OpenAI account is out of credit"
        case .fileTooLarge: "Recording is larger than 25 MB"
        case .timeout: "OpenAI request timed out"
        case .noInternet: "No internet connection"
        case .emptyResult: "No speech was recognized"
        case .server(_, let message): message.isEmpty ? "OpenAI request failed" : message
        case .invalidResponse: "OpenAI returned an invalid response"
        }
    }

    init(status: Int, body: Data) {
        struct Envelope: Decodable {
            struct Details: Decodable {
                let message: String?
                let type: String?
                let code: String?
            }
            let error: Details
        }
        let details = (try? JSONDecoder().decode(Envelope.self, from: body))?.error
        switch status {
        case 401: self = .invalidAPIKey
        case 403: self = .accessDenied
        case 413: self = .fileTooLarge
        // OpenAI also answers 429 when the account has no credit left; waiting does not help then.
        case 429 where details?.type == "insufficient_quota" || Self.billingCodes.contains(details?.code ?? ""):
            self = .outOfCredit
        case 429: self = .rateLimited
        default: self = .server(status: status, message: details?.message ?? "")
        }
    }

    init(_ error: URLError) {
        switch error.code {
        case .timedOut: self = .timeout
        case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost,
             .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff:
            self = .noInternet
        default: self = .server(status: 0, message: error.localizedDescription)
        }
    }

    /// Failures that a second attempt a moment later may fix.
    var isTransient: Bool {
        switch self {
        case .noInternet: true
        case .server(let status, _): (500..<600).contains(status)
        default: false
        }
    }

    private static let billingCodes: Set<String> = [
        "insufficient_quota", "credit_balance_exhausted", "organization_spend_limit_exceeded",
        "project_spend_limit_exceeded", "api_key_spend_limit_exceeded"
    ]
}
