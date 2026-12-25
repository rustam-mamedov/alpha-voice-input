import Foundation

struct PromptInputResult: Equatable {
    let text: String
    let polishingFailed: Bool
}

/// Chooses the text to insert. Polishing is an improvement, never a requirement: if it fails, the exact
/// transcription is used instead, so a dictation is not lost.
struct PromptInputProcessor: Sendable {
    let polisher: any PromptPolishing

    func process(_ transcription: String, mode: InputMode, apiKey: String) async throws -> PromptInputResult {
        try Task.checkCancellation()
        guard mode == .promptInput else {
            return PromptInputResult(text: transcription, polishingFailed: false)
        }
        do {
            let text = try await polisher.polish(transcription, apiKey: apiKey)
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw PromptPolishingError.invalidResponse
            }
            try Task.checkCancellation()
            return PromptInputResult(text: text, polishingFailed: false)
        } catch {
            // Only the user's own cancellation stops the insertion. A request that the system dropped is a
            // failure like any other.
            try Task.checkCancellation()
            return PromptInputResult(text: transcription, polishingFailed: true)
        }
    }
}
